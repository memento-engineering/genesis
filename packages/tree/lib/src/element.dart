import 'package:genesis_foundation/genesis_foundation.dart';
import 'package:meta/meta.dart';

import 'key.dart';
import 'build_context.dart';
import 'build_owner.dart';
import 'component.dart';
import 'tree_lifecycle_phase.dart';

/// Where an [Element] is in its life.
///
/// An element is created `initial`, becomes `active` when it mounts, and is
/// made `inactive` when its parent drops it. An inactive element either
/// becomes `active` again, when another parent takes it by its [GlobalKey]
/// before the flush ends, or `defunct`, when the owner unmounts it at the end
/// of the flush. A defunct element is never used again.
enum _ElementLifecycle { initial, active, inactive, defunct }

/// Mounted, persistent node in the component tree.
///
/// `Element` core is artifact-agnostic: it owns identity, lifecycle
/// (mount, update, deactivate, activate, unmount), keyed reconciliation,
/// dirtiness, and the single [performRebuild] hook. It carries no build contract — the composition layer
/// (`BuildableElement` and friends) defines the hook as re-running `build()`;
/// other elements define their own rebuild behavior.
///
/// `Element` deliberately does NOT implement [BuildContext]. The build-time
/// capability handle is a separate object
/// obtained via [context]; it throws [StateError] on use after this element
/// unmounts, so a handle held across an async gap fails loudly instead of
/// silently acting on a stale node.
abstract class Element with Diagnosticable, DiagnosticableTree {
  /// Creates an element configured by [component].
  Element(Component component) : _component = component;

  Component _component;

  /// The current [Component] configuration for this element.
  Component get component => _component;

  /// Legacy spelling for [component].
  @Deprecated('Use component instead.')
  Component get seed => component;

  /// Stable id for this mounted element; assigned at mount time via
  /// [BuildOwner.issueId] and never changes during the element's lifetime,
  /// a move to another parent by a [GlobalKey] included.
  late final String elementId;

  // The owner's mount counter at this element's mount. Orders elements of
  // equal depth in the owner's dirty set.
  late final int _mountOrder;

  /// Legacy spelling for [elementId].
  @Deprecated('Use elementId instead.')
  String get branchId => elementId;

  /// The [Key] of the underlying [Component] config, or null if unkeyed.
  Key? get key => _component.key;

  BuildContext? _context;

  /// The capability handle for this element.
  ///
  /// This is the object the composition layer passes to `build()` and
  /// surfaces as `State.context`. It is never the element itself; while this
  /// element is inactive and after it unmounts the handle throws [StateError]
  /// on use — except [BuildContext.mounted], which stays queryable as the
  /// staleness probe.
  BuildContext get context => _context ??= createBuildContext(this);

  // Providers (InheritedElementBase ancestors) this element currently depends
  // on. Lazily allocated — the common element depends on nothing, so it never
  // pays for the set (a Element-purity footprint tightening; the inherited-
  // propagation machinery is the one Element-bloat category the base carries,
  // so keep its cost off elements that don't use it).
  Set<InheritedElementBase>? _dependencies;

  // Providers this element depended on when it was deactivated, whose values
  // it may still call. Lazily allocated, as [_dependencies] is.
  Set<InheritedElementBase>? _displacedDependencies;

  /// Returns the nearest ancestor value provided via `InheritedComponent<T>` of
  /// exact type [T], registering this element as a dependent; null when no
  /// such ancestor exists.
  ///
  /// Pass [aspect] to scope the dependency. When the resolved provider is an
  /// `InheritedModel<T, A>`, this element is invalidated only for changes
  /// its `updateShouldNotifyDependent` reports as affecting the aspects this
  /// element asked for. Omitting [aspect] depends on the WHOLE value — the
  /// behaviour of every plain `InheritedComponent<T>` provider, and of this method
  /// before aspects existed. Passing an [aspect] to a plain provider throws
  /// [ArgumentError].
  ///
  /// [T] may be a nullable type. The match stays exact, so `X?` resolves an
  /// `InheritedComponent<X?>` (the spelling the provider layer registers
  /// under) and `X` an `InheritedComponent<X>`. A null result means that no
  /// such ancestor exists, or that the nearest one holds no value.
  T? dependOnInheritedValueOfExactType<T>({Object? aspect}) {
    _checkLookupAllowed('dependOnInheritedValueOfExactType<$T>()');
    final provider = _findInheritedProviderOfExactType<T>();
    if (provider == null) {
      // Remembered, so that a move under a provider of T rebuilds this
      // element (see [activate]).
      _hadUnsatisfiedDependencies = true;
      return null;
    }
    provider.addDependent(this, aspect: aspect);
    (_dependencies ??= {}).add(provider);
    return provider.getValueAs<T>();
  }

  /// Legacy spelling for [dependOnInheritedValueOfExactType].
  @Deprecated('Use dependOnInheritedValueOfExactType instead.')
  T? dependOnInheritedSeedOfExactType<T>({Object? aspect}) =>
      dependOnInheritedValueOfExactType<T>(aspect: aspect);

  /// Returns the nearest ancestor value provided via `InheritedComponent<T>` of
  /// exact type [T] **without registering a dependency**; null when no such
  /// ancestor exists.
  ///
  /// The non-subscribing counterpart of [dependOnInheritedValueOfExactType]:
  /// the returned value is a snapshot — a later change to the provided value
  /// does not rebuild this element. Use it for a call made now (reading an
  /// ambient service in `State.initState` or inside an effect); use the
  /// depend variant wherever this element must rebuild when the value
  /// changes, and for any value that is kept.
  ///
  /// Both lookups throw [StateError] on an element that is inactive: its
  /// parent dropped it, so it has no place in the tree to read from. That
  /// includes the element whose `State.dispose` is running. A `State` that
  /// must call something at disposal keeps the handle it took earlier and
  /// calls that. An element that is still in the tree can read while another
  /// element's state is disposed.
  ///
  /// [T] may be a nullable type. The match stays exact, so `X?` resolves an
  /// `InheritedComponent<X?>` (the spelling the provider layer registers
  /// under) and `X` an `InheritedComponent<X>`. A null result means that no
  /// such ancestor exists, or that the nearest one holds no value.
  T? getInheritedValueOfExactType<T>() {
    _checkLookupAllowed('getInheritedValueOfExactType<$T>()');
    return _findInheritedProviderOfExactType<T>()?.getValueAs<T>();
  }

  void _checkLookupAllowed(String member) {
    if (_lifecycle == _ElementLifecycle.inactive) {
      throw inactiveElementError(this, member);
    }
  }

  /// Legacy spelling for [getInheritedValueOfExactType].
  @Deprecated('Use getInheritedValueOfExactType instead.')
  T? getInheritedSeedOfExactType<T>() => getInheritedValueOfExactType<T>();

  // The single provider-lookup site shared by the depend/get pair: walks the
  // parent chain for the nearest provider whose exact value-type is T.
  InheritedElementBase? _findInheritedProviderOfExactType<T>() {
    Element? ancestor = _parent;
    while (ancestor != null) {
      if (ancestor is InheritedElementBase && ancestor.providesExactType<T>()) {
        return ancestor;
      }
      ancestor = ancestor._parent;
    }
    return null;
  }

  /// Marks this element dirty so the next [BuildOwner.flush] rebuilds it.
  ///
  /// An inactive element is not built, so a mark made on one schedules
  /// nothing. The mark is kept: when another parent takes the element by its
  /// [GlobalKey], it is filed for rebuild at its new place. A mark on an
  /// element that has unmounted does nothing.
  void markNeedsRebuild() {
    if (_dirty) {
      // Filed already. The flush it waits for may be one that nobody was
      // told about, or that a driver gave up.
      if (_lifecycle == _ElementLifecycle.active) owner?.markRepeated();
      return;
    }
    switch (_lifecycle) {
      case _ElementLifecycle.active:
        _dirty = true;
        try {
          owner?.scheduleRebuildFor(this);
        } catch (_) {
          // When the mark was refused it is not filed, and a later mark must
          // be able to file it. When only the announcement threw, it is.
          if (!owner!.isFiledForRebuild(this)) _dirty = false;
          rethrow;
        }
      case _ElementLifecycle.inactive:
        _dirty = true;
      case _ElementLifecycle.initial:
      case _ElementLifecycle.defunct:
        break;
    }
  }

  /// Called by `InheritedElement` when a depended-on value changes.
  /// Default: delegates to [markNeedsRebuild].
  /// `StatefulElement` overrides this to also flag didChangeDependencies.
  void dependencyChanged() => markNeedsRebuild();

  /// Runs [performRebuild] when this element is active and dirty (or when
  /// [force] is true — the update path). Clears the dirty
  /// flag first, so a element force-rebuilt during reconciliation is skipped
  /// when the owner later drains it in the same flush.
  void rebuild({bool force = false}) {
    if (active && (_dirty || force)) {
      _dirty = false;
      final owner = this.owner!;
      owner.elementRebuilding(this);
      final dependencies = _dependencies;
      if (dependencies != null) {
        for (final provider in dependencies) {
          provider.dependentRebuilding(this);
        }
      }
      final enclosing = _rebuilding;
      _rebuilding = true;
      try {
        owner.runElementBuild(this, performRebuild);
        _buildFailed = false;
      } catch (_) {
        _buildFailed = true;
        rethrow;
      } finally {
        _rebuilding = enclosing;
      }
      if (active && !holdsOwnError) _releaseDisplaced();
    }
  }

  /// Package-internal: whether the last rebuild returned only because this
  /// element holds an error that its own build threw.
  @internal
  bool get holdsOwnError => false;

  // Gives up the providers this element was moved away from: it has built at
  // its new place, or it has unmounted.
  void _releaseDisplaced() {
    final displaced = _displacedDependencies;
    if (displaced == null) return;
    _displacedDependencies = null;
    for (final provider in displaced) {
      provider.displacedDependentReleased(this);
    }
    owner!.displacedReleased();
  }

  // True while [rebuild] runs [performRebuild] for this element.
  bool _rebuilding = false;

  // True from a rebuild that threw until one that returns, and for a parent
  // that a finalize left without a child it declares. The children of such an
  // element are not all reconciled with its component, so a reconcile never
  // skips it for carrying an identical one. Nothing builds it again before
  // its next ordinary rebuild. A rebuild that held its error has returned.
  bool _buildFailed = false;

  /// The single rebuild hook. `Element` core attaches no meaning to it; the
  /// composition layer defines it as re-running `build()`, and non-component
  /// elements define their own rebuild behavior.
  @protected
  void performRebuild() {}

  // --- Internal state ---

  Element? _parent;
  _ElementLifecycle _lifecycle = _ElementLifecycle.initial;
  bool _dirty = false;

  // Set by [deactivate] when it released at least one dependency, so that
  // [activate] knows to run the dependency-changed path at the new position.
  bool _hadDependencies = false;

  // Set when a depending lookup found no provider. A move may put one above
  // this element, so [activate] runs the dependency-changed path for it too.
  bool _hadUnsatisfiedDependencies = false;

  /// The [BuildOwner] this element is mounted under. Set by
  /// [BuildOwner.mountRoot] for roots and inherited from the parent in
  /// [mount].
  BuildOwner? owner;

  /// Depth from the root (root = 0). Drives the owner's depth-ordered flush.
  int depth = 0;

  /// Whether this element has been mounted and not yet unmounted.
  ///
  /// True from [mount] until [unmount], the inactive interval included: an
  /// element that its parent dropped stays mounted until the owner unmounts
  /// it at the end of the flush. Use [active] to ask whether it is in the
  /// tree.
  bool get mounted =>
      _lifecycle == _ElementLifecycle.active ||
      _lifecycle == _ElementLifecycle.inactive;

  /// Whether this element is in the tree: mounted, and not dropped by its
  /// parent.
  bool get active => _lifecycle == _ElementLifecycle.active;

  /// Whether this element is currently marked as needing rebuild.
  bool get dirty => _dirty;

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    component.debugFillProperties(properties);
    properties
      ..add(
        DiagnosticsProperty.flag(
          name: 'mounted',
          level: DiagnosticsLevel.info,
          value: mounted,
        ),
      )
      ..add(
        DiagnosticsProperty.flag(
          name: 'dirty',
          level: DiagnosticsLevel.info,
          value: dirty,
        ),
      );
    if (mounted) {
      properties.add(
        DiagnosticsProperty.string(
          name: 'elementId',
          level: DiagnosticsLevel.info,
          value: elementId,
        ),
      );
    }
  }

  @override
  List<Diagnosticable> debugDescribeChildren() {
    final children = <Diagnosticable>[];
    visitChildren(children.add);
    return children;
  }

  /// Providers this element depends on. Exposed for testing.
  /// Do not use in production code.
  Set<Element> get dependencies => _dependencies ?? const <Element>{};

  // --- Traversal ---

  /// Calls [visitor] once for each direct child of this element, in tree
  /// order.
  ///
  /// `Element` core holds no children, so the base implementation visits
  /// nothing; subclasses that own children override this. The walk is
  /// shallow — callers recurse to traverse a subtree. The tree must not be
  /// mutated during a visit.
  void visitChildren(void Function(Element child) visitor) {}

  // --- Lifecycle ---

  /// Attaches this element into the tree under [parent] at [slot].
  @mustCallSuper
  void mount(Element? parent, Object? slot) {
    assert(
      _lifecycle == _ElementLifecycle.initial,
      'mount() called on an element that was already mounted '
      '(id=$elementId). An element mounts once.',
    );
    _parent = parent;
    owner ??= parent?.owner;
    assert(
      owner != null,
      'mount() requires a non-null owner; call BuildOwner.mountRoot() '
      'for root elements, or mount under a parent that has an owner.',
    );
    elementId = owner!.issueId();
    _mountOrder = owner!.issueMountOrder();
    _lifecycle = _ElementLifecycle.active;
    depth = (parent?.depth ?? -1) + 1;
    final key = _component.key;
    if (key is GlobalKey) owner!.registerGlobalKey(key, this);
    // The owner records mounts only while a root mount runs.
    owner!.recordMount(this);
  }

  /// Updates the config node when [Component.canUpdate] is true, then invokes the
  /// rebuild path: a config update reaches [performRebuild] with the new
  /// [component] already in place. What the hook does is layered — components
  /// re-run `build()`; non-component elements respond with their own
  /// rebuild semantics.
  ///
  /// An error of the rebuild is held by this element or by one beneath it when
  /// that one has one child and shows nothing itself, and is reported. Any
  /// other error leaves this call.
  ///
  /// Throws [StateError] when [Component.canUpdate] is false — in release builds
  /// too, because swapping in an incompatible config silently corrupts the
  /// element's identity.
  @mustCallSuper
  void update(Component newComponent) {
    assert(active, 'update() called on an element that is not active.');
    if (!Component.canUpdate(_component, newComponent)) {
      throw StateError(
        'update() called with a Component that fails canUpdate: mounted '
        '${_component.runtimeType} (key ${_component.key}) cannot be updated '
        'with ${newComponent.runtimeType} (key ${newComponent.key}); a '
        'change of type or key takes a new element.',
      );
    }
    _component = newComponent;
    rebuild(force: true);
  }

  /// Takes this element out of the tree. It stays mounted.
  ///
  /// Called for every element of a subtree that a parent dropped, parent
  /// before child. Releases the inherited dependencies this element holds, so
  /// that no provider keeps notifying an element that is out of the tree.
  /// Before the flush ends the element is either made [active] again by
  /// [activate], under a parent that took it by its [GlobalKey], or
  /// unmounted.
  ///
  /// Called by the tree; never call it directly. An override calls `super`.
  @protected
  @mustCallSuper
  void deactivate() {
    assert(active, 'deactivate() called on an element that is not active.');
    _leaveTree();
  }

  // What [deactivate] does for every element. Separate so that the walk can
  // still take out of the tree an element whose override threw before it
  // called `super`.
  void _leaveTree() {
    final deps = _dependencies;
    if (deps != null && deps.isNotEmpty) {
      _hadDependencies = true;
      for (final dep in List.of(deps)) {
        dep.removeDependent(this);
        (_displacedDependencies ??= {}).add(dep);
        dep.dependentDisplaced(this);
      }
    }
    _lifecycle = _ElementLifecycle.inactive;
    // An inactive element is not built. It leaves the dirty set whether it is
    // dirty or only still filed there, because a move changes its depth, which
    // orders that set. A dirty one stays dirty, and [activate] files it again.
    owner!.elementDeactivated(this);
  }

  /// Puts this element back into the tree under the parent that took it by
  /// its [GlobalKey].
  ///
  /// Called for every element of the taken subtree, parent before child,
  /// after the parent and the depth of each have been set. An element that
  /// was dirty is filed for rebuild again; one that held inherited
  /// dependencies, or looked for a provider and found none, gets
  /// [dependencyChanged], because the providers above its new position may
  /// differ from those above its old one.
  ///
  /// Called by the tree; never call it directly. An override calls `super`.
  @protected
  @mustCallSuper
  void activate() {
    assert(
      _lifecycle == _ElementLifecycle.inactive,
      'activate() called on an element that is not inactive.',
    );
    final hadDependencies = _hadDependencies || _hadUnsatisfiedDependencies;
    _hadDependencies = false;
    _hadUnsatisfiedDependencies = false;
    _lifecycle = _ElementLifecycle.active;
    owner!.elementActivated(this);
    if (hadDependencies) dependencyChanged();
  }

  /// Ends this element's life.
  ///
  /// Called by the owner at the end of a flush for every element that is
  /// still inactive, children before parents. An override releases what the
  /// element itself holds; it does not unmount its children, which the owner
  /// has already unmounted.
  ///
  /// Called by the tree; never call it directly. An override calls `super`.
  @mustCallSuper
  void unmount() {
    assert(
      _lifecycle == _ElementLifecycle.inactive,
      'unmount() called on an element that is not inactive. A parent drops '
      'a child with deactivateChild(), and the owner unmounts it at the end '
      'of the flush; BuildOwner.unmountRoot() takes a whole tree down.',
    );
    // Normally empty: deactivate released them.
    final deps = _dependencies;
    if (deps != null) {
      for (final dep in List.of(deps)) {
        dep.removeDependent(this);
      }
    }
    final key = _component.key;
    if (key is GlobalKey) owner!.unregisterGlobalKey(key, this);
    _lifecycle = _ElementLifecycle.defunct;
    _parent = null;
  }

  /// Drops [child] from this element: takes its subtree out of the tree and
  /// hands it to the owner, which unmounts it at the end of the flush unless
  /// another parent takes it first by its [GlobalKey].
  ///
  /// An element that owns children calls this where it would once have
  /// called `child.unmount()`. [updateChild] and [updateChildren] already do.
  ///
  /// The child keeps its place until every `State.deactivate` in its subtree
  /// has run, so those can still read what is above them. When one of them
  /// throws, the whole subtree is still taken out and handed to the owner,
  /// [forgetChild] is called for [child], and the first error is rethrown.
  @protected
  void deactivateChild(Element child) {
    assert(
      identical(child._parent, this),
      'deactivateChild() called with an element that is not a child of this '
      'element.',
    );
    final owner = this.owner!;
    try {
      deactivateRecursively(child);
    } catch (_) {
      // The caller will not get to clear the reference it holds.
      forgetChild(child);
      rethrow;
    } finally {
      child._parent = null;
      final key = child._component.key;
      if (key is GlobalKey) owner.unplaceGlobalKey(key, this);
      owner.addInactive(child);
    }
  }

  /// Removes [child] from the children this element holds, without touching
  /// the child.
  ///
  /// Called when another parent takes [child] by its [GlobalKey] while this
  /// element still holds it, and when a reconcile that dropped [child] throws
  /// before this element could replace it. Every element that owns children
  /// overrides this to drop its reference, so that [visitChildren] no longer
  /// visits [child] and the next reconcile does not match it. An override
  /// replaces a child list it holds; it does not change the list in place,
  /// which a running reconcile may be reading.
  @protected
  @mustCallSuper
  void forgetChild(Element child) {}

  /// Package-internal: called only by `InheritedElement.removeDependent`.
  void removeDependency(Element dep) {
    _dependencies?.remove(dep);
  }

  // --- Single-child reconciliation ---

  /// Reconciles [child] against [newComponent] at [slot].
  ///
  /// When an existing [child] is reconciled against an identical
  /// [newComponent] (`identical(child.component, newComponent)`), the
  /// identical-skip fast path returns it untouched. Ported
  /// from Flutter's `Element.updateChild`), the child is returned untouched: no
  /// [update], no [rebuild], no subtree cascade. A `const`-canonicalized component
  /// or a deliberately reused instance therefore prunes its whole subtree at
  /// reconcile time. The skip is identity-only by construction — it never
  /// consults [Component.operator==], so components remain free to define value
  /// equality (e.g. for wire diffing) without changing reconcile semantics.
  ///
  /// A child is never skipped while its children are not all reconciled: when
  /// an error left its last rebuild, or a move that failed took a child it
  /// declares. The same instance builds it again. A child that holds an error,
  /// with a stand-in in place of its own child, has finished its
  /// build and is skipped like any other.
  ///
  /// An error that the reconcile throws rises to the nearest element above
  /// that has one child and shows nothing itself. That element holds it.
  ///
  /// The skip is reconciliation's concern only: [update] keeps its
  /// force-rebuild semantics, so a direct `element.update(sameInstance)` still
  /// rebuilds. A provider whose value changed but whose child instance is
  /// reused invalidates its dependents through [dependencyChanged]
  /// independently of this skip; they land in the owner dirty set and rebuild
  /// when [BuildOwner.flush] drains them.
  ///
  /// Deferred obligation: Flutter still updates a skipped child's *slot* on
  /// the fast path (`updateSlotForChild`). [Element] stores no slot — position
  /// lives only in the parent's child list — so there is no slot-update element
  /// here yet. The day render elements grow slots, the skip must update the
  /// slot before returning.
  Element? updateChild(Element? child, Component? newComponent, Object? slot) {
    if (newComponent == null) {
      if (child != null) deactivateChild(child);
      return null;
    }
    if (child != null) {
      // Identical-skip fast path: an identical config skips the rebuild
      // entirely.
      if (identical(child._component, newComponent) && !child._buildFailed) {
        _placeIfGlobal(newComponent);
        return child;
      }
      if (Component.canUpdate(child._component, newComponent)) {
        _placeIfGlobal(newComponent);
        child.update(newComponent);
        return child;
      }
      deactivateChild(child);
      try {
        return _inflate(newComponent, slot);
      } catch (_) {
        // The caller will not get to replace the reference it holds to the
        // child this reconcile dropped.
        forgetChild(child);
        rethrow;
      }
    }
    return _inflate(newComponent, slot);
  }

  // Records that this element holds the GlobalKey of [component], if it has
  // one. Throws when another active element holds the same key, or when this
  // element placed it already in the rebuild it is running: one key names one
  // place in the tree.
  void _placeIfGlobal(Component component) {
    final key = component.key;
    if (key is GlobalKey) {
      owner!.placeGlobalKey(key, this, reconciling: _rebuilding);
    }
  }

  // Makes the element for [newComponent] under this element: a new one, or,
  // when the component carries a [GlobalKey] that an element already holds,
  // that element with its state and its subtree.
  //
  // When the mount or the update throws, this element will never record the
  // child, so the child is let go again: nothing stays in the tree that no
  // parent holds.
  Element _inflate(Component newComponent, Object? slot) {
    final key = newComponent.key;
    if (key is GlobalKey) {
      final taken = _takeByGlobalKey(key, newComponent);
      if (taken != null) {
        try {
          final owed = _activateWithParent(taken, this);
          if (!identical(taken._component, newComponent) ||
              taken._buildFailed) {
            taken.update(newComponent);
          }
          for (final settle in owed) {
            settle();
          }
        } catch (_) {
          // It keeps its state and its key until the finalize, so that the
          // parent it was taken from can have it back when moved keys are
          // settled. A finalize that finds it inactive unmounts it.
          _letGo(taken);
          rethrow;
        }
        return taken;
      }
    }
    final element = newComponent.createElement();
    try {
      element.mount(this, slot);
    } catch (_) {
      // A mount that threw is not finished, so the element must not be found
      // by its key again: the next build makes a new one.
      if (key is GlobalKey) owner!.unregisterGlobalKey(key, element);
      _letGo(element);
      rethrow;
    }
    return element;
  }

  // Hands to the owner an element that this element made or took and will not
  // record as a child. An error from a `State.deactivate` on the way is
  // dropped: the caller is already reporting the error that led here.
  void _letGo(Element element) {
    if (!element.mounted) return;
    try {
      deactivateRecursively(element);
    } catch (_) {}
    element._parent = null;
    final key = element._component.key;
    if (key is GlobalKey) owner!.unplaceGlobalKey(key, this);
    owner!.addInactive(element);
  }

  // Throws when this element is [holder] or sits beneath it.
  void _checkNotBeneath(Element holder, GlobalKey key) {
    for (Element? e = this; e != null; e = e._parent) {
      if (identical(e, holder)) {
        throw StateError(
          'Duplicate GlobalKey $key: a component that carries it was placed '
          'inside the subtree of the element that already holds it (element '
          '${holder.elementId}, ${holder._component.runtimeType}). A '
          'GlobalKey names one element, and an element cannot be moved under '
          'itself.',
        );
      }
    }
  }

  // The element registered under [key], released from wherever it is, or null
  // when a new element must be created.
  Element? _takeByGlobalKey(GlobalKey key, Component newComponent) {
    final owner = this.owner!;
    // Throws when another active element placed this key in the reconcile
    // now running and has not dropped it.
    owner.placeGlobalKey(key, this, reconciling: _rebuilding);
    var element = owner.elementForGlobalKey(key);
    if (element == null) return null;
    // Checked before the type: the holder cannot leave the tree without what
    // is being placed beneath it, whatever either of them is.
    _checkNotBeneath(element, key);
    if (!Component.canUpdate(element._component, newComponent)) {
      // The holder is of another type. The element that held the key before
      // it may still be mounted, and then this is that element's move.
      final earlier = owner.reinstateDisplaced(key, newComponent);
      if (earlier == null) {
        // Another type under the same key takes a new element. The old one
        // must have left the tree by the end of the flush.
        owner.expectDropped(key, element);
        return null;
      }
      _checkNotBeneath(earlier, key);
      element = earlier;
    }
    final parent = element._parent;
    if (parent != null) {
      // Still held: by an active parent that has not rebuilt yet, or by an
      // inactive one that was dropped with it.
      parent.forgetChild(element);
      var stillVisited = false;
      parent.visitChildren((child) {
        if (identical(child, element)) stillVisited = true;
      });
      if (stillVisited) {
        throw StateError(
          '${parent.runtimeType} still visits a child after forgetChild(). '
          'An element that owns children must override forgetChild() and drop '
          'its reference to the child it is given.',
        );
      }
      // A parent that is building now, or builds later in this flush,
      // reconciles its children without the key or throws on it. One that
      // never builds still declares the key: that is found at finalize, if
      // the parent is in the tree then. That holds for a parent that is
      // inactive now too, since its subtree may be taken back unchanged.
      if (!parent._rebuilding) owner.expectRebuild(key, parent);
      try {
        // Its place stays until every State.deactivate in it has run.
        deactivateRecursively(element);
      } catch (_) {
        element._parent = null;
        owner.addInactive(element);
        rethrow;
      }
      element._parent = null;
    }
    owner.removeInactive(element);
    return element;
  }

  // --- Multi-child keyed reconciliation ---

  /// Reconciles [oldChildren] against [newComponents] by key identity.
  ///
  /// Each new component is matched to an old element — keyed components by
  /// key, unkeyed components positionally by cursor — and the matched pair is
  /// reconciled through
  /// [updateChild] (Flutter's shape: `updateChildren` delegates per position),
  /// so the identical-config fast path applies uniformly to the multichild
  /// path from a single skip site. A matched-but-incompatible element
  /// (`canUpdate` false) is dropped and replaced by [updateChild]; old
  /// elements left unconsumed (a keyed element whose key vanished, or unkeyed
  /// elements past the new length) are dropped after the pass. A dropped
  /// element is deactivated, and unmounted when the flush ends.
  ///
  /// When the reconcile throws, the caller keeps the list it passed in. Every
  /// child that left it is removed from it through [forgetChild], and every
  /// element made for the new list is dropped, so the next reconcile starts
  /// from children this element really holds. The error rises to the nearest
  /// element above that has one child and shows nothing itself, which holds it
  /// and loses that whole child, the siblings of the one that failed included.
  /// When this element was built from the dirty queue, the error is reported by
  /// `BuildOwner.flush` and the children it reached stay.
  List<Element> updateChildren(
    List<Element> oldChildren,
    List<Component> newComponents,
  ) {
    _childKeysUnique(newComponents);
    final Map<Key, Element> keyedOld = {};
    final List<Element> unkeyedOld = [];
    for (final element in oldChildren) {
      if (element._component.key != null) {
        keyedOld[element._component.key!] = element;
      } else {
        unkeyedOld.add(element);
      }
    }

    int unkeyedCursor = 0;
    final result = <Element>[];

    try {
      for (int i = 0; i < newComponents.length; i++) {
        final newComponent = newComponents[i];
        Element? match;
        if (newComponent.key != null) {
          match = keyedOld.remove(newComponent.key);
          // A child that another parent took by its GlobalKey earlier in this
          // reconcile is no longer here to match.
          if (match != null && !identical(match._parent, this)) match = null;
        } else if (unkeyedCursor < unkeyedOld.length) {
          match = unkeyedOld[unkeyedCursor++];
          // The same, for an unkeyed child that an earlier failure let go.
          if (!identical(match._parent, this)) match = null;
        }

        // Route through updateChild so the identical-skip and the
        // canUpdate-or-replace decision live in exactly one place; updateChild
        // never returns null for a non-null component, so the result is
        // non-null.
        result.add(updateChild(match, newComponent, i)!);
      }

      for (final element in keyedOld.values) {
        // A keyed child that another parent took by its GlobalKey while this
        // reconcile ran is no longer this element's to drop.
        if (identical(element._parent, this)) deactivateChild(element);
      }
      for (int i = unkeyedCursor; i < unkeyedOld.length; i++) {
        final element = unkeyedOld[i];
        if (identical(element._parent, this)) deactivateChild(element);
      }
    } catch (_) {
      _settleFailedReconcile(oldChildren, result);
      rethrow;
    }

    return result;
  }

  // After [updateChildren] threw part way: the caller keeps its old list, so
  // each child that was dropped or taken leaves it, and each element made for
  // the new list, which the caller will never hold, is let go.
  void _settleFailedReconcile(List<Element> oldChildren, List<Element> made) {
    for (final child in List.of(oldChildren)) {
      if (!identical(child._parent, this)) forgetChild(child);
    }
    final held = Set<Element>.identity();
    visitChildren(held.add);
    for (final child in made) {
      if (identical(child._parent, this) && !held.contains(child)) {
        _letGo(child);
      }
    }
  }

  /// Unconditional guard, release included (O(n) in the child count): a key
  /// must identify exactly ONE child of a parent. Two siblings sharing a key
  /// collapse silently in keyed reconcile — the map keeps only one, and a
  /// key-based tree lookup would find more than one. Throws [StateError]
  /// naming the offending key BEFORE any old element is touched, so a rejected
  /// list leaves the mounted tree exactly as it was. Unkeyed children are
  /// matched positionally and are exempt.
  void _childKeysUnique(List<Component> components) {
    final seen = <Key>{};
    for (final component in components) {
      final key = component.key;
      if (key != null && !seen.add(key)) {
        throw StateError(
          'Duplicate child key "$key" among the children of one parent. A key '
          'identifies exactly one child — it is the reconciliation identity, '
          'and a key-based lookup expects one element per key. Give each '
          'sibling a distinct key (or leave them unkeyed for positional '
          'matching).',
        );
      }
    }
  }
}

/// Package-internal: returns [element]'s parent, for ancestry checks and
/// for the walk up to a render parent, without exposing mutable parent state.
@internal
Element? parentOf(Element element) => element._parent;

/// Package-internal: whether the last build of [element], or of an element
/// above it, threw and has not been made good by a build that returned.
@internal
bool buildFailedAtOrAbove(Element element) {
  for (Element? e = element; e != null; e = e._parent) {
    if (e._buildFailed) return true;
  }
  return false;
}

/// Package-internal: whether a key that [first] placed may be placed at
/// [second] as well, until the next finalize decides between them.
///
/// That holds when either place is, or is beneath, an element whose last
/// build threw and that is not building now: what such an element holds may
/// be about to leave the tree, since it has not reconciled its children with
/// the component it was given. It never holds when [first] is above
/// [second]: [first] may be in the middle of the build that reached [second],
/// and a child cannot be taken from a parent that is reconciling it.
@internal
bool mayBeStalePlaces(Element first, Element second) {
  for (
    Element? e = second._parent;
    e != null && e.depth >= first.depth;
    e = e._parent
  ) {
    if (identical(e, first)) return false;
  }
  bool unfinished(Element element) {
    for (Element? e = element; e != null; e = e._parent) {
      if (e._buildFailed && !e._rebuilding) return true;
    }
    return false;
  }

  return unfinished(first) || unfinished(second);
}

/// Package-internal: marks [element] as one whose children are not all
/// reconciled, because it is left without a child it declares. The next
/// reconcile from above does not skip it.
@internal
void markBuildFailed(Element element) => element._buildFailed = true;

/// Package-internal: lets go of [child], which [parent] held when a build
/// failed, and hands it to the owner. Does nothing when [child] has left
/// [parent] already. An error from a `State.deactivate` on the way is dropped:
/// the error that led here is the one reported.
@internal
void dropFailedChild(Element parent, Element child) {
  if (identical(child._parent, parent)) parent._letGo(child);
}

/// Package-internal: the order in which [element] mounted under its owner.
@internal
int mountOrderOf(Element element) => element._mountOrder;

/// Package-internal: receives an error that [element] threw while a subtree
/// was taken down. [parent] is the parent it had then: an element that has
/// unmounted no longer knows it.
@internal
typedef TeardownErrorCallback =
    void Function(
      Object error,
      StackTrace stackTrace,
      Element element,
      Element? parent,
    );

/// Package-internal: takes [element] and its subtree out of the tree, parent
/// before child. Does nothing to an element that is not active.
///
/// The whole subtree leaves the tree even when a `deactivate` throws: the
/// walk goes on. With [onError], every error is handed to it, one call for
/// each, and none is thrown. Without it, the first error is rethrown once the
/// walk is over.
@internal
void deactivateRecursively(Element element, {TeardownErrorCallback? onError}) {
  Object? firstError;
  StackTrace? firstStackTrace;
  void walk(Element e) {
    if (!e.active) return;
    try {
      e.deactivate();
    } catch (error, stackTrace) {
      if (onError != null) {
        onError(error, stackTrace, e, e._parent);
      } else {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }
    // An override that threw before it called super.
    if (e.active) e._leaveTree();
    e.visitChildren(walk);
  }

  walk(element);
  if (firstError != null) {
    Error.throwWithStackTrace(firstError!, firstStackTrace!);
  }
}

/// Package-internal: unmounts [element] and its subtree, children before
/// parents. Every unmount that is owed runs even when one throws: every error
/// is handed to [onError], one call for each, with the element that threw and
/// the parent it had, and the walk goes on.
@internal
void unmountRecursively(Element element, TeardownErrorCallback onError) {
  if (!element.mounted) return;
  element.visitChildren((child) => unmountRecursively(child, onError));
  // Unmounting clears it.
  final parent = element._parent;
  try {
    element.unmount();
  } catch (error, stackTrace) {
    onError(error, stackTrace, element, parent);
  }
  // Here and not in Element.unmount: an override may do more after it calls
  // super, or throw before it does.
  element._releaseDisplaced();
}

// The most elements a report names.
const _maxChainLength = 12;

/// Package-internal: the short descriptions of [element] and of the elements
/// above it, nearest first, for a report. It names at most twelve.
///
/// The walk goes up from [parent] and not from the element's own parent,
/// which an element that has unmounted no longer knows. It ends at the top of
/// a subtree that was dropped, because that top has no parent.
@internal
List<String> describeElementChain(Element element, Element? parent) {
  String describe(Element e) => '${e._component.runtimeType}#${e.elementId}';
  final chain = [describe(element)];
  for (
    var e = parent;
    e != null && chain.length < _maxChainLength;
    e = e._parent
  ) {
    chain.add(describe(e));
  }
  return chain;
}

/// Package-internal: whether an error left the last rebuild of [element], so
/// that it holds a component it has not built.
///
/// False for an element that held its error: that rebuild returned.
@internal
bool lastBuildFailed(Element element) => element._buildFailed;

/// Package-internal: the error for a use, named [member], of [element] while
/// it is inactive.
@internal
StateError inactiveElementError(Element element, String member) {
  final owner = element.owner;
  if (owner != null &&
      owner.lifecyclePhaseGuard.phase == TreeLifecyclePhase.dispose) {
    return StateError(
      '$member called while a State is being disposed, on an element that '
      'has left the tree. It has no ancestors to look up. Take the handle '
      'earlier and keep it: call watch in didChangeDependencies, replace the '
      'stored handle when that runs again, and call the stored handle from '
      'dispose.',
    );
  }
  return StateError(
    '$member used while its element is inactive: its parent dropped it, and '
    'it is unmounted when the flush ends unless another parent takes it by a '
    'GlobalKey. An inactive element has no place in the tree to read from or '
    'to rebuild.',
  );
}

/// Package-internal: what an element implements that holds something which may
/// not come along when a parent takes the subtree it is in by its [GlobalKey].
///
/// [Element] does not implement it and has no such step. The move calls it on
/// the elements that do.
@internal
abstract interface class SettlesAfterMove {
  /// Says that this element has its new place.
  ///
  /// Called parent before child, once the parents and the depths of the whole
  /// subtree are set and before any of it is activated. What this element lets
  /// go of here is not visited, is never activated, and is unmounted when the
  /// flush ends. Returns what is still to do once the subtree is active and up
  /// to date with its component, or null for nothing.
  void Function()? placeTaken();
}

// Puts [element], just taken by its GlobalKey, under [parent]: sets the parent
// and the depth of the whole subtree, tells each element of it that settles
// after a move, then activates it parent before child. Returns what those
// elements have yet to do.
List<void Function()> _activateWithParent(Element element, Element parent) {
  element._parent = parent;
  void setDepth(Element e, int depth) {
    e.depth = depth;
    e.visitChildren((child) => setDepth(child, depth + 1));
  }

  final owed = <void Function()>[];
  void tell(Element e) {
    if (e case final SettlesAfterMove settling) {
      final settle = settling.placeTaken();
      if (settle != null) owed.add(settle);
    }
    e.visitChildren(tell);
  }

  void activate(Element e) {
    e.activate();
    e.visitChildren(activate);
  }

  setDepth(element, parent.depth + 1);
  tell(element);
  activate(element);
  return owed;
}

/// Package-internal bridge. Defined alongside [Element] so that
/// [Element._dependencies] can be typed `Set<InheritedElementBase>` without
/// importing `inherited.dart` (which would create a problematic cross-library
/// private-access cycle). Do not use or extend directly — use
/// `InheritedComponent`/`InheritedElement` instead.
@internal
abstract class InheritedElementBase extends Element {
  /// Forwards [component] to [Element].
  InheritedElementBase(super.component);

  /// Whether this element provides values of exact type [T].
  ///
  /// The parent walk of [Element.dependOnInheritedValueOfExactType] matches by
  /// it, whether or not a value is held.
  bool providesExactType<T>();

  /// The provided value as [T], or null when this element holds none.
  ///
  /// It is also null when [providesExactType] is false for [T].
  T? getValueAs<T>();

  /// Registers [element] as a dependent. Idempotent (set-add).
  ///
  /// [aspect] scopes the dependency for an aspect-aware provider
  /// (`InheritedModelElement`). A provider with no aspect vocabulary rejects a
  /// non-null [aspect] with [ArgumentError].
  void addDependent(Element element, {Object? aspect});

  /// Removes [element] from this element's dependent set and clears the
  /// corresponding back-link in [element]'s dependency set.
  void removeDependent(Element element);

  /// Package-internal: a dependent calls it when it begins a rebuild, before
  /// its build runs, so that this element can drop what belongs to the last
  /// build of [dependent].
  ///
  /// The dependency itself stays. Does nothing by default.
  @internal
  void dependentRebuilding(Element dependent) {}

  /// Package-internal: [dependent] left the tree, or is moving in it, while it
  /// depended on this element, and may still call what it took here.
  ///
  /// Does nothing by default.
  @internal
  void dependentDisplaced(Element dependent) {}

  /// Package-internal: [dependent], which [dependentDisplaced] named, has
  /// rebuilt at its new place or has unmounted. It must not throw.
  ///
  /// Does nothing by default.
  @internal
  void displacedDependentReleased(Element dependent) {}
}

/// Legacy name for [Element].
@Deprecated('Use Element instead.')
typedef Branch = Element;

/// Legacy name for [InheritedElementBase].
@Deprecated('Use InheritedElementBase instead.')
typedef InheritedBranchBase = InheritedElementBase;
