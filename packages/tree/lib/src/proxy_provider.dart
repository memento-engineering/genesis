import 'package:genesis_tree/genesis_tree.dart';

/// Derives an owned [R] from one ambient [T] and the nullable previous [R].
typedef ProxyProviderUpdate<T, R extends Object> =
    R Function(BuildContext context, T value, R? previous);

/// Derives an owned [R] from two ambient values and the nullable previous [R].
typedef ProxyProvider2Update<T1, T2, R extends Object> =
    R Function(BuildContext context, T1 value1, T2 value2, R? previous);

/// Derives an owned [R] from three ambient values and the nullable previous
/// [R].
typedef ProxyProvider3Update<T1, T2, T3, R extends Object> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      R? previous,
    );

/// Derives an owned [R] from four ambient values and the nullable previous
/// [R].
typedef ProxyProvider4Update<T1, T2, T3, T4, R extends Object> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      T4 value4,
      R? previous,
    );

/// Derives an owned [R] from five ambient values and the nullable previous
/// [R].
typedef ProxyProvider5Update<T1, T2, T3, T4, T5, R extends Object> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      T4 value4,
      T5 value5,
      R? previous,
    );

/// Derives an owned [R] from six ambient values and the nullable previous [R].
typedef ProxyProvider6Update<T1, T2, T3, T4, T5, T6, R extends Object> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      T4 value4,
      T5 value5,
      T6 value6,
      R? previous,
    );

/// The shared lifecycle configuration of every ProxyProvider arity, consumed
/// by the one ownership state/element path.
abstract class _ProxyProviderBase<R extends Object>
    extends SingleChildStatefulComponent {
  const _ProxyProviderBase({
    ProviderCreate<R>? create,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  /// Watches every declared input, then returns null when any REQUIRED
  /// (non-nullable) input is absent, or invokes this arity's typed callback
  /// with all resolved values — an absent nullable input resolves to null.
  R? _derive(BuildContext context, R? previous);

  @override
  SingleChildStatefulElement createElement() => _ProviderElement(this);

  @override
  SingleChildState<_ProxyProviderBase<R>> createState() =>
      _ProxyProviderState<R>();
}

/// Provides an owned [R] derived from an ambient [T].
///
/// Every build watches [T]. Input nullability follows the type argument: a
/// non-nullable [T] is required, so the proxy is unavailable (nothing is
/// built or projected) until a provider of [T] is in scope; a nullable [T]
/// never gates, and an absent value reaches [update] as null. Once the
/// inputs resolve, [update] receives the current value and the previous [R],
/// and its result is projected to descendants. The same rule applies to every
/// input of [ProxyProvider2] through [ProxyProvider6].
/// The optional [create] runs once at mount and seeds the first update's
/// `previous`; without it, the first update receives null. Every distinct
/// created or updated [R] is tree-owned and disposed after it is replaced or
/// after descendant teardown. A replaced value is disposed when the flush
/// that replaced it ends, after the states that flush dropped: a descendant
/// that kept the old value can still call it from `didChangeDependencies`
/// and from `dispose`. There is deliberately no `.value` form: adoption
/// remains [Provider.value].
final class ProxyProvider<T, R extends Object> extends _ProxyProviderBase<R> {
  /// Creates a one-input proxy provider.
  const ProxyProvider({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] from [T] and the nullable previous [R].
  final ProxyProviderUpdate<T, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value = context.watch<T?>();
    if ((value == null && null is! T)) {
      return null;
    }
    return update(context, value as T, previous);
  }
}

/// Provides an owned [R] derived from two ambient values.
final class ProxyProvider2<T1, T2, R extends Object>
    extends _ProxyProviderBase<R> {
  /// Creates a two-input proxy provider.
  const ProxyProvider2({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] after both dependencies resolve.
  final ProxyProvider2Update<T1, T2, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value1 = context.watch<T1?>();
    final value2 = context.watch<T2?>();
    if ((value1 == null && null is! T1) || (value2 == null && null is! T2)) {
      return null;
    }
    return update(context, value1 as T1, value2 as T2, previous);
  }
}

/// Provides an owned [R] derived from three ambient values.
final class ProxyProvider3<T1, T2, T3, R extends Object>
    extends _ProxyProviderBase<R> {
  /// Creates a three-input proxy provider.
  const ProxyProvider3({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] after all three dependencies resolve.
  final ProxyProvider3Update<T1, T2, T3, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value1 = context.watch<T1?>();
    final value2 = context.watch<T2?>();
    final value3 = context.watch<T3?>();
    if ((value1 == null && null is! T1) ||
        (value2 == null && null is! T2) ||
        (value3 == null && null is! T3)) {
      return null;
    }
    return update(context, value1 as T1, value2 as T2, value3 as T3, previous);
  }
}

/// Provides an owned [R] derived from four ambient values.
final class ProxyProvider4<T1, T2, T3, T4, R extends Object>
    extends _ProxyProviderBase<R> {
  /// Creates a four-input proxy provider.
  const ProxyProvider4({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] after all four dependencies resolve.
  final ProxyProvider4Update<T1, T2, T3, T4, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value1 = context.watch<T1?>();
    final value2 = context.watch<T2?>();
    final value3 = context.watch<T3?>();
    final value4 = context.watch<T4?>();
    if ((value1 == null && null is! T1) ||
        (value2 == null && null is! T2) ||
        (value3 == null && null is! T3) ||
        (value4 == null && null is! T4)) {
      return null;
    }
    return update(
      context,
      value1 as T1,
      value2 as T2,
      value3 as T3,
      value4 as T4,
      previous,
    );
  }
}

/// Provides an owned [R] derived from five ambient values.
final class ProxyProvider5<T1, T2, T3, T4, T5, R extends Object>
    extends _ProxyProviderBase<R> {
  /// Creates a five-input proxy provider.
  const ProxyProvider5({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] after all five dependencies resolve.
  final ProxyProvider5Update<T1, T2, T3, T4, T5, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value1 = context.watch<T1?>();
    final value2 = context.watch<T2?>();
    final value3 = context.watch<T3?>();
    final value4 = context.watch<T4?>();
    final value5 = context.watch<T5?>();
    if ((value1 == null && null is! T1) ||
        (value2 == null && null is! T2) ||
        (value3 == null && null is! T3) ||
        (value4 == null && null is! T4) ||
        (value5 == null && null is! T5)) {
      return null;
    }
    return update(
      context,
      value1 as T1,
      value2 as T2,
      value3 as T3,
      value4 as T4,
      value5 as T5,
      previous,
    );
  }
}

/// Provides an owned [R] derived from six ambient values.
final class ProxyProvider6<T1, T2, T3, T4, T5, T6, R extends Object>
    extends _ProxyProviderBase<R> {
  /// Creates a six-input proxy provider.
  const ProxyProvider6({
    super.create,
    required this.update,
    super.dispose,
    super.child,
    super.key,
  });

  /// Derives the next [R] after all six dependencies resolve.
  final ProxyProvider6Update<T1, T2, T3, T4, T5, T6, R> update;

  @override
  R? _derive(BuildContext context, R? previous) {
    // Watch every input before checking any. An early return would leave the
    // later inputs without a dependency. A null for a non-nullable input
    // withholds R; a nullable input passes it through.
    final value1 = context.watch<T1?>();
    final value2 = context.watch<T2?>();
    final value3 = context.watch<T3?>();
    final value4 = context.watch<T4?>();
    final value5 = context.watch<T5?>();
    final value6 = context.watch<T6?>();
    if ((value1 == null && null is! T1) ||
        (value2 == null && null is! T2) ||
        (value3 == null && null is! T3) ||
        (value4 == null && null is! T4) ||
        (value5 == null && null is! T5) ||
        (value6 == null && null is! T6)) {
      return null;
    }
    return update(
      context,
      value1 as T1,
      value2 as T2,
      value3 as T3,
      value4 as T4,
      value5 as T5,
      value6 as T6,
      previous,
    );
  }
}

// --- Proxy internals --------------------------------------------------------

/// Owns one derived value and its mount-captured disposal policy.
///
/// Every ProxyProvider arity uses this owner. Replacement installs the new
/// value first, then disposes a distinct previous value; identity retention
/// is not a replacement. Final disposal clears first, so every value is
/// disposed at most once even when a callback throws.
final class _ProviderValueOwner<R extends Object> {
  _ProviderValueOwner(this._disposeValue);

  final ProviderDispose<R>? _disposeValue;
  R? _value;

  /// The inherited element that projects [value] now. A proxy that loses its
  /// inputs and finds them again builds a second one over this same owner
  /// while the first may still be waiting to be unmounted; only the current
  /// one disposes. It is null while the proxy rebuilds, and stays so when that
  /// rebuild fails: the proxy drops its child then and keeps the value.
  Object? _projection;

  R? get value => _value;

  /// Installs [value]. A distinct previous value is disposed through
  /// [after], which runs the disposal once the flush has unmounted what it
  /// dropped; with no [after] it is disposed at once.
  void _replace(R value, {void Function(VoidCallback work)? after}) {
    final previous = _value;
    if (identical(previous, value)) return;
    _value = value;
    final dispose = _disposeValue;
    if (previous == null || dispose == null) return;
    if (after == null) {
      dispose(previous);
    } else {
      after(() => dispose(previous));
    }
  }

  void _dispose() {
    final value = _value;
    _value = null;
    if (value != null) _disposeValue?.call(value);
  }
}

/// The ownership/projection state of every ProxyProvider arity.
final class _ProxyProviderState<R extends Object>
    extends SingleChildState<_ProxyProviderBase<R>> {
  _ProviderValueOwner<R>? _owner;

  /// The tree's owner, set by [_ProviderElement] before every build.
  BuildOwner? _treeOwner;

  @override
  void initState() {
    final owner = _owner = _ProviderValueOwner<R>(component._dispose);
    final create = component._create;
    if (create != null) owner._replace(create(context));
  }

  /// Resolves the value to project for this build, or null while the proxy is
  /// still missing at least one dependency.
  R? _valueForBuild(BuildContext context) {
    final owner = _owner!;
    final value = component._derive(context, owner.value);
    if (value == null) return null;
    // A state this flush drops kept the previous value and calls it from its
    // dispose, which runs when the flush ends: dispose the value after that.
    owner._replace(value, after: _treeOwner?.runAfterFinalize);
    return owner.value;
  }

  /// Final-disposal fallback for a value that no [_ProviderInherited]
  /// projects when the proxy unmounts: its dependencies never resolved, or
  /// were lost again, or its last build threw. For a projected value this is
  /// a no-op, because that inherited element has already cleared the same
  /// stable owner.
  void _disposeOwnedAfterSubtree() => _owner?._dispose();

  @override
  Component buildWithChild(BuildContext context, Component child) {
    final owner = _owner!;
    // Until this rebuild has a projection again, nobody disposes the value: a
    // projection that is dropped because the rebuild throws must not, since
    // the next update is given the value.
    final projection = owner._projection;
    owner._projection = null;
    final value = _valueForBuild(context);
    if (value == null) {
      // The inputs are lost: the projection goes, and the value with it.
      owner._projection = projection;
      return child;
    }
    // Registered under the NULLABLE spelling `R?`: every lookup verb asks for
    // `T?`, so `watch<R>()` and `watch<R?>()` resolve the same exact key.
    return _ProviderInherited<R?>(value: value, child: child, owner: owner);
  }
}

/// The proxy's element: a [SingleChildStatefulElement] that hands the tree's
/// owner to its state and disposes a value that was never projected.
///
/// A proxy needs no unwind of its own for a mount that fails beneath it.
/// The tree lets go of every element whose mount threw, with what it had
/// mounted, and unmounts them when the flush ends (at once under
/// [BuildOwner.mountRoot]). The owned value is then disposed where it always
/// is: by the projecting element's unmount, after the states beneath it, or
/// by this element's unmount when nothing was projected. Across a [Nest]
/// chain that is still inner-before-outer.
final class _ProviderElement extends SingleChildStatefulElement {
  _ProviderElement(_ProxyProviderBase<Object> super.component);

  @override
  void performRebuild() {
    (state as _ProxyProviderState)._treeOwner = owner;
    super.performRebuild();
  }

  @override
  void unmount() {
    super.unmount();
    (state as _ProxyProviderState)._disposeOwnedAfterSubtree();
  }
}

/// The proxy's projection over its child: a plain [InheritedComponent] whose
/// element disposes the owned value after the subtree is unmounted.
///
/// [T] is always the nullable spelling of the provided type (`R?` for a proxy
/// that provides `R`); the value itself is never null.
final class _ProviderInherited<T> extends InheritedComponent<T> {
  const _ProviderInherited({
    required super.value,
    required super.child,
    required this.owner,
  }) : assert(null is T, 'a provider registers under the nullable spelling');

  /// The stable owner whose disposal policy was captured at mount.
  final _ProviderValueOwner<Object> owner;

  @override
  InheritedElement<T> createElement() => _ProviderInheritedElement<T>(this);
}

final class _ProviderInheritedElement<T> extends InheritedElement<T> {
  _ProviderInheritedElement(_ProviderInherited<T> super.component);

  @override
  void mount(Element? parent, Object? slot) {
    (component as _ProviderInherited<T>).owner._projection = this;
    super.mount(parent, slot);
  }

  @override
  void update(Component newComponent) {
    super.update(newComponent);
    (component as _ProviderInherited<T>).owner._projection = this;
  }

  @override
  void unmount() {
    final owner = (component as _ProviderInherited<T>).owner;
    super.unmount();
    // Dispose the value only now, with the subtree fully down: a
    // descendant state that kept a handle to it could still call it from its
    // own dispose, and across a Nest chain this element's subtree contained
    // every inner provider — disposal therefore runs inner-before-outer,
    // reverse creation order (an inner value built from an outer one goes
    // down before its dependency). An element that the proxy replaced
    // with another projection of the same owner leaves the value alone.
    if (identical(owner._projection, this)) {
      owner._projection = null;
      owner._dispose();
    }
  }
}
