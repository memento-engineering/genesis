import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

import 'component.dart';
import 'element.dart';
import 'error_details.dart';
import 'key.dart';
import 'owed_disposal.dart';
import 'tree_lifecycle_phase.dart';

/// Signature for argument-free callbacks.
typedef VoidCallback = void Function();

/// Owns the root element, holds the dirty set, and drives synchronous
/// depth-ordered flushes — the BuildOwner.buildScope analogue.
///
/// It also holds the two things that let an element outlive the parent that
/// dropped it: the set of inactive elements, which [finalizeTree] unmounts at
/// the end of each [flush], and the registry of [GlobalKey]s, through which
/// another parent takes an inactive element before that happens.
///
/// An error the tree catches is reported to its owner: the owner keeps the
/// report and hands it to [reportError] when the outermost call that is
/// running, [flush], [mountRoot], [finalizeTree] or [unmountRoot], has done
/// its work and is about to return or to rethrow. Under a `TreeBinding` that
/// call is the binding's.
class BuildOwner {
  /// Creates a build owner and composes its existing flush marker into the
  /// shared lifecycle phase guard.
  BuildOwner() {
    lifecyclePhaseGuard = TreeLifecyclePhaseGuard(
      isBuilding: () => _builtThisPass != null,
    );
  }

  // Parents before children; elements of one depth in the order they
  // mounted.
  static int _buildOrder(Element a, Element b) {
    final d = a.depth.compareTo(b.depth);
    return d != 0 ? d : mountOrderOf(a).compareTo(mountOrderOf(b));
  }

  final SplayTreeSet<Element> _dirtyElements = SplayTreeSet(_buildOrder);

  // The roots of the subtrees that parents dropped and nobody has taken.
  final Set<Element> _inactiveElements = {};

  // The element that holds each GlobalKey. One owner, one namespace.
  final Map<GlobalKey, Element> _globalKeyElements = {};

  // In the reconcile now running (a flush, a root mount, or one direct update
  // made outside a flush): the parent under which each GlobalKey was last
  // reconciled. A second, different, active parent is a duplicate key, and so
  // is a second child of the same parent in one of its rebuilds.
  final Map<GlobalKey, Element> _globalKeyPlacements = {};

  // Parents a child was taken from before they rebuilt, with the key that
  // was taken. A record stays until its parent rebuilds or leaves the tree.
  // [_settleRobbedParents] gives such a parent its child back when nobody
  // holds it, and a record that is still there at a finalize is settled by
  // [_settleMovedKeys].
  final List<_MovedKey> _robbed = [];

  // Elements whose key went to a new element of another type, which is the
  // registered holder now. A record stays until its element leaves the tree
  // or holds the key again.
  final List<_MovedKey> _displaced = [];

  /// Called when a [flush] becomes owed: when an element is marked dirty, and
  /// when a reconcile made outside a flush drops an element, which only a
  /// flush unmounts. Outside a flush it is called once, for the first such
  /// work, and not again until a [flush] has started or a [finalizeTree] has
  /// left nothing owed; so a mark made after a flush is announced again, even
  /// a mark on an element that was dirty already.
  ///
  /// Inside the build pass of a flush it is also called on the
  /// empty→non-empty edge of the dirty set, for work that pass drains itself.
  /// A call made while a flush runs its disposals, after the build pass, is
  /// for work the next flush does.
  ///
  /// A flush in which an error was filed announces once for what was marked
  /// during it. The flush that follows, when an error is filed in it too,
  /// announces nothing for what was marked during it, so a fault that marks
  /// each time cannot drive flushes without end. Those marks stay owed:
  /// [needsFlush] shows them, and they are announced with the next mark made
  /// outside a flush.
  ///
  /// Assigning a callback starts over: the next mark is announced to it,
  /// whatever was announced before. Work that was already owed when the
  /// callback was assigned is not announced, so a driver that attaches to a
  /// tree it did not watch flushes once itself. A driver that was called and
  /// then gave up the flush it scheduled assigns its callback again, or it
  /// is not called for the marks that follow.
  ///
  /// Nothing is announced because a build failed: it is not tried again. A
  /// callback that throws while an element builds is an error of that build.
  ///
  /// A callback must not call [flush] itself: schedule it, for example in a
  /// microtask. [flush] refuses to run inside another flush.
  VoidCallback? get onNeedsFlush => _onNeedsFlush;
  set onNeedsFlush(VoidCallback? callback) {
    _onNeedsFlush = callback;
    _flushAnnounced = false;
    _followsReport = false;
    _announcedInFlush = false;
    _holdsAnnouncements = false;
  }

  VoidCallback? _onNeedsFlush;

  // Whether onNeedsFlush was called, outside a build pass, for work that no
  // flush has started on since.
  bool _flushAnnounced = false;

  // Whether the next flush follows one that filed a report and announced
  // what was marked during it.
  bool _followsReport = false;

  // True while flush() runs, the delivery of its reports included.
  bool _inFlushCall = false;

  // Whether the flush that runs has called onNeedsFlush.
  bool _announcedInFlush = false;

  // While true, a call of onNeedsFlush waits for the end of the flush that
  // runs, which makes it or drops it. The two flags say what waits: the call
  // on the edge of the dirty set, and the one for a flush that is owed.
  bool _holdsAnnouncements = false;
  bool _heldEdge = false;
  bool _heldOwed = false;

  // True while flush() runs, its disposals included.
  bool _flushing = false;

  // True while finalizeTree() unmounts.
  bool _finalizing = false;

  // Whether the lists that [flush] returned do not tell all that was rebuilt:
  // an error reached the flush loop, so a reconcile stopped part way, or a
  // parent was built outside a flush to get its child back.
  bool _listsLost = false;

  /// Package-internal: whether what was rebuilt since the last call is more
  /// than the lists [flush] returned tell. A driver that keeps something for
  /// each rebuilt element then makes all of it again.
  @internal
  bool takeListsLost() {
    final lost = _listsLost;
    _listsLost = false;
    return lost;
  }

  // How many Element.rebuild calls are on the stack.
  int _rebuildDepth = 0;

  // True while unmountRoot() deactivates the tree.
  bool _deactivatingRoot = false;

  // True while a failed mountRoot() takes down what it mounted.
  bool _unwinding = false;

  // Disposals to run once the next finalize has unmounted what was dropped.
  final List<OwedDisposal> _afterFinalize = [];

  // Disposals that are due and that something keeps.
  final WaitingDisposals _waitingDisposals = WaitingDisposals();

  Element? _root;
  int _nextId = 0;

  /// Package-internal: whether a root is mounted.
  @internal
  bool get hasRoot => _root != null;

  /// Package-internal: whether this owner is building, flushing, unmounting,
  /// taking its tree down or delivering reports, so that [flush] and
  /// [unmountRoot] would refuse a call made now.
  @internal
  bool get isRunning =>
      _builtThisPass != null ||
      _rebuildDepth > 0 ||
      _mountRecord != null ||
      _deactivatingRoot ||
      _unwinding ||
      _finalizing ||
      _flushing ||
      _delivering != null;

  // Non-null only during a flush pass: every element this pass has begun
  // building. Enforced in release, not just debug — the drain loop is
  // unbounded by design, and one build per element per pass is what bounds it.
  Set<Element>? _builtThisPass;

  // Non-null only while [mountRoot] runs: every element that mount has
  // attached, in mount order. Read only when the mount throws.
  List<Element>? _mountRecord;

  // Set only while assertions are enabled. Unlike [_builtThisPass], this
  // follows nested rebuilds so a synchronous update cascade is checked against
  // the element whose hook is actually executing.
  Element? _debugCurrentBuildTarget;

  /// The shared lifecycle phase definition for drivers owned by this tree.
  late final TreeLifecyclePhaseGuard lifecyclePhaseGuard;

  /// Issues the next owner-scoped element id: a monotonic decimal string
  /// starting at '0'. Stable for the element's lifetime.
  String issueId() => (_nextId++).toString();

  int _nextMountOrder = 0;

  /// Package-internal: the next value of the owner's mount counter.
  @internal
  int issueMountOrder() => _nextMountOrder++;

  // --- Reports of caught errors ----------------------------------------------

  // The reports that wait for the call that is running to end.
  final List<TreeErrorDetails> _reports = [];

  int _filedReports = 0;

  /// Package-internal: how many reports were ever filed. It never goes down,
  /// so two readings that differ say that one was filed between them.
  @internal
  int get filedReports => _filedReports;

  // While reports are delivered: what the call that delivers them does, as a
  // refused call names it.
  String? _delivering;

  /// Package-internal: whether a driver delivers the reports itself, when a
  /// call of its own is over. While it is true no call on this owner delivers.
  @internal
  bool holdsReports = false;

  /// Receives one error that the tree caught.
  ///
  /// Override it to keep, show or send the report. The default hands the
  /// error to the current zone as uncaught, which ends a process whose zones
  /// handle no errors.
  ///
  /// A build that throws is one of them. The element that was building holds
  /// it when it has one child and shows nothing itself, and puts a stand-in in
  /// the place of that child. The renderer above that element chooses the
  /// stand-in from the same report, and with no renderer above it is an
  /// `ErrorComponent`. An error that no element holds is caught by [flush],
  /// and nothing is put in its place. So is a [GlobalKey]
  /// found at two places when the tree is finalized.
  ///
  /// It is called once for each report, in the order the errors were caught,
  /// when the outermost call that is running has done its work: [flush],
  /// [mountRoot], [finalizeTree] or [unmountRoot], or the call of the
  /// `TreeBinding` that drives this owner. It is called also when that call
  /// is about to rethrow an error. A [mountRoot] that fails to mount drops
  /// what was reported during it, because the tree it describes is gone.
  ///
  /// Nothing is building then. An override may read the tree and mark
  /// elements, as with `setState`; what it marks is built by the next flush.
  /// The call that delivers is still running, so a [flush] or an
  /// [unmountRoot] made from here throws [StateError]. A mark made from here
  /// in a flush in which an error was filed counts as made during that flush;
  /// [onNeedsFlush] says when it is announced.
  ///
  /// Reports filed during the delivery are delivered by it too. An override
  /// that defers, for every report, a mark that throws gets a report for each
  /// of those marks as well, and so keeps the call that delivers from ending.
  ///
  /// When an override throws, the reports that are left are still delivered.
  /// Then one error leaves the call: the one the call was about to rethrow,
  /// or else the first an override threw. Any other is dropped.
  void reportError(TreeErrorDetails details) {
    Zone.current.handleUncaughtError(
      details.exception,
      details.stack ?? StackTrace.empty,
    );
  }

  /// Package-internal: keeps [details] until the outermost call that is
  /// running delivers it to [reportError]. One that is filed outside any call
  /// waits for the next call that delivers.
  ///
  /// A report filed during a flush, its delivery included, counts toward the
  /// bound that [onNeedsFlush] describes.
  @internal
  void fileError(TreeErrorDetails details) {
    _filedReports++;
    _reports.add(details);
  }

  /// Package-internal: hands every report to [reportError], in the order they
  /// were filed, those filed meanwhile included. What an override throws goes
  /// to [onError], and the reports after it are still delivered.
  ///
  /// [running] says what the call that delivers does, for the error of a call
  /// that is refused meanwhile.
  @internal
  void deliverReports(
    String running,
    void Function(Object error, StackTrace stackTrace) onError,
  ) {
    _delivering = running;
    try {
      while (_reports.isNotEmpty) {
        final details = _reports.removeAt(0);
        try {
          reportError(details);
        } catch (error, stackTrace) {
          onError(error, stackTrace);
        }
      }
    } finally {
      _delivering = null;
    }
  }

  /// Package-internal: whether reports are being delivered.
  @internal
  bool get isDelivering => _delivering != null;

  // Whether a call made now is the one that delivers when it is over.
  bool get _isOutermostCall => !isRunning && !holdsReports;

  // Runs the [work] of an entry point, then delivers the reports when no
  // other call does. An error of the work goes before one of an override.
  T _runAndDeliver<T>(String running, T Function() work) {
    if (!_isOutermostCall) return work();
    Object? firstError;
    StackTrace? firstStackTrace;
    void keepFirst(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    late final T result;
    try {
      result = work();
    } catch (error, stackTrace) {
      keepFirst(error, stackTrace);
    }
    deliverReports(running, keepFirst);
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
    return result;
  }

  // --- Global keys -----------------------------------------------------------

  /// Package-internal: the element that holds [key], or null.
  @internal
  Element? elementForGlobalKey(GlobalKey key) => _globalKeyElements[key];

  /// Package-internal: records [element] as the holder of [key]. Called by
  /// [Element.mount].
  @internal
  void registerGlobalKey(GlobalKey key, Element element) {
    _globalKeyElements[key] = element;
  }

  /// Package-internal: forgets [key] if [element] still holds it. Called by
  /// [Element.unmount], and for an element whose mount threw.
  ///
  /// When [element] had taken the key over from an element of another type
  /// that is still mounted, that element holds the key again: the one that
  /// displaced it is gone, so it is no longer expected to leave the tree.
  @internal
  void unregisterGlobalKey(GlobalKey key, Element element) {
    if (!identical(_globalKeyElements[key], element)) return;
    _globalKeyElements.remove(key);
    if (_displaced.isEmpty) return;
    _MovedKey? back;
    for (final record in _displaced) {
      final candidate = record.element;
      if (record.key != key || !candidate.mounted) continue;
      if (identical(candidate, element)) continue;
      back = record;
      if (candidate.active) break;
    }
    if (back != null) {
      _globalKeyElements[key] = back.element;
      _displaced.remove(back);
    }
  }

  /// Package-internal: records that [parent] reconciled a child keyed [key].
  /// [reconciling] says that the call comes from a rebuild of [parent].
  ///
  /// Throws [StateError], in release too, when another active element placed
  /// the same key in the reconcile now running and has not dropped it, and
  /// when [parent] placed it already in the rebuild it is running: one key
  /// names one place in the tree. Beneath an element that an error left before
  /// its children were all reconciled, a second place is not refused here: the
  /// finalize decides.
  @internal
  void placeGlobalKey(
    GlobalKey key,
    Element parent, {
    required bool reconciling,
  }) {
    final prior = _globalKeyPlacements[key];
    if (prior != null) {
      final bool duplicate;
      if (identical(prior, parent)) {
        duplicate = reconciling;
      } else {
        // One of the two places may be on its way out: beneath an element
        // that an error left part way, the tree is not yet what its components
        // say. Then the key moves, and a finalize that follows the next build
        // of that element finds a key that is still at two places.
        duplicate = prior.active && !mayBeStalePlaces(prior, parent);
      }
      if (duplicate) throw _duplicateGlobalKey(key, prior, parent);
    }
    _globalKeyPlacements[key] = parent;
  }

  /// Package-internal: withdraws the placement of [key] by [parent], which
  /// dropped that child.
  @internal
  void unplaceGlobalKey(GlobalKey key, Element parent) {
    if (identical(_globalKeyPlacements[key], parent)) {
      _globalKeyPlacements.remove(key);
    }
  }

  /// Package-internal: [parent] lost its child keyed [key] to another parent
  /// before it rebuilt. It must rebuild or leave the tree before the next
  /// [finalizeTree].
  @internal
  void expectRebuild(GlobalKey key, Element parent) {
    for (final record in _robbed) {
      if (identical(record.element, parent) && record.key == key) return;
    }
    _robbed.add(_MovedKey(parent, key));
  }

  /// Package-internal: [element] holds [key], and a new element of another
  /// type was created under the same key. [element] must leave the tree
  /// before the next [finalizeTree].
  @internal
  void expectDropped(GlobalKey key, Element element) {
    for (final record in _displaced) {
      if (identical(record.element, element)) return;
    }
    _displaced.add(_MovedKey(element, key));
  }

  /// Package-internal: [element] is about to rebuild. Called by
  /// [Element.rebuild].
  @internal
  void elementRebuilding(Element element) {
    if (_robbed.isNotEmpty) {
      _robbed.removeWhere((record) => identical(record.element, element));
    }
    // What it placed in an earlier rebuild of this reconcile it places anew.
    if (_globalKeyPlacements.isNotEmpty) {
      _globalKeyPlacements.removeWhere(
        (_, parent) => identical(parent, element),
      );
    }
  }

  StateError _duplicateGlobalKey(GlobalKey key, Element first, Element second) {
    if (identical(first, second)) {
      return StateError(
        'Duplicate GlobalKey $key: two children of element '
        '${first.elementId} (${first.runtimeType}) carry it at once. A '
        'GlobalKey names one element.',
      );
    }
    return StateError(
      'Duplicate GlobalKey $key: it is used at two places in the tree at '
      'once, under element ${first.elementId} (${first.runtimeType}) and '
      'under element ${second.elementId} (${second.runtimeType}). A '
      'GlobalKey names one element; a component that moves keeps its key, '
      'and its old place stops using it in the same build.',
    );
  }

  // --- Inactive elements -----------------------------------------------------

  /// Package-internal: holds [element], which its parent dropped and whose
  /// subtree has been deactivated, until [finalizeTree] or until another
  /// parent takes it by its [GlobalKey].
  @internal
  void addInactive(Element element) {
    _inactiveElements.add(element);
    // A running flush finalizes what it drops itself.
    if (!_flushing && !_finalizing) _announceFlushOwed();
  }

  /// Package-internal: runs [callback] once the next [finalizeTree] has
  /// unmounted every element that was dropped. A provider uses it to dispose
  /// a value it replaced only after the states that kept that value are
  /// disposed.
  @internal
  void runAfterFinalize(VoidCallback callback) =>
      disposeAfterFinalize(OwedDisposal(ValueKeepers(), callback));

  /// Package-internal: runs [disposal] as [runAfterFinalize] runs a callback,
  /// or lets it wait from then on while something keeps it.
  @internal
  void disposeAfterFinalize(OwedDisposal disposal) {
    _afterFinalize.add(disposal);
    if (!_flushing && !_finalizing) _announceFlushOwed();
  }

  /// Package-internal: runs [disposal] now, for a provider that unmounts, and
  /// lets what it throws leave this call. While something keeps it, it waits
  /// instead.
  @internal
  void disposeAtUnmount(OwedDisposal disposal) {
    if (_waitingDisposals.keeps(disposal, queued: _afterFinalize)) {
      _waitingDisposals.add(disposal);
      return;
    }
    _waitingDisposals.remove(disposal);
    disposal.run();
  }

  /// Package-internal: an element gave up the providers it was moved away
  /// from, so a disposal that waits may be free to run.
  @internal
  void displacedReleased() {
    // A finalize that runs, or is about to, takes what came free.
    if (_flushing || _finalizing || _unwinding) return;
    if (_waitingDisposals.ready.isNotEmpty) _announceFlushOwed();
  }

  /// Package-internal: [element] was taken by its [GlobalKey].
  @internal
  void removeInactive(Element element) {
    _inactiveElements.remove(element);
  }

  /// Package-internal: [element] left the tree. Called when an element is
  /// deactivated, whether or not it is in the dirty set.
  @internal
  void elementDeactivated(Element element) {
    _dirtyElements.remove(element);
  }

  /// Package-internal: [element] is active again, with its new depth set.
  /// Called by [Element.activate].
  ///
  /// An element that was built earlier in the running pass may build once
  /// more, because it has a new position.
  @internal
  void elementActivated(Element element) {
    _builtThisPass?.remove(element);
    if (element.dirty) _enqueue(element);
  }

  void _enqueue(Element element) {
    final wasEmpty = _dirtyElements.isEmpty;
    _dirtyElements.add(element);
    if (_builtThisPass != null) {
      // Inside the build pass the edge of the dirty set is announced as it
      // always was.
      if (wasEmpty) _announceEdge();
    } else {
      _announceFlushOwed();
    }
  }

  /// Package-internal: an element that is already filed for rebuild was
  /// marked again. Called by [Element.markNeedsRebuild].
  @internal
  void markRepeated() {
    if (_builtThisPass == null) _announceFlushOwed();
  }

  void _announceEdge() {
    final callback = _onNeedsFlush;
    if (callback == null) return;
    if (_holdsAnnouncements) {
      _heldEdge = true;
      return;
    }
    _announcedInFlush = true;
    callback();
  }

  void _announceFlushOwed() {
    if (_flushAnnounced) return;
    final callback = _onNeedsFlush;
    // With nobody to tell, nothing was announced.
    if (callback == null) return;
    if (_holdsAnnouncements) {
      _heldOwed = true;
      return;
    }
    if (_inFlushCall) {
      _announcedInFlush = true;
    } else {
      // A mark from outside starts over.
      _followsReport = false;
    }
    _flushAnnounced = true;
    try {
      callback();
    } catch (_) {
      // A callback that threw has scheduled nothing.
      _flushAnnounced = false;
      rethrow;
    }
  }

  /// Package-internal: whether [element] is filed for rebuild.
  @internal
  bool isFiledForRebuild(Element element) => _dirtyElements.contains(element);

  /// Whether a [flush] is owed: an element in the tree is dirty, an element
  /// that a reconcile dropped waits to be unmounted, or the disposal of a
  /// value is due and can run.
  ///
  /// The disposal of a value that something may still call owes no flush while
  /// it waits for that.
  ///
  /// A driver reads it to learn whether the flush it just ran left work for
  /// another, and when it attaches to a tree it did not watch.
  bool get needsFlush =>
      _buildsOwed ||
      _inactiveElements.isNotEmpty ||
      _afterFinalize.isNotEmpty ||
      _waitingDisposals.ready.isNotEmpty;

  // Throws when [member] is called while this owner is building or
  // unmounting: none of the three entry points can run inside another.
  void _checkNotRunning(String member, {bool allowAfterBuildPass = false}) {
    final String? running;
    if (_builtThisPass != null || _rebuildDepth > 0 || _mountRecord != null) {
      running = 'an element is building';
    } else if (_deactivatingRoot || _unwinding) {
      running = 'the tree is being taken down';
    } else if (_finalizing) {
      running = 'dropped elements are being unmounted';
    } else if (_flushing && !allowAfterBuildPass) {
      running = 'a flush is running';
    } else if (_delivering != null && !allowAfterBuildPass) {
      running = _delivering;
    } else {
      running = null;
    }
    if (running != null) {
      throw StateError(
        'BuildOwner.$member() called while $running. It cannot run inside a '
        'build or a disposal: call it after the running work returns, for '
        'example from a microtask.',
      );
    }
  }

  /// Unmounts every element that is still inactive: each subtree a parent
  /// dropped that no other parent took by a [GlobalKey].
  ///
  /// Subtrees come down deepest first, and within one, children before
  /// parents, so a `State.dispose` runs after those of the states beneath it.
  /// Every unmount that is owed runs even when one throws. Each error is
  /// delivered to [reportError] in a report of its own, and none is thrown.
  ///
  /// The value of a provider that something moved away from it may still call
  /// is not disposed here: a later call of this, or a later [flush], disposes
  /// it.
  ///
  /// [flush] does this after its build pass, so a tree driven by flushes
  /// never needs to call it. Call it after a reconcile made outside a flush
  /// (a direct [Element.update]), when the disposals that reconcile caused
  /// must have run before the next flush.
  ///
  /// It runs builds first: a parent that lost a child to another parent by its
  /// [GlobalKey] is built when that other place has let the child go again, as
  /// it does when its build fails, and takes the child back with its state. An
  /// error of such a build is held or reported, as in a [flush].
  ///
  /// It ends a reconcile, so it waits for one that is not over: while an
  /// element is still dirty it builds only those parents and unmounts nothing,
  /// and the [flush] that builds that element unmounts what was dropped. A
  /// rebuild that is owed may be the one that takes a dropped element by its
  /// [GlobalKey], or the one that lets go of a value a provider replaced.
  ///
  /// A [GlobalKey] that is left at two places in the tree is reported and not
  /// thrown, in release too: a parent lost its keyed child to another parent
  /// and did not rebuild, so it still declares the key. All the keys found
  /// make one report, which names the two places of each. It is not reported
  /// again while it stays at those places.
  ///
  /// Throws [StateError] when called while an element is building or from a
  /// disposal it is running.
  ///
  /// The errors the tree caught are delivered to [reportError] last, also
  /// when nothing was unmounted because an element is still dirty. Only an
  /// error that an override of it throws leaves this call.
  void finalizeTree() {
    _checkNotRunning('finalizeTree', allowAfterBuildPass: true);
    _runAndDeliver('dropped elements are being unmounted', () {
      _settleRobbedParents();
      if (!_buildsOwed) _finalize();
    });
  }

  // Whether an element in the tree still waits for a build. The dirty set
  // also files elements that an update cascade has built since.
  bool get _buildsOwed => _dirtyElements.any((element) => element.dirty);

  // Files the report of an error caught while the tree did [context].
  // [elements] is the chain of the element it came from, if there is one.
  void _fileCaught(
    String context,
    Object error,
    StackTrace stackTrace, [
    List<String> elements = const [],
  ]) => fileError(
    TreeErrorDetails(
      exception: error,
      stack: stackTrace,
      context: context,
      elements: elements,
    ),
  );

  void _finalize() {
    const context = 'finalizing the tree';
    _finalizing = true;
    try {
      // An unmount is user code and may drop further elements or defer
      // further work; drain until none is left.
      while (true) {
        final batch = _inactiveElements.toList()
          ..sort((a, b) => b.depth.compareTo(a.depth));
        _inactiveElements.clear();
        for (final element in batch) {
          // Taken back by a reconcile that an earlier unmount made.
          if (element.active) continue;
          unmountRecursively(
            element,
            (error, stackTrace, element, parent) => _fileCaught(
              context,
              error,
              stackTrace,
              describeElementChain(element, parent),
            ),
          );
        }
        if (_inactiveElements.isNotEmpty) continue;
        void file(Object error, StackTrace stackTrace) =>
            _fileCaught(context, error, stackTrace);
        if (_afterFinalize.isNotEmpty) {
          _runQueued(0, file);
        } else if (!_runReady(file)) {
          break;
        }
      }
    } finally {
      _finalizing = false;
    }

    _settleMovedKeys();
    _globalKeyPlacements.clear();
    // Nothing is owed that this did not do, unless a disposal marked an
    // element dirty.
    if (!_buildsOwed) _flushAnnounced = false;
  }

  // Runs the disposals queued from [start] on, last queued first: a value
  // built from another was queued after it, and goes before it. One that
  // something keeps waits instead. What one throws goes to [onError], and the
  // others still run.
  void _runQueued(
    int start,
    void Function(Object error, StackTrace stackTrace) onError,
  ) {
    final queued = [
      for (final disposal in _afterFinalize.sublist(start).reversed)
        if (!disposal.isDone) disposal,
    ];
    _afterFinalize.removeRange(start, _afterFinalize.length);
    // All that is kept waits before any runs: one may have to wait for another
    // that comes after it here.
    for (final disposal in queued) {
      if (_waitingDisposals.keeps(disposal)) _waitingDisposals.add(disposal);
    }
    for (final disposal in queued) {
      if (disposal.isDone || _waitingDisposals.contains(disposal)) continue;
      if (_waitingDisposals.keeps(disposal)) {
        _waitingDisposals.add(disposal);
        continue;
      }
      try {
        disposal.run();
      } catch (error, stackTrace) {
        onError(error, stackTrace);
      }
    }
  }

  // Runs the disposals that wait no longer, and says whether there was one.
  bool _runReady(void Function(Object error, StackTrace stackTrace) onError) {
    final ready = _waitingDisposals.ready;
    // All out first: each is run here, also the ones after one that throws.
    ready.forEach(_waitingDisposals.remove);
    for (final disposal in ready) {
      try {
        disposal.run();
      } catch (error, stackTrace) {
        onError(error, stackTrace);
      }
    }
    return ready.isNotEmpty;
  }

  // Settles what was recorded about keys that moved, and files one report for
  // every key found at two places that has not been reported at that second
  // place yet.
  //
  // A record whose element sits under a build that failed is left alone: the
  // element holds a component an ancestor was replacing when it threw, and
  // what the ancestor declares now is decided when it is built again.
  void _settleMovedKeys() {
    final duplicates = <_Duplicate>[];
    final childless = <Element>[];
    _robbed.removeWhere((record) {
      final parent = record.element;
      if (!parent.active) return true;
      if (buildFailedAtOrAbove(parent)) return false;
      final holder = _globalKeyElements[record.key];
      if (holder == null || !holder.active) {
        // Whoever took the child has let it go again, and the parent did not
        // get it back. It still declares the child and holds none.
        childless.add(parent);
        return true;
      }
      // It still declares a key that another place holds. Each second place
      // is reported once; the record stays until the parent rebuilds or the
      // other place lets go.
      final other = parentOf(holder) ?? holder;
      if (!identical(record.reportedAt, other)) {
        duplicates.add(_Duplicate(record, parent, other));
      }
      return false;
    });
    _displaced.removeWhere((record) {
      final element = record.element;
      if (!element.active) return true;
      final holder = _globalKeyElements[record.key];
      if (holder == null || identical(holder, element)) return true;
      if (buildFailedAtOrAbove(element)) return false;
      // The record stays, so that the element holds the key again when the
      // one that displaced it goes.
      if (!holder.active) return false;
      final other = parentOf(holder) ?? holder;
      if (!identical(record.reportedAt, other)) {
        duplicates.add(_Duplicate(record, parentOf(element) ?? element, other));
      }
      return false;
    });
    // After the walk: a mark made in it would hide another key of the same
    // parent.
    childless.forEach(markBuildFailed);
    if (duplicates.isEmpty) return;
    for (final found in duplicates) {
      found.record.reportedAt = found.secondPlace;
    }
    _fileCaught(
      'finalizing the tree',
      _duplicateGlobalKeys(duplicates),
      StackTrace.current,
    );
  }

  StateError _duplicateGlobalKeys(List<_Duplicate> duplicates) {
    final first = duplicates.first;
    final error = _duplicateGlobalKey(
      first.record.key,
      first.firstPlace,
      first.secondPlace,
    );
    if (duplicates.length == 1) return error;
    final others = [
      for (final found in duplicates.skip(1))
        '${found.record.key} (under element ${found.firstPlace.elementId} '
            'and under element ${found.secondPlace.elementId})',
    ];
    return StateError(
      '${error.message} Also at two places: ${others.join(', ')}.',
    );
  }

  /// Package-internal: the element that held [key] before an element of
  /// another type took it over, if [newComponent] can update it. It holds
  /// the key again, and the element that took it over is expected to leave
  /// the tree.
  @internal
  Element? reinstateDisplaced(GlobalKey key, Component newComponent) {
    _MovedKey? back;
    for (final record in _displaced) {
      final candidate = record.element;
      if (record.key != key || !candidate.mounted) continue;
      if (!Component.canUpdate(candidate.component, newComponent)) continue;
      back = record;
      if (candidate.active) break;
    }
    if (back == null) return null;
    final current = _globalKeyElements[key];
    _displaced.remove(back);
    _globalKeyElements[key] = back.element;
    if (current != null && !identical(current, back.element)) {
      expectDropped(key, current);
    }
    return back.element;
  }

  /// Package-internal: runs [build] with [element] installed as the current
  /// debug build target, restoring the enclosing target even when it throws.
  ///
  /// [build] executes exactly once in every build mode. Target bookkeeping is
  /// assertion-only; the count of running rebuilds is kept in every mode.
  @internal
  void runElementBuild(Element element, VoidCallback build) {
    Element? previousTarget;
    assert(() {
      previousTarget = _debugCurrentBuildTarget;
      _debugCurrentBuildTarget = element;
      return true;
    }());
    _rebuildDepth++;
    try {
      build();
    } finally {
      _rebuildDepth--;
      // A reconcile made outside a flush ends with its outermost rebuild:
      // what it placed is settled, and the next one starts clean.
      if (_rebuildDepth == 0 && !_flushing && _mountRecord == null) {
        _globalKeyPlacements.clear();
      }
      assert(() {
        _debugCurrentBuildTarget = previousTarget;
        return true;
      }());
    }
  }

  /// Legacy spelling for [runElementBuild].
  @Deprecated('Use runElementBuild instead.')
  void runBranchBuild(Element element, VoidCallback build) =>
      runElementBuild(element, build);

  /// Package-internal: records [element] as mounted by the root mount now
  /// running.
  ///
  /// Called only by [Element.mount]. Records only while [mountRoot] runs;
  /// at any other time it does nothing.
  @internal
  void recordMount(Element element) => _mountRecord?.add(element);

  /// Mounts [component] as the root element of this owner's tree.
  ///
  /// An error of a build is held where it was thrown, by the nearest element
  /// that has one child and shows nothing itself: a stand-in is put
  /// in the place of that child, the error is reported, and this returns. The
  /// root is such an element when it is a stateless or a stateful component,
  /// a hook component, an inherited one, a provider or a `Nest`.
  ///
  /// The mount throws when an error reaches the root with no such element on
  /// its way: from a hook of the root itself, such as `State.initState`, or,
  /// under a root that has many children or that is rendered, from a hook of
  /// one of them. Then nothing stays mounted: every element the mount had
  /// already attached is deactivated and unmounted, children before parents,
  /// so each `State.dispose` that is owed runs once and each value a provider
  /// created is disposed. The original error then propagates unchanged, with
  /// its original stack trace, and this owner holds no root: [unmountRoot] and
  /// [dispose] do nothing, and a later [mountRoot] is accepted.
  ///
  /// An error thrown by a teardown during that unwind is dropped, so the
  /// caller always sees the mount error. An element whose own teardown threw
  /// is left as that teardown left it, as it would be under [unmountRoot].
  ///
  /// A mount made outside a flush also ends as a flush does, as
  /// [finalizeTree] describes. A [GlobalKey] that the mounted tree uses at two
  /// places, and a disposal that throws there, do not fail the mount: each is
  /// reported and the root stays mounted.
  ///
  /// The errors the tree caught are delivered to [reportError] last, when the
  /// root is mounted. A mount that fails delivers nothing, and drops the
  /// reports of what it had mounted. When an override of [reportError]
  /// throws, the reports that are left are still delivered, and then this is
  /// a mount that throws: the tree is taken down as described above, and the
  /// first error an override threw propagates. Under a `TreeBinding` the
  /// first frame delivers, and not the mount.
  ///
  /// Throws [StateError] when [flush], [finalizeTree] or [unmountRoot] is
  /// called from a build this mount runs.
  Element mountRoot(Component component) {
    assert(
      _root == null,
      'mountRoot called with an existing root; call unmountRoot() first',
    );
    final outermost = _isOutermostCall;
    final reportsBefore = _reports.length;
    final element = component.createElement();
    element.owner = this;
    final enclosing = _mountRecord;
    final record = _mountRecord = <Element>[];
    final deferredBefore = _afterFinalize.length;
    try {
      element.mount(null, null);
    } catch (error, stackTrace) {
      _mountRecord = enclosing;
      _unwindFailedMount(record, deferredBefore);
      _reports.length = reportsBefore;
      Error.throwWithStackTrace(error, stackTrace);
    }
    _mountRecord = enclosing;
    // A root mount is not a flush, so it finishes its own work: what it
    // dropped is unmounted, what it placed is settled, and a key it left at
    // two places is reported, now. A mount that left an element dirty leaves
    // that to the flush it owes, and so does a parent that is built here to
    // get its child back.
    if (enclosing == null &&
        !_flushing &&
        !_finalizing &&
        _rebuildDepth == 0 &&
        !_buildsOwed) {
      _settleRobbedParents();
      if (!_buildsOwed) _finalize();
    }
    _root = element;
    if (outermost) _deliverMountReports();
    return element;
  }

  // Delivers the reports of a [mountRoot] that succeeded. When an override
  // throws, that mount is one that throws, so it leaves nothing mounted.
  void _deliverMountReports() {
    Object? firstError;
    StackTrace? firstStackTrace;
    deliverReports('the root is being mounted', (error, stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    });
    if (firstError == null) return;
    final wasUnwinding = _unwinding;
    _unwinding = true;
    try {
      // From the root and not from the mount record: an override may have
      // mounted more by a direct update.
      _takeRootDown();
    } catch (_) {
      // The caller is owed the error of the override.
    } finally {
      _unwinding = wasUnwinding;
      // They describe a tree that is gone.
      _reports.clear();
    }
    Error.throwWithStackTrace(firstError!, firstStackTrace!);
  }

  // Unmounts what a failed [mountRoot] left mounted. Only the unreachable
  // tops are taken down directly: an element some recorded element reports
  // as a child comes down with that parent's subtree. Walking the record
  // backwards takes every unreachable descendant before its unreachable
  // ancestor, because a descendant always mounts after its ancestor.
  void _unwindFailedMount(List<Element> record, int deferredBefore) {
    final wasUnwinding = _unwinding;
    _unwinding = true;
    try {
      _unwind(record, deferredBefore);
    } finally {
      _unwinding = wasUnwinding;
    }
  }

  void _unwind(List<Element> record, int deferredBefore) {
    final live = [
      for (final element in record)
        if (element.mounted) element,
    ];
    final attached = <Element>{};
    for (final element in live) {
      element.visitChildren(attached.add);
    }
    // A teardown error never replaces the mount error the caller is owed; an
    // element whose own teardown threw stays as that teardown left it.
    void drop(Object _, StackTrace _, Element _, Element? _) {}
    for (final element in live.reversed) {
      if (attached.contains(element) || !element.mounted) continue;
      try {
        deactivateRecursively(element);
      } catch (_) {}
      _inactiveElements.remove(element);
      unmountRecursively(element, drop);
    }
    // What the failed mount itself dropped on the way.
    final dropped = _inactiveElements.where(record.contains).toList();
    _inactiveElements.removeAll(dropped);
    for (final element in dropped) {
      unmountRecursively(element, drop);
    }
    _dirtyElements.removeAll(record);
    _robbed.removeWhere((moved) => record.contains(moved.element));
    _displaced.removeWhere((moved) => record.contains(moved.element));
    _globalKeyPlacements.removeWhere((_, parent) => record.contains(parent));
    // What the failed mount deferred to a finalize it will not reach: the
    // values its providers replaced, and those that waited. Their subtree is
    // down now.
    void dropError(Object _, StackTrace _) {}
    if (_afterFinalize.length > deferredBefore) {
      _runQueued(deferredBefore, dropError);
    }
    while (_runReady(dropError)) {}
    if (_dirtyElements.isEmpty &&
        _inactiveElements.isEmpty &&
        _afterFinalize.isEmpty) {
      _flushAnnounced = false;
    }
  }

  /// Adds [element] to the dirty set; called by [Element.markNeedsRebuild].
  ///
  /// Throws [StateError] when [element] has already been built in the flush
  /// pass now running: rebuilding it again would drain forever. The common
  /// cause is a state change made from inside `build()` (setState during
  /// build) — move it to an event handler or a passive effect.
  void scheduleRebuildFor(Element element) {
    final builtThisPass = _builtThisPass;
    if (builtThisPass != null && builtThisPass.contains(element)) {
      throw StateError(
        'element ${element.elementId} was re-dirtied after it had already '
        'been built in this flush pass. An element that rebuilt itself '
        'during its '
        'own build (setState during build), or that a later build re-dirties, '
        'would loop the drain forever. Move the state change to an event '
        'handler or a passive effect.',
      );
    }
    assert(
      _debugCurrentBuildTarget == null ||
          _debugIsDescendantOf(element, _debugCurrentBuildTarget!),
      'element ${element.elementId} (${element.runtimeType}) was marked dirty '
      'while element ${_debugCurrentBuildTarget?.elementId} '
      '(${_debugCurrentBuildTarget.runtimeType}) was building. An element '
      'dirtied during build must be a descendant of the element currently '
      'building. Parents build before children, so a dirty descendant is '
      'always built; any other element may not be visited in this flush pass.',
    );
    _enqueue(element);
  }

  bool _debugIsDescendantOf(Element candidate, Element target) {
    while (candidate.depth > target.depth) {
      final parent = parentOf(candidate);
      if (parent == null) return false;
      candidate = parent;
    }
    return identical(candidate, target);
  }

  /// Drains the dirty set in depth order (parents before children),
  /// rebuilding each element, and returns the elements this call actually
  /// rebuilt, in flush order — the drained dirty set exposed to render
  /// backends.
  ///
  /// A drained element is included iff it was still active and dirty when
  /// drained, also when its build threw. An element that was force-rebuilt
  /// earlier by an update cascade (which clears its dirty flag) is drained but
  /// excluded — it was not rebuilt by this call. An element that its parent
  /// dropped leaves the dirty set and is not built.
  /// Branches dirtied mid-flush are rebuilt in the same pass and included —
  /// but a element already built in this pass may not be re-dirtied; that
  /// throws [StateError] (see [scheduleRebuildFor]).
  ///
  /// The one build per element per pass counts the builds this drain makes.
  /// A rebuild made by an update cascade is not counted, and an element that
  /// another parent takes by its [GlobalKey] may build once more at its new
  /// position.
  ///
  /// A flush always finishes: every dirty element is built and what was
  /// dropped is unmounted, whatever a build throws. An error of a build is
  /// reported. The element that was building holds it when it has one child
  /// and shows nothing itself, and puts a stand-in beneath it; an error of a
  /// hook, such as `State.initState`, is held by the nearest such element
  /// above. An error that no element holds, such as one of a
  /// `State.didChangeDependencies` that runs because a watched value changed,
  /// is caught here: nothing is put in place, the element is listed among
  /// those rebuilt, and the drain goes on.
  ///
  /// Nothing is built again because its build failed. It is built at its next
  /// ordinary rebuild.
  ///
  /// When the dirty set is empty, a parent that lost a child to another parent
  /// by its [GlobalKey] gets it back, with its state, when that other place
  /// has let it go again. It is built once more for that, and listed. This
  /// happens once in a flush. A keyed child that nobody has by then is
  /// unmounted.
  ///
  /// When the build pass is over, every element that was dropped and not taken
  /// again is unmounted, as [finalizeTree] describes. That runs outside the
  /// pass, so a `dispose` that marks an element dirty is accepted, and that
  /// element builds in the next flush.
  ///
  /// The errors the tree caught are delivered to [reportError] last, when
  /// nothing is building and what was dropped is unmounted. When an error was
  /// filed during this flush, what was
  /// marked during it is announced once, and not at all when the flush before
  /// it did the same; see [onNeedsFlush].
  ///
  /// It throws only for a call at the wrong time and for an error of an
  /// override of [reportError]: [StateError] when called while an element is
  /// building or while another flush runs, because a flush cannot be nested.
  List<Element> flush() {
    _checkNotRunning('flush');
    _holdsAnnouncements = _followsReport;
    _followsReport = false;
    _announcedInFlush = false;
    _heldEdge = false;
    _heldOwed = false;
    final filedBefore = _filedReports;
    _inFlushCall = true;
    final List<Element> rebuilt;
    try {
      rebuilt = _runAndDeliver('a flush is running', _flush);
    } catch (_) {
      _inFlushCall = false;
      try {
        _announceHeld();
      } catch (_) {
        // The caller is owed the error of the flush.
      }
      rethrow;
    }
    _inFlushCall = false;
    final reported = _filedReports != filedBefore;
    if (!_holdsAnnouncements) {
      _followsReport = reported && _announcedInFlush;
    } else if (reported) {
      // The second in a row: what was marked during it stays owed.
      _holdsAnnouncements = false;
      _followsReport = true;
    } else {
      _announceHeld();
    }
    return rebuilt;
  }

  // Makes the calls of onNeedsFlush that the flush held back, if it held any.
  void _announceHeld() {
    if (!_holdsAnnouncements) return;
    _holdsAnnouncements = false;
    // The callback runs as it does inside the flush, which refuses another.
    _flushing = true;
    try {
      if (_heldEdge) _announceEdge();
      if (_heldOwed) _announceFlushOwed();
    } finally {
      _flushing = false;
    }
  }

  List<Element> _flush() {
    // In the order they were built, each once.
    final rebuilt = <Element>{};
    _flushing = true;
    _flushAnnounced = false;
    // Left by a reconcile made outside a flush that threw.
    _globalKeyPlacements.clear();
    _builtThisPass = <Element>{};
    try {
      try {
        while (_dirtyElements.isNotEmpty) {
          _buildNextDirty(rebuilt);
        }
        _settleRobbedParents(rebuilt);
      } finally {
        _builtThisPass = null;
      }
      _finalize();
    } finally {
      _flushing = false;
    }
    return List.of(rebuilt);
  }

  // Takes the first element out of the dirty set, builds it, and adds it to
  // [rebuilt] when it did wait for a build.
  void _buildNextDirty(Set<Element> rebuilt) {
    final element = _dirtyElements.first;
    _dirtyElements.remove(element);
    // Recorded BEFORE the rebuild: a element that re-dirties itself during its
    // own build must trip the guard at the call site, not queue a second build
    // of the same element.
    _builtThisPass!.add(element);
    if (element.active && element.dirty) rebuilt.add(element);
    _rebuildAndReport(element);
  }

  // Builds [element]. An error that nothing beneath it held, and that it did
  // not hold itself, is reported: nothing is put in place, and the element is
  // built again at its next ordinary rebuild.
  void _rebuildAndReport(Element element, {bool force = false}) {
    try {
      element.rebuild(force: force);
    } catch (error, stackTrace) {
      _listsLost = true;
      _fileCaught(
        'while rebuilding dirty elements',
        error,
        stackTrace,
        describeElementChain(element, parentOf(element)),
      );
    }
  }

  // Gives every parent that was robbed of a keyed child its child back, when
  // the place that took it has let it go again. The child is inactive then
  // and still has its state, so the parent takes it as any other parent would.
  //
  // Which parents build is decided once, here, and not again when one of them
  // is robbed anew: two parents that each declare a key, and are each robbed
  // by the other's subtree, would take turns without end.
  //
  // With [rebuilt], as in a flush, whatever is dirty by then builds too, in
  // the order of the dirty set, and what is built is added to it. Without it,
  // as outside a flush, only the robbed parents build.
  void _settleRobbedParents([Set<Element>? rebuilt]) {
    final pending = <Element>{
      for (final record in _robbed)
        if (record.element.active && !_isHeld(record.key)) record.element,
    };
    if (pending.isEmpty) return;
    // A pass of its own, which starts as a flush does.
    _globalKeyPlacements.clear();
    _builtThisPass?.clear();
    while (true) {
      Element? parent;
      for (final candidate in pending) {
        // One that is out of the tree waits: a parent that builds may take it
        // back.
        if (!candidate.active) continue;
        if (parent == null || _buildOrder(candidate, parent) < 0) {
          parent = candidate;
        }
      }
      if (rebuilt != null &&
          _dirtyElements.isNotEmpty &&
          (parent == null || _buildOrder(_dirtyElements.first, parent) < 0)) {
        _buildNextDirty(rebuilt);
        continue;
      }
      if (parent == null) return;
      pending.remove(parent);
      // It may have been built since, or another place may hold its key.
      if (!_robbed.any(
        (record) => identical(record.element, parent) && !_isHeld(record.key),
      )) {
        continue;
      }
      if (rebuilt != null) {
        // When it is dirty too, this is the build it waits for.
        _dirtyElements.remove(parent);
        _builtThisPass!.add(parent);
        rebuilt.add(parent);
      } else {
        _listsLost = true;
      }
      _rebuildAndReport(parent, force: true);
    }
  }

  // Whether an element in the tree holds [key]: the registered one, or one
  // that an element of another type displaced.
  bool _isHeld(GlobalKey key) =>
      (_globalKeyElements[key]?.active ?? false) ||
      _displaced.any((record) => record.key == key && record.element.active);

  /// Takes the current root and its whole tree down, if there is one: every
  /// element is deactivated, then unmounted, children before parents. Nothing
  /// is mounted and nothing is inactive when it returns, even when a
  /// `deactivate` or a `dispose` throws: each such error is delivered to
  /// [reportError] in a report of its own, and none is thrown.
  ///
  /// The errors the tree caught are delivered to [reportError] last, when the
  /// tree is down, also when there was no root. Only an error that an
  /// override of it throws leaves this call.
  ///
  /// Throws [StateError] when called while an element is building, while a
  /// flush runs, or from a disposal.
  void unmountRoot() {
    _checkNotRunning('unmountRoot');
    _runAndDeliver('the tree is being taken down', _takeRootDown);
  }

  void _takeRootDown() {
    final root = _root;
    _root = null;
    if (root != null && root.active) {
      _deactivatingRoot = true;
      try {
        deactivateRecursively(
          root,
          onError: (error, stackTrace, element, parent) => _fileCaught(
            'taking the tree down',
            error,
            stackTrace,
            describeElementChain(element, parent),
          ),
        );
      } finally {
        _deactivatingRoot = false;
      }
      _inactiveElements.add(root);
    }
    _finalize();
  }

  /// Unmounts the root, as [unmountRoot] does, and clears the dirty set.
  void dispose() {
    unmountRoot();
    _dirtyElements.clear();
    _flushAnnounced = false;
    _followsReport = false;
  }
}

// What the owner remembers about a GlobalKey that moved: [element] is the
// parent a keyed child was taken from, or the element another one displaced.
final class _MovedKey {
  _MovedKey(this.element, this.key);

  final Element element;
  final GlobalKey key;

  // The second place this key was last reported at, or null.
  Element? reportedAt;
}

// A key found at two places at a finalize.
final class _Duplicate {
  _Duplicate(this.record, this.firstPlace, this.secondPlace);

  final _MovedKey record;
  final Element firstPlace;

  // What the record remembers as reported.
  final Element secondPlace;
}

/// Legacy name for [BuildOwner].
@Deprecated('Use BuildOwner instead.')
typedef TreeOwner = BuildOwner;
