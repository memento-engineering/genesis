import 'dart:collection';

import 'package:meta/meta.dart';

import 'component.dart';
import 'element.dart';
import 'key.dart';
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
  final SplayTreeSet<Element> _dirtyElements = SplayTreeSet((a, b) {
    final d = a.depth.compareTo(b.depth);
    return d != 0 ? d : mountOrderOf(a).compareTo(mountOrderOf(b));
  });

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
  // was taken. One that is still active and has not rebuilt by the finalize
  // still declares the key. An entry outlives a finalize only while a build
  // above its parent has failed and not been made good: that build may be
  // the one that would have rebuilt the parent.
  final Map<Element, GlobalKey> _awaitingRebuild = {};

  // Elements whose key went to a new element of another type. One that is
  // still active at the finalize is a duplicate. Kept past a finalize on the
  // same condition as [_awaitingRebuild].
  final Map<Element, GlobalKey> _awaitingDrop = {};

  /// Called when a [flush] becomes owed: when an element is marked dirty, and
  /// when a reconcile made outside a flush drops an element, which only a
  /// flush unmounts. Outside a flush it is called once, for the first such
  /// work, and not again until a [flush] has started or a [finalizeTree] has
  /// left nothing owed; so a mark made after a flush that threw is announced
  /// again, even a mark on an element that was dirty already.
  ///
  /// Inside the build pass of a flush it is also called on the
  /// empty→non-empty edge of the dirty set, for work that pass drains itself.
  /// A call made while a flush runs its disposals, after the build pass, is
  /// for work the next flush does.
  ///
  /// Assigning a callback starts over: the next mark is announced to it,
  /// whatever was announced before. Work that was already owed when the
  /// callback was assigned is not announced, so a driver that attaches to a
  /// tree it did not watch flushes once itself. A driver that was called and
  /// then gave up the flush it scheduled assigns its callback again, or it
  /// is not called for the marks that follow.
  ///
  /// A callback must not call [flush] itself: schedule it, for example in a
  /// microtask. [flush] refuses to run inside another flush.
  VoidCallback? get onNeedsFlush => _onNeedsFlush;
  set onNeedsFlush(VoidCallback? callback) {
    _onNeedsFlush = callback;
    _flushAnnounced = false;
  }

  VoidCallback? _onNeedsFlush;

  // Whether onNeedsFlush was called, outside a build pass, for work that no
  // flush has started on since.
  bool _flushAnnounced = false;

  // True while flush() runs, its disposals included.
  bool _flushing = false;

  // True while finalizeTree() unmounts.
  bool _finalizing = false;

  // How many Element.rebuild calls are on the stack.
  int _rebuildDepth = 0;

  // True while unmountRoot() deactivates the tree.
  bool _deactivatingRoot = false;

  // Work to do once the next finalize has unmounted what was dropped.
  final List<VoidCallback> _afterFinalize = [];

  Element? _root;
  int _nextId = 0;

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
    if (_awaitingDrop.isEmpty) return;
    Element? displaced;
    for (final MapEntry(key: candidate, value: itsKey)
        in _awaitingDrop.entries) {
      if (itsKey != key || !candidate.mounted) continue;
      if (identical(candidate, element)) continue;
      displaced = candidate;
      if (candidate.active) break;
    }
    if (displaced != null) {
      _globalKeyElements[key] = displaced;
      _awaitingDrop.remove(displaced);
    }
  }

  /// Package-internal: records that [parent] reconciled a child keyed [key].
  /// [reconciling] says that the call comes from a rebuild of [parent].
  ///
  /// Throws [StateError], in release too, when another active element placed
  /// the same key in the reconcile now running and has not dropped it, and
  /// when [parent] placed it already in the rebuild it is running: one key
  /// names one place in the tree.
  @internal
  void placeGlobalKey(
    GlobalKey key,
    Element parent, {
    required bool reconciling,
  }) {
    final prior = _globalKeyPlacements[key];
    if (prior != null) {
      final duplicate = identical(prior, parent) ? reconciling : prior.active;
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
    _awaitingRebuild[parent] = key;
  }

  /// Package-internal: [element] holds [key], and a new element of another
  /// type was created under the same key. [element] must leave the tree
  /// before the next [finalizeTree].
  @internal
  void expectDropped(GlobalKey key, Element element) {
    _awaitingDrop[element] = key;
  }

  /// Package-internal: [element] is about to rebuild. Called by
  /// [Element.rebuild].
  @internal
  void elementRebuilding(Element element) {
    if (_awaitingRebuild.isNotEmpty) _awaitingRebuild.remove(element);
    // What it placed in an earlier rebuild of this reconcile it places anew.
    if (_globalKeyPlacements.isNotEmpty) {
      _globalKeyPlacements.removeWhere(
        (_, parent) => identical(parent, element),
      );
    }
  }

  // [parent] lost its keyed child to a take whose element has since left the
  // tree, and never rebuilt.
  StateError _lostGlobalKeyChild(GlobalKey key, Element parent) {
    return StateError(
      'GlobalKey $key: element ${parent.elementId} (${parent.runtimeType}) '
      'declares a child with this key but no longer holds one. Another place '
      'took that child while this element still declared it, and the build '
      'that took it failed or dropped it again. A GlobalKey names one '
      'element: remove the key from one of the two places, then rebuild this '
      'element.',
    );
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
  void runAfterFinalize(VoidCallback callback) {
    _afterFinalize.add(callback);
    if (!_flushing && !_finalizing) _announceFlushOwed();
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
      if (wasEmpty) _onNeedsFlush?.call();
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

  void _announceFlushOwed() {
    if (_flushAnnounced) return;
    final callback = _onNeedsFlush;
    // With nobody to tell, nothing was announced.
    if (callback == null) return;
    _flushAnnounced = true;
    callback();
  }

  // Throws when [member] is called while this owner is building or
  // unmounting: none of the three entry points can run inside another.
  void _checkNotRunning(String member, {bool allowAfterBuildPass = false}) {
    final String? running;
    if (_builtThisPass != null || _rebuildDepth > 0 || _mountRecord != null) {
      running = 'an element is building';
    } else if (_deactivatingRoot) {
      running = 'the tree is being taken down';
    } else if (_finalizing) {
      running = 'dropped elements are being unmounted';
    } else if (_flushing && !allowAfterBuildPass) {
      running = 'a flush is running';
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
  /// Every unmount that is owed runs even when one throws; the first error is
  /// rethrown once all have run.
  ///
  /// [flush] does this after its build pass, so a tree driven by flushes
  /// never needs to call it. Call it after a reconcile made outside a flush
  /// (a direct [Element.update]), when the disposals that reconcile caused
  /// must have run before the next flush.
  ///
  /// It ends a reconcile, so it waits for one that is not over: while an
  /// element is still dirty it does nothing, and the [flush] that builds that
  /// element unmounts what was dropped. A rebuild that is owed may be the one
  /// that takes a dropped element by its [GlobalKey], or the one that lets go
  /// of a value a provider replaced.
  ///
  /// Throws [StateError], in release too, when a [GlobalKey] is left at two
  /// places in the tree: a parent lost its keyed child to another parent and
  /// did not rebuild, so it still declares the key. Also throws [StateError]
  /// when called while an element is building or from a disposal it is
  /// running.
  void finalizeTree() {
    _checkNotRunning('finalizeTree', allowAfterBuildPass: true);
    if (_buildsOwed) return;
    _finalize();
  }

  // Whether an element in the tree still waits for a build. The dirty set
  // also files elements that an update cascade has built since.
  bool get _buildsOwed => _dirtyElements.any((element) => element.dirty);

  void _finalize() {
    Object? firstError;
    StackTrace? firstStackTrace;
    void keepFirst(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    _finalizing = true;
    try {
      // An unmount is user code and may drop further elements or defer
      // further work; drain until none is left.
      while (_inactiveElements.isNotEmpty || _afterFinalize.isNotEmpty) {
        final batch = _inactiveElements.toList()
          ..sort((a, b) => b.depth.compareTo(a.depth));
        _inactiveElements.clear();
        for (final element in batch) {
          // Taken back by a reconcile that an earlier unmount made.
          if (element.active) continue;
          unmountRecursively(element, keepFirst);
        }
        if (_inactiveElements.isNotEmpty) continue;
        final deferred = List.of(_afterFinalize);
        _afterFinalize.clear();
        // Last queued first: a value built from another was queued after it,
        // and goes before it.
        for (final callback in deferred.reversed) {
          try {
            callback();
          } catch (error, stackTrace) {
            keepFirst(error, stackTrace);
          }
        }
      }
    } finally {
      _finalizing = false;
    }

    final duplicate = _takeDuplicateGlobalKey();
    _globalKeyPlacements.clear();
    // Nothing is owed that this did not do, unless a disposal marked an
    // element dirty.
    if (!_buildsOwed) _flushAnnounced = false;

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
    if (duplicate != null) throw duplicate;
  }

  // Settles what was recorded about keys that moved: the first key that is
  // left at two places, or null. An entry whose element sits under a build
  // that failed is kept for the finalize that follows a good build there;
  // every other entry is settled now.
  StateError? _takeDuplicateGlobalKey() {
    StateError? duplicate;
    _awaitingRebuild.removeWhere((parent, key) {
      if (!parent.active) return true;
      if (buildFailedAtOrAbove(parent)) return false;
      if (duplicate == null) {
        final holder = _globalKeyElements[key];
        final holderParent = holder != null && holder.active
            ? debugParentOf(holder)
            : null;
        duplicate = holderParent == null
            ? _lostGlobalKeyChild(key, parent)
            : _duplicateGlobalKey(key, parent, holderParent);
      }
      return true;
    });
    _awaitingDrop.removeWhere((element, key) {
      if (!element.active) return true;
      if (buildFailedAtOrAbove(element)) return false;
      if (duplicate == null) {
        final holder = _globalKeyElements[key];
        duplicate = _duplicateGlobalKey(
          key,
          debugParentOf(element) ?? element,
          (holder == null ? null : debugParentOf(holder)) ?? element,
        );
      }
      return true;
    });
    return duplicate;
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
  /// When the mount throws, nothing stays mounted: every element the mount
  /// had already attached is deactivated and unmounted, children before
  /// parents, so each `State.dispose` that is owed runs once and each value a
  /// provider created is disposed. The original error then propagates unchanged, with its
  /// original stack trace, and this owner holds no root: [unmountRoot] and
  /// [dispose] do nothing, and a later [mountRoot] is accepted.
  ///
  /// An error thrown by a teardown during that unwind is dropped, so the
  /// caller always sees the mount error. An element whose own teardown threw
  /// is left as that teardown left it, as it would be under [unmountRoot].
  ///
  /// A mount made outside a flush also ends as a flush does, as
  /// [finalizeTree] describes. A [GlobalKey] that the mounted tree uses at
  /// two places therefore throws here, and the mount is unwound like any
  /// other that throws.
  ///
  /// Throws [StateError] when [flush], [finalizeTree] or [unmountRoot] is
  /// called from a build this mount runs.
  Element mountRoot(Component component) {
    assert(
      _root == null,
      'mountRoot called with an existing root; call unmountRoot() first',
    );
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
      Error.throwWithStackTrace(error, stackTrace);
    }
    _mountRecord = enclosing;
    // A root mount is not a flush, so it finishes its own work: what it
    // dropped is unmounted, what it placed is settled, and a key it left at
    // two places is reported, now. A mount that left an element dirty leaves
    // that to the flush it owes.
    if (enclosing == null &&
        !_flushing &&
        !_finalizing &&
        _rebuildDepth == 0 &&
        !_buildsOwed) {
      try {
        _finalize();
      } catch (error, stackTrace) {
        _unwindFailedMount(record, deferredBefore);
        Error.throwWithStackTrace(error, stackTrace);
      }
    }
    _root = element;
    return element;
  }

  // Unmounts what a failed [mountRoot] left mounted. Only the unreachable
  // tops are taken down directly: an element some recorded element reports
  // as a child comes down with that parent's subtree. Walking the record
  // backwards takes every unreachable descendant before its unreachable
  // ancestor, because a descendant always mounts after its ancestor.
  void _unwindFailedMount(List<Element> record, int deferredBefore) {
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
    void drop(Object error, StackTrace stackTrace) {}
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
    for (final element in record) {
      _awaitingRebuild.remove(element);
      _awaitingDrop.remove(element);
    }
    _globalKeyPlacements.removeWhere((_, parent) => record.contains(parent));
    // What the failed mount deferred to a finalize it will not reach: the
    // values its providers replaced. Their subtree is down now.
    if (_afterFinalize.length > deferredBefore) {
      final deferred = _afterFinalize.sublist(deferredBefore);
      _afterFinalize.removeRange(deferredBefore, _afterFinalize.length);
      for (final callback in deferred.reversed) {
        try {
          callback();
        } catch (_) {}
      }
    }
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
      final parent = debugParentOf(candidate);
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
  /// drained. A element that was force-rebuilt earlier by an update cascade
  /// (the update cascade clears its dirty flag) is drained but excluded — it
  /// was not rebuilt by this call. An element that its parent dropped leaves
  /// the dirty set and is not built.
  /// Branches dirtied mid-flush are rebuilt in the same pass and included —
  /// but a element already built in this pass may not be re-dirtied; that
  /// throws [StateError] (see [scheduleRebuildFor]).
  ///
  /// The one build per element per pass counts the builds this drain makes.
  /// A rebuild made by an update cascade is not counted, and an element that
  /// another parent takes by its [GlobalKey] may build once more at its new
  /// position.
  ///
  /// When the build pass is over, [finalizeTree] unmounts every element that
  /// was dropped and not taken again. That runs outside the pass, so a
  /// `dispose` that marks an element dirty is accepted, and that element
  /// builds in the next flush. When the build pass throws, the elements it
  /// dropped stay inactive, and the elements it did not reach stay dirty,
  /// until the next [flush]; [onNeedsFlush] is not called for them, so a
  /// driver that catches the error flushes again itself.
  ///
  /// Throws [StateError] when called while an element is building or while
  /// another flush runs: a flush cannot be nested.
  List<Element> flush() {
    _checkNotRunning('flush');
    final rebuilt = <Element>[];
    _flushing = true;
    _flushAnnounced = false;
    // Left by a reconcile made outside a flush that threw.
    _globalKeyPlacements.clear();
    final builtThisPass = _builtThisPass = <Element>{};
    try {
      try {
        while (_dirtyElements.isNotEmpty) {
          final element = _dirtyElements.first;
          _dirtyElements.remove(element);
          // Recorded BEFORE the rebuild: a element that re-dirties itself
          // during its own build must trip the guard at the call site, not
          // queue a second build of the same element.
          builtThisPass.add(element);
          final willRebuild = element.active && element.dirty;
          element.rebuild();
          if (willRebuild) rebuilt.add(element);
        }
      } catch (_) {
        // The pass did not finish. What it placed is placed again by the
        // next one; what it recorded about a key that moved is settled by
        // the finalize that follows a good build.
        _globalKeyPlacements.clear();
        rethrow;
      } finally {
        _builtThisPass = null;
      }
      _finalize();
    } finally {
      _flushing = false;
    }
    return rebuilt;
  }

  /// Takes the current root and its whole tree down, if there is one: every
  /// element is deactivated, then unmounted, children before parents. Nothing
  /// is mounted and nothing is inactive when it returns, even when a
  /// `deactivate` or a `dispose` throws: the first error is rethrown once the
  /// whole tree is down.
  ///
  /// Throws [StateError] when called while an element is building, while a
  /// flush runs, or from a disposal.
  void unmountRoot() {
    _checkNotRunning('unmountRoot');
    final root = _root;
    _root = null;
    Object? deactivateError;
    StackTrace? deactivateStackTrace;
    if (root != null && root.active) {
      _deactivatingRoot = true;
      try {
        deactivateRecursively(root);
      } catch (error, stackTrace) {
        deactivateError = error;
        deactivateStackTrace = stackTrace;
      } finally {
        _deactivatingRoot = false;
      }
      _inactiveElements.add(root);
    }
    try {
      _finalize();
    } catch (_) {
      if (deactivateError == null) rethrow;
    }
    if (deactivateError != null) {
      Error.throwWithStackTrace(deactivateError, deactivateStackTrace!);
    }
  }

  /// Unmounts the root and clears the dirty set.
  void dispose() {
    unmountRoot();
    _dirtyElements.clear();
    _flushAnnounced = false;
  }
}

/// Legacy name for [BuildOwner].
@Deprecated('Use BuildOwner instead.')
typedef TreeOwner = BuildOwner;
