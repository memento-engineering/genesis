/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'package:meta/meta.dart';

import 'buildable_element.dart';
import 'component.dart';
import 'build_context.dart';
import 'tree_lifecycle_phase.dart';
import 'build_owner.dart';

/// A [Component] whose element owns mutable [State] — the StatefulWidget analogue.
abstract class StatefulComponent extends Component {
  /// Creates a stateful component, optionally [key]ed.
  const StatefulComponent({super.key});

  /// Creates the mutable state for a element of this component.
  @factory
  State<StatefulComponent> createState();

  @override
  StatefulElement createElement() => StatefulElement(this);

  @override
  @Deprecated('Use createElement instead.')
  StatefulElement createBranch() => createElement();
}

/// Mutable state owned by a [StatefulElement], with the
/// initState/didChangeDependencies/build/dispose lifecycle.
abstract class State<T extends StatefulComponent> {
  /// The current [StatefulComponent] configuration of the owning element.
  T get component => _element!.component as T;

  /// Legacy spelling for [component].
  @Deprecated('Use component instead.')
  T get seed => component;

  /// The owning element's capability handle: a separate object, never
  /// the element itself; throws [StateError] when used while the element is
  /// inactive or after it unmounts.
  BuildContext get context {
    assert(_element != null, 'context accessed outside element lifecycle');
    return _element!.context;
  }

  StatefulElement? _element;

  /// Called exactly once, before the first build.
  ///
  /// Inherited lookups here must be dependency-free — use
  /// `context.getInheritedValueOfExactType<T>()`. Registering a dependency
  /// (`dependOnInheritedValueOfExactType`) asserts in debug mode: initState
  /// never re-runs, so the natural move of caching the returned value goes
  /// stale when the provider changes. Cache-and-track belongs in
  /// [didChangeDependencies], which re-runs on every change.
  @protected
  void initState() {}

  /// Called after [initState] and whenever a depended-on inherited value
  /// changes, before the next build.
  @protected
  void didChangeDependencies() {}

  /// Describes the child subtree for the current configuration and state.
  Component build(BuildContext context);

  /// Called when the owning element is taken out of the tree: its parent
  /// dropped it, or dropped an element above it.
  ///
  /// The element is then either put back under another parent that took it,
  /// or a subtree it is in, by a `GlobalKey`, in which case [activate] runs
  /// before the flush ends; or unmounted, in which case [dispose] runs when
  /// the flush ends. Release here what ties this state to its place in the
  /// tree, and take it again in [activate].
  @protected
  void deactivate() {}

  /// Called when the owning element is put back into the tree after
  /// [deactivate], under the parent that took it by a `GlobalKey`.
  ///
  /// The element is rebuilt afterwards, and [didChangeDependencies] runs
  /// first if it watched anything: the providers above its new place may
  /// differ from those above its old one.
  @protected
  void activate() {}

  /// Called once, when the owning element unmounts at the end of the flush
  /// in which it was dropped. The states beneath this one have already been
  /// disposed.
  ///
  /// Nothing can be looked up through [context] here: the element has left
  /// the tree, and `watch`, `read` and both inherited-value lookups throw
  /// [StateError]. A state that must call something at disposal keeps the
  /// handle: it takes it with `watch` in [didChangeDependencies], replaces
  /// what it stored when that runs again, and calls what it stored here.
  @protected
  void dispose() {}

  /// The setState analogue: applies [fn], then marks the owning element as
  /// needing rebuild.
  void setState(VoidCallback fn) {
    fn();
    _element!.markNeedsRebuild();
  }
}

/// Mounted element for a [StatefulComponent]: creates and owns the [State], drives
/// its lifecycle, and delegates [build] to it.
class StatefulElement extends BuildableElement {
  /// Creates the element and its [State] for [component].
  StatefulElement(StatefulComponent component) : super(component) {
    _state = component.createState();
    _state._element = this;
  }

  late final State<StatefulComponent> _state;
  bool _firstBuild = true;
  bool _needsDidChangeDependencies = false;

  /// The mutable state owned by this element.
  ///
  /// `@protected`: only this element and its subclasses reach it (a domain
  /// element upgrades the return type; an actionable element forwards to it).
  /// It is **not** public API — external layers must not reach into a element's
  /// `State`. Tests that need it access it with an
  /// `invalid_use_of_protected_member` ignore.
  @protected
  State<StatefulComponent> get state => _state;

  @override
  Component build(BuildContext context) => _state.build(context);

  @override
  T? dependOnInheritedValueOfExactType<T>({Object? aspect}) {
    owner!.lifecyclePhaseGuard.checkCanDependOnInheritedValueOfExactType<T>();
    return super.dependOnInheritedValueOfExactType<T>(aspect: aspect);
  }

  @override
  void dependencyChanged() {
    _needsDidChangeDependencies = true;
    markNeedsRebuild();
  }

  @override
  void performRebuild() {
    final lifecyclePhaseGuard = owner!.lifecyclePhaseGuard;
    lifecyclePhaseGuard.runInPhase<void>(TreeLifecyclePhase.building, () {
      if (_firstBuild) {
        _firstBuild = false;
        lifecyclePhaseGuard.runInPhase<void>(
          TreeLifecyclePhase.initState,
          _state.initState,
        );
        _needsDidChangeDependencies = true;
      }
      if (_needsDidChangeDependencies) {
        _needsDidChangeDependencies = false;
        try {
          lifecyclePhaseGuard.runInPhase<void>(
            TreeLifecyclePhase.didChangeDependencies,
            _state.didChangeDependencies,
          );
        } catch (_) {
          // Owed until it returns.
          _needsDidChangeDependencies = true;
          rethrow;
        }
      }
      super.performRebuild();
    });
  }

  @override
  void deactivate() {
    // The element leaves the tree even when the state's deactivate throws.
    try {
      _state.deactivate();
    } finally {
      super.deactivate();
    }
  }

  @override
  void activate() {
    super.activate();
    _state.activate();
    // Flutter's rule: a state that was put back is always rebuilt, at its
    // new place.
    markNeedsRebuild();
  }

  @override
  void unmount() {
    // The element reaches its end even when the state's dispose throws: the
    // owner reports the error, and nothing is left half unmounted.
    try {
      owner!.lifecyclePhaseGuard.runInPhase<void>(
        TreeLifecyclePhase.dispose,
        _state.dispose,
      );
    } finally {
      super.unmount();
    }
  }
}

/// Legacy name for [StatefulComponent].
@Deprecated('Use StatefulComponent instead.')
typedef StatefulSeed = StatefulComponent;

/// Legacy name for [StatefulElement].
@Deprecated('Use StatefulElement instead.')
typedef StatefulBranch = StatefulElement;
