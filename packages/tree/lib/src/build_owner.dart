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

  // Since the last finalize: the parent under which each GlobalKey was last
  // reconciled. A second, different, active parent is a duplicate key.
  final Map<GlobalKey, Element> _globalKeyPlacements = {};

  // Since the last finalize: parents a child was taken from before they
  // rebuilt, with the key that was taken. One that is still active and has
  // not rebuilt by the finalize still declares the key.
  final Map<Element, GlobalKey> _awaitingRebuild = {};

  // Since the last finalize: elements whose key went to a new element of
  // another type. One that is still active at the finalize is a duplicate.
  final Map<Element, GlobalKey> _awaitingDrop = {};

  /// Called when a [flush] first becomes owed: on the empty→non-empty edge
  /// of the dirty set, and when a reconcile made outside a flush drops an
  /// element, which only a flush unmounts. Fires once when work first becomes
  /// available, and again only after a [flush] has done it.
  VoidCallback? onNeedsFlush;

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
  /// [Element.unmount].
  @internal
  void unregisterGlobalKey(GlobalKey key, Element element) {
    if (identical(_globalKeyElements[key], element)) {
      _globalKeyElements.remove(key);
    }
  }

  /// Package-internal: records that [parent] reconciled a child keyed [key].
  ///
  /// Throws [StateError], in release too, when another active element placed
  /// the same key since the last [finalizeTree] and has not dropped it: one
  /// key names one place in the tree.
  @internal
  void placeGlobalKey(GlobalKey key, Element parent) {
    final prior = _globalKeyPlacements[key];
    if (prior != null && !identical(prior, parent) && prior.active) {
      throw _duplicateGlobalKey(key, prior, parent);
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
  }

  StateError _duplicateGlobalKey(GlobalKey key, Element first, Element second) {
    return StateError(
      'Duplicate GlobalKey $key: it is used at two places in the tree at '
      'once, under element ${first.elementId} (${first.runtimeType}) and '
      'under element ${second.elementId} (${second.runtimeType}). A '
      'GlobalKey names one element; a component that moves keeps its key, '
      'and its old place stops using it in the same build.',
    );
  }

  // --- Inactive elements -----------------------------------------------------

  /// Package-internal: takes [element], which its parent dropped, with its
  /// subtree out of the tree and holds it until [finalizeTree] or until
  /// another parent takes it by its [GlobalKey].
  @internal
  void addInactive(Element element) {
    final flushOwed = _flushOwed;
    deactivateRecursively(element);
    _inactiveElements.add(element);
    if (!flushOwed && _flushOwed) onNeedsFlush?.call();
  }

  /// Package-internal: [element] was taken by its [GlobalKey].
  @internal
  void removeInactive(Element element) {
    _inactiveElements.remove(element);
  }

  /// Package-internal: [element] was deactivated while dirty. Called by
  /// [Element.deactivate].
  @internal
  void elementDeactivated(Element element) {
    _dirtyElements.remove(element);
  }

  /// Package-internal: [element] is active again, with its new depth set.
  /// Called by [Element.activate].
  ///
  /// An element that was built earlier in the running pass may build once
  /// more: it has a new position, and its key is taken at most once.
  @internal
  void elementActivated(Element element) {
    _builtThisPass?.remove(element);
    if (element.dirty) _enqueue(element);
  }

  // Whether work is waiting that only a flush does. Inside a flush, inactive
  // elements are that flush's own to finalize.
  bool get _flushOwed =>
      _dirtyElements.isNotEmpty ||
      (_builtThisPass == null && _inactiveElements.isNotEmpty);

  void _enqueue(Element element) {
    final flushOwed = _flushOwed;
    final wasEmpty = _dirtyElements.isEmpty;
    _dirtyElements.add(element);
    // Inside a flush the edge of the dirty set is announced as it always
    // was; outside one, only when no flush was owed already.
    if (_builtThisPass != null ? wasEmpty : !flushOwed) onNeedsFlush?.call();
  }

  /// Unmounts every element that is still inactive: each subtree a parent
  /// dropped that no other parent took by a [GlobalKey].
  ///
  /// Subtrees come down deepest first, and within one, children before
  /// parents, so a `State.dispose` runs after those of the states beneath it.
  /// Every unmount that is owed runs even when one throws; the first error is
  /// rethrown once all have run.
  ///
  /// [flush] calls this after its build pass, so a tree driven by flushes
  /// never needs to. Call it after a reconcile made outside a flush (a direct
  /// [Element.update]), when the disposals that reconcile caused must have
  /// run before the next flush.
  ///
  /// Throws [StateError], in release too, when a [GlobalKey] is left at two
  /// places in the tree: a parent lost its keyed child to another parent and
  /// did not rebuild, so it still declares the key.
  void finalizeTree() {
    Object? firstError;
    StackTrace? firstStackTrace;
    void keepFirst(Object error, StackTrace stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }

    // A dispose may drop further elements (it cannot today, but an unmount is
    // user code); drain until none are left.
    while (_inactiveElements.isNotEmpty) {
      final batch = _inactiveElements.toList()
        ..sort((a, b) => b.depth.compareTo(a.depth));
      _inactiveElements.clear();
      for (final element in batch) {
        unmountRecursively(element, keepFirst);
      }
    }

    final duplicate = _takeDuplicateGlobalKey();
    _globalKeyPlacements.clear();
    _awaitingRebuild.clear();
    _awaitingDrop.clear();

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
    if (duplicate != null) throw duplicate;
  }

  StateError? _takeDuplicateGlobalKey() {
    for (final MapEntry(key: parent, value: key) in _awaitingRebuild.entries) {
      if (!parent.active) continue;
      final holder = _globalKeyElements[key];
      final holderParent = holder == null ? null : debugParentOf(holder);
      return _duplicateGlobalKey(key, parent, holderParent ?? parent);
    }
    for (final MapEntry(key: element, value: key) in _awaitingDrop.entries) {
      if (!element.active) continue;
      final holder = _globalKeyElements[key];
      return _duplicateGlobalKey(
        key,
        debugParentOf(element) ?? element,
        (holder == null ? null : debugParentOf(holder)) ?? element,
      );
    }
    return null;
  }

  /// Package-internal: runs [build] with [element] installed as the current
  /// debug build target, restoring the enclosing target even when it throws.
  ///
  /// [build] executes exactly once in every build mode. Target bookkeeping is
  /// assertion-only, so release builds pay no scope-management cost.
  @internal
  void runElementBuild(Element element, VoidCallback build) {
    Element? previousTarget;
    assert(() {
      previousTarget = _debugCurrentBuildTarget;
      _debugCurrentBuildTarget = element;
      return true;
    }());
    try {
      build();
    } finally {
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
  Element mountRoot(Component component) {
    assert(
      _root == null,
      'mountRoot called with an existing root; call unmountRoot() first',
    );
    final element = component.createElement();
    element.owner = this;
    final enclosing = _mountRecord;
    final record = _mountRecord = <Element>[];
    try {
      element.mount(null, null);
    } catch (error, stackTrace) {
      _mountRecord = enclosing;
      _unwindFailedMount(record);
      Error.throwWithStackTrace(error, stackTrace);
    }
    _mountRecord = enclosing;
    _root = element;
    // A root mount is not a flush: what it placed is settled now.
    if (_builtThisPass == null) _globalKeyPlacements.clear();
    return element;
  }

  // Unmounts what a failed [mountRoot] left mounted. Only the unreachable
  // tops are taken down directly: an element some recorded element reports
  // as a child comes down with that parent's subtree. Walking the record
  // backwards takes every unreachable descendant before its unreachable
  // ancestor, because a descendant always mounts after its ancestor.
  void _unwindFailedMount(List<Element> record) {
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
  /// dropped stay inactive until the next [flush] or [finalizeTree].
  List<Element> flush() {
    final rebuilt = <Element>[];
    final builtThisPass = _builtThisPass = <Element>{};
    try {
      while (_dirtyElements.isNotEmpty) {
        final element = _dirtyElements.first;
        _dirtyElements.remove(element);
        // Recorded BEFORE the rebuild: a element that re-dirties itself during
        // its own build must trip the guard at the call site, not queue a
        // second build of the same element.
        builtThisPass.add(element);
        final willRebuild = element.active && element.dirty;
        element.rebuild();
        if (willRebuild) rebuilt.add(element);
      }
    } catch (_) {
      // The pass did not finish, so nothing can be concluded about a key
      // that is half moved.
      _globalKeyPlacements.clear();
      _awaitingRebuild.clear();
      _awaitingDrop.clear();
      rethrow;
    } finally {
      _builtThisPass = null;
    }
    finalizeTree();
    return rebuilt;
  }

  /// Takes the current root and its whole tree down, if there is one: every
  /// element is deactivated, then unmounted, children before parents. Nothing
  /// is mounted and nothing is inactive when it returns.
  void unmountRoot() {
    final root = _root;
    _root = null;
    if (root != null && root.active) {
      deactivateRecursively(root);
      _inactiveElements.add(root);
    }
    finalizeTree();
  }

  /// Unmounts the root and clears the dirty set.
  void dispose() {
    unmountRoot();
    _dirtyElements.clear();
  }
}

/// Legacy name for [BuildOwner].
@Deprecated('Use BuildOwner instead.')
typedef TreeOwner = BuildOwner;
