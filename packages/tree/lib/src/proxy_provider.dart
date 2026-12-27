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
  _ProviderValueOwner(this._disposeValue, this._value);

  final ProviderDispose<R>? _disposeValue;
  R? _value;

  /// Whether [_value] came from an update. A created seed did not: it is kept
  /// for the first update, however long the inputs are absent.
  bool _derived = false;

  /// Whether the inputs were lost and no update has returned since.
  bool _withdrawn = false;

  R? get value => _value;

  /// Installs the [value] an update returned. A distinct previous value is
  /// disposed through [after], which runs the disposal once the flush has
  /// unmounted what it dropped.
  void _replace(R value, {required void Function(VoidCallback work) after}) {
    final previous = _value;
    _derived = true;
    _withdrawn = false;
    if (identical(previous, value)) return;
    _value = value;
    final dispose = _disposeValue;
    if (previous == null || dispose == null) return;
    after(() => dispose(previous));
  }

  /// Disposes a derived value through [after], unless an update returns
  /// before that: the proxy may find its inputs again before the finalize.
  void _withdraw({required void Function(VoidCallback work) after}) {
    if (!_derived || _withdrawn) return;
    _withdrawn = true;
    after(() {
      if (_withdrawn) _dispose();
    });
  }

  void _dispose() {
    final value = _value;
    _value = null;
    _derived = false;
    _withdrawn = false;
    if (value != null) _disposeValue?.call(value);
  }
}

/// The ownership state of every ProxyProvider arity.
final class _ProxyProviderState<R extends Object>
    extends SingleChildState<_ProxyProviderBase<R>> {
  _ProviderValueOwner<R>? _owner;

  /// The tree's owner, set by [_ProviderElement] before every build.
  late BuildOwner _treeOwner;

  @override
  void initState() {
    _owner = _ProviderValueOwner<R>(
      component._dispose,
      component._create?.call(context),
    );
  }

  /// Disposes the value the proxy still holds. [_ProviderElement] calls it
  /// once the subtree is unmounted.
  void _disposeOwnedAfterSubtree() => _owner?._dispose();

  @override
  Component buildWithChild(BuildContext context, Component child) {
    final owner = _owner!;
    // An update that throws leaves the value as it is, for the next update.
    final value = component._derive(context, owner.value);
    // A state this flush drops kept the previous value and calls it from its
    // dispose, which runs when the flush ends: dispose the value after that.
    if (value == null) {
      owner._withdraw(after: _treeOwner.runAfterFinalize);
      return child;
    }
    owner._replace(value, after: _treeOwner.runAfterFinalize);
    // Registered under the NULLABLE spelling `R?`: every lookup verb asks for
    // `T?`, so `watch<R>()` and `watch<R?>()` resolve the same exact key.
    return InheritedComponent<R?>(value: value, child: child);
  }
}

/// The proxy's element: a [SingleChildStatefulElement] that hands the tree's
/// owner to its state and disposes the value the proxy holds when it unmounts.
///
/// A proxy needs no unwind of its own for a mount that fails beneath it.
/// The tree lets go of every element whose mount threw, with what it had
/// mounted, and unmounts them when the flush ends (at once under
/// [BuildOwner.mountRoot]). The value is disposed only with the subtree fully
/// down: a descendant state that kept it can still call it from its own
/// dispose. Across a [Nest] chain the subtree contains every inner provider,
/// so disposal runs inner-before-outer.
final class _ProviderElement extends SingleChildStatefulElement {
  _ProviderElement(_ProxyProviderBase<Object> super.component);

  @override
  void performRebuild() {
    (state as _ProxyProviderState)._treeOwner = owner!;
    super.performRebuild();
  }

  @override
  void unmount() {
    super.unmount();
    (state as _ProxyProviderState)._disposeOwnedAfterSubtree();
  }
}
