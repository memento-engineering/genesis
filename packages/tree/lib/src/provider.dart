import 'package:genesis_tree/genesis_tree.dart';

/// Creates the value a [Provider] OWNS, from ambient tree state.
///
/// Runs exactly once per mount, inside `initState`. Lookups through [BuildContext]
/// here must be dependency-free — use the [ProviderBuildContext.read] verb (the
/// substrate asserts on a build-binding `dependOn` lookup in `initState`). This
/// is how a provider constructs its value from ambient configuration provided
/// by an ancestor.
typedef ProviderCreate<T extends Object> = T Function(BuildContext context);

/// Disposes a value a [Provider] CREATED.
///
/// Never called for an adopted ([Provider.value]) instance — ownership follows
/// construction: the tree disposes only what the tree created. Runs only after the provider's subtree is FULLY unmounted, so a
/// descendant `State` that kept a handle to the value (taken with `watch` in
/// `didChangeDependencies`) can still call it from its own `dispose`, and a
/// [Nest] chain disposes inner-before-outer (reverse creation order — a value
/// built from an ancestor-provided one goes down before its dependency).
///
/// A `State` never looks the value up at disposal: `watch` and `read` throw
/// from `State.dispose`, because an element that is being disposed has left
/// the tree. It calls the handle it stored.
typedef ProviderDispose<T extends Object> = void Function(T value);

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

/// Shared provider configuration consumed by the one ownership state/element
/// path. Adopted [Provider.value] instances are the only values outside that
/// path.
abstract class _ProviderComponentBase<R extends Object>
    extends SingleChildStatefulComponent {
  const _ProviderComponentBase({super.child, super.key});

  ProviderCreate<R>? get _providerCreate;
  ProviderDispose<R>? get _providerDispose;
  bool get _treeOwnsValues;

  @override
  SingleChildStatefulElement createElement() => _ProviderElement(this);
}

/// A MOUNTED SEED providing an ambient value of type [T] to its subtree.
///
/// `Provider` sits on the single-child ancestry ([SingleChildStatefulComponent]),
/// so it composes both ways:
///
/// - standalone, wrapping its own `child:`;
/// - as a link in a [Nest] — the multi-provider sugar; there is deliberately
///   no dedicated wrapper type:
///
/// ```dart
/// Nest(
///   children: [
///     Provider<Settings>(create: (context) => Settings(...)),
///     Provider<Client>(create: (context) => Client(...)),
///   ],
///   child: Application(),
/// )
/// ```
///
/// **Lifecycle.** A create-provider runs [ProviderCreate] exactly once per
/// mount, in `initState`; the tree owns the created value and disposes it at
/// unmount through [ProviderDispose] — AFTER the subtree is fully down, so
/// a handle that a descendant `State` kept is still live in its `dispose`,
/// and a [Nest] chain disposes inner-before-outer. A [Provider.value]
/// provider ADOPTS an
/// instance held by another owner and never disposes it. The build is pure:
/// it projects the value over the child as an [InheritedComponent] and does
/// nothing else.
///
/// **Failed mount.** A `create` that throws fails the whole mount, and the
/// unwind strands no owned value: every provider whose own mount encloses the
/// failure — the failing provider itself, each earlier link of the same
/// [Nest] chain, every provider ancestor — disposes what it already created,
/// in reverse creation order, before the error rethrows (see
/// [_ProviderElement] for the mechanism and its exact extent).
///
/// **Reconcile.** Same runtimeType + key updates in place: a `.value` update
/// propagates to dependents through [InheritedComponent.updateShouldNotify]; a
/// create-provider never re-runs `create` on update. A type or key change is
/// unmount + remount by substrate rules — the provider's kind (create vs
/// `.value`) is therefore fixed for the life of a mounted element.
///
/// **Availability.** Descendants bind with [ProviderBuildContext.watch] —
/// nullable when asked: `watch<T>()` throws [StateError] when no provider of
/// `T` is in scope, `watch<T?>()` returns null, which is how a caller declares
/// absence a designed posture.
/// A provider is seen by the elements beneath it and by no others. An element
/// that a [GlobalKey] moves beneath a provider reads again there; an element
/// beside a provider is never rebuilt for it.
final class Provider<T extends Object> extends _ProviderComponentBase<T> {
  /// A provider whose value the TREE creates and owns: [create] runs once per
  /// mount and [dispose] (if any) runs at unmount with the created value.
  ///
  /// Never pass a pre-built instance through [create] — that falsely assigns
  /// ownership to the tree; adopt it with
  /// [Provider.value] instead.
  const Provider({
    required ProviderCreate<T> create,
    ProviderDispose<T>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose,
       _value = null;

  /// A provider ADOPTING [value] — an instance held by another owner. The tree
  /// never disposes it; a changed value on reconcile propagates to dependents.
  const Provider.value({required T value, super.child, super.key})
    : _value = value,
      _create = null,
      _dispose = null;

  final ProviderCreate<T>? _create;
  final ProviderDispose<T>? _dispose;
  final T? _value;

  @override
  ProviderCreate<T>? get _providerCreate => _create;

  @override
  ProviderDispose<T>? get _providerDispose => _dispose;

  @override
  bool get _treeOwnsValues => _create != null;

  @override
  SingleChildState<Provider<T>> createState() => _ProviderState<T>();
}

/// Shared lifecycle configuration for every ProxyProvider arity.
abstract class _ProxyProviderBase<R extends Object>
    extends _ProviderComponentBase<R> {
  const _ProxyProviderBase({
    ProviderCreate<R>? create,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  ProviderCreate<R>? get _providerCreate => _create;

  @override
  ProviderDispose<R>? get _providerDispose => _dispose;

  @override
  bool get _treeOwnsValues => true;

  /// Watches every declared input, then returns null when any REQUIRED
  /// (non-nullable) input is absent, or invokes this arity's typed callback
  /// with all resolved values — an absent nullable input resolves to null.
  R? _derive(BuildContext context, R? previous);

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

/// Adds the provider lookup verbs to [BuildContext] — two verbs, one lookup
/// system.
///
/// **Nullability follows the type argument.** Each verb is one lookup and one
/// cast. Every provider registers under the NULLABLE spelling of its type and
/// every lookup asks for that spelling, so `T` and `T?` resolve the same
/// `Provider<T>`. `watch<T>()` / `read<T>()` throw a [StateError] naming the
/// type and the requesting element when no provider of `T` is in scope, or when
/// the nearest one holds no value — a missing dependency is a composition
/// defect. `watch<T?>()` / `read<T?>()` return null for absence — nullable when
/// asked, which is how a caller declares absence a designed posture.
extension ProviderBuildContext on BuildContext {
  /// The build-time BINDING verb: the nearest [T], binding this element to the
  /// provider that holds it, so a changed value rebuilds this element.
  ///
  /// Nullable when asked: when no provider of [T] stands above this element, or
  /// the nearest one holds no value, a non-nullable [T] throws [StateError] and
  /// a nullable [T] gives null. An element that found none is not rebuilt when
  /// a provider mounts elsewhere in the tree. It reads again when it is next
  /// built, or when a [GlobalKey] moves it.
  ///
  /// Use [read] for a non-binding snapshot lookup from an effect path.
  T watch<T>() {
    final value = dependOnInheritedValueOfExactType<T?>();
    if (value == null && null is! T) {
      throw StateError(
        'watch<$T>() found no provider of $T in scope for element '
        '$elementId (key $key), or the nearest one holds no value. '
        'Provide a value above this element '
        '(Provider<$T>), or write watch<$T?>() if absence is acceptable.',
      );
    }
    return value as T;
  }

  /// The effect-path SNAPSHOT verb: the nearest [T] without registering any
  /// dependency. A later change, mount, or unmount of the provider does not
  /// rebuild this element.
  ///
  /// Nullable when asked: when no provider of [T] stands above this element, or
  /// the nearest one holds no value, a non-nullable [T] throws [StateError] and
  /// a nullable [T] gives null.
  T read<T>() {
    final value = getInheritedValueOfExactType<T?>();
    if (value == null && null is! T) {
      throw StateError(
        'read<$T>() found no provider of $T in scope for element '
        '$elementId (key $key), or the nearest one holds no value. '
        'Provide a value above this element '
        '(Provider<$T>), or write read<$T?>() if absence is acceptable.',
      );
    }
    return value as T;
  }
}

// --- Provider internals -----------------------------------------------------

/// Owns one provider-created value and its mount-captured disposal policy.
///
/// Both Provider and every ProxyProvider arity use this owner. Adopted
/// Provider.value instances never enter it. Replacement installs the new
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
  /// one disposes.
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

/// The one ownership/projection state shared by Provider and ProxyProvider.
abstract class _ProviderStateBase<
  S extends _ProviderComponentBase<R>,
  R extends Object
>
    extends SingleChildState<S> {
  _ProviderValueOwner<R>? _owner;

  /// The tree's owner, set by [_ProviderElement] before every build.
  BuildOwner? _treeOwner;

  @override
  void initState() {
    if (!component._treeOwnsValues) return;
    final owner = _owner = _ProviderValueOwner<R>(component._providerDispose);
    final create = component._providerCreate;
    if (create != null) owner._replace(create(context));
  }

  /// Resolves the value to project for this build, or null while a proxy is
  /// still missing at least one dependency.
  R? valueForBuild(BuildContext context);

  /// Final-disposal fallback for a value that no [_ProviderInherited]
  /// projects when the provider unmounts: a proxy whose dependencies never
  /// resolved, or lost them again, and a provider whose first build threw.
  /// For a projected value this is a no-op, because that inherited element
  /// has already cleared the same stable owner.
  void _disposeOwnedAfterSubtree() => _owner?._dispose();

  @override
  Component buildWithChild(BuildContext context, Component child) {
    final value = valueForBuild(context);
    if (value == null) return child;
    // Registered under the NULLABLE spelling `R?`: every lookup verb asks for
    // `T?`, so `watch<R>()` and `watch<R?>()` resolve the same exact key.
    return _ProviderInherited<R?>(value: value, child: child, owner: _owner);
  }
}

final class _ProviderState<T extends Object>
    extends _ProviderStateBase<Provider<T>, T> {
  @override
  T? valueForBuild(BuildContext context) {
    // Reading component._value (not a cached copy) propagates a `.value` update.
    // The bidirectional kind guard is deliberately loud in every build mode,
    // preserving the release-mode invariant doctrine across the shared base.
    final adopted = component._value;
    final owned = _owner?.value;
    if (adopted != null && owned != null) {
      throw StateError(
        'Provider<$T> reconciled from create: into .value — the provider kind '
        'is fixed for the life of a mounted element (same runtimeType + key '
        'updates in place). Change the type or key to remount instead.',
      );
    }
    final value = adopted ?? owned;
    if (value == null) {
      throw StateError(
        'Provider<$T> reconciled from .value into create: — the provider kind '
        'is fixed for the life of a mounted element (same runtimeType + key '
        'updates in place). Change the type or key to remount instead.',
      );
    }
    return value;
  }
}

final class _ProxyProviderState<R extends Object>
    extends _ProviderStateBase<_ProxyProviderBase<R>, R> {
  @override
  R? valueForBuild(BuildContext context) {
    final owner = _owner!;
    final value = component._derive(context, owner.value);
    if (value == null) return null;
    // A state this flush drops kept the previous value and calls it from its
    // dispose, which runs when the flush ends: dispose the value after that.
    owner._replace(value, after: _treeOwner?.runAfterFinalize);
    return owner.value;
  }
}

/// The provider's element: a [SingleChildStatefulElement] that hands the
/// tree's owner to its state and disposes a value that was never projected.
///
/// A provider needs no unwind of its own for a mount that fails beneath it.
/// The tree lets go of every element whose mount threw, with what it had
/// mounted, and unmounts them when the flush ends (at once under
/// [BuildOwner.mountRoot]). The owned value is then disposed where it always
/// is: by the projecting element's unmount, after the states beneath it, or
/// by this element's unmount when nothing was projected. Across a [Nest]
/// chain that is still inner-before-outer.
final class _ProviderElement extends SingleChildStatefulElement {
  _ProviderElement(_ProviderComponentBase<Object> super.component);

  @override
  void performRebuild() {
    (state as _ProviderStateBase)._treeOwner = owner;
    super.performRebuild();
  }

  @override
  void unmount() {
    super.unmount();
    (state as _ProviderStateBase)._disposeOwnedAfterSubtree();
  }
}

/// The provider's projection over its child: a plain [InheritedComponent] whose
/// element disposes the owned value after the subtree is unmounted.
///
/// [T] is always the nullable spelling of the provided type (`X?` for a
/// `Provider<X>`); the value itself is never null.
final class _ProviderInherited<T> extends InheritedComponent<T> {
  const _ProviderInherited({
    required super.value,
    required super.child,
    required this.owner,
  }) : assert(null is T, 'a provider registers under the nullable spelling');

  /// The stable owner whose disposal policy was captured at mount. Null only
  /// for an adopted Provider.value instance.
  final _ProviderValueOwner<Object>? owner;

  @override
  InheritedElement<T> createElement() => _ProviderInheritedElement<T>(this);
}

final class _ProviderInheritedElement<T> extends InheritedElement<T> {
  _ProviderInheritedElement(_ProviderInherited<T> super.component);

  @override
  void mount(Element? parent, Object? slot) {
    (component as _ProviderInherited<T>).owner?._projection = this;
    super.mount(parent, slot);
  }

  @override
  void unmount() {
    final owner = (component as _ProviderInherited<T>).owner;
    super.unmount();
    // Dispose an OWNED value only now, with the subtree fully down: a
    // descendant state that kept a handle to it could still call it from its
    // own dispose, and across a Nest chain this element's subtree contained
    // every inner provider — disposal therefore runs inner-before-outer,
    // reverse creation order (an inner value built from an outer one goes
    // down before its dependency). An element that the provider replaced
    // with another projection of the same owner leaves the value alone.
    if (owner != null && identical(owner._projection, this)) {
      owner._projection = null;
      owner._dispose();
    }
  }
}
