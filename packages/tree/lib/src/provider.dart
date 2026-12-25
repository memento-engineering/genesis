import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:meta/meta.dart';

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
/// construction (`docs/STYLE.md` rule 2): the tree disposes only what the tree
/// created. Runs only after the provider's subtree is FULLY unmounted, so a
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
/// instance held by another owner and never disposes it (`docs/STYLE.md` rule
/// 2). The build is pure: it projects the value over the child as an
/// [InheritedComponent] and does nothing else (`docs/STYLE.md` rule 1).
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
/// absence a designed posture (`docs/STYLE.md` rules 3-4).
/// Its arrival in the tree and its unmount are announced to the enclosing
/// [ProviderScope] so availability notification is bidirectional; delivery
/// is deferred past the announcing flush pass (see [ProviderScope] for the
/// scheduling contract).
final class Provider<T extends Object> extends _ProviderComponentBase<T> {
  /// A provider whose value the TREE creates and owns: [create] runs once per
  /// mount and [dispose] (if any) runs at unmount with the created value.
  ///
  /// Never pass a pre-built instance through [create] — that falsely assigns
  /// ownership to the tree (`docs/STYLE.md` rule 2); adopt it with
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
  const Provider.value(T value, {super.child, super.key})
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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
    // Watch every input before checking any. An early return would leave
    // later absent types unregistered with ProviderScope. A null for a
    // non-nullable input withholds R; a nullable input passes it through.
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

/// The AVAILABILITY REGISTRY — one per tree, near the tree root.
///
/// It owns ONLY a pending-dependents-by-type map, and exists because the
/// substrate cannot register a dependency on a element that does not exist:
/// `dependOnInheritedValueOfExactType` returns null on a miss BEFORE any
/// dependent is added, so an absent [Provider] would otherwise leave no edge
/// to notify when it mounts.
///
/// [ProviderBuildContext.watch] resolves through the normal inherited ancestor
/// walk (nearest provider shadows); on a MISS it registers the calling element
/// here, keyed by the missed type. A [Provider] announces its arrival and
/// its unmount to this scope, and the scope notifies the affected dependents
/// (`dependencyChanged` through the owner's rebuild scheduling — never
/// re-entering a build).
///
/// **Scheduling.** A provider mounts and leaves MID-FLUSH (inside some
/// ancestor's rebuild), and the substrate forbids re-dirtying a element that
/// was already built in the in-progress flush pass
/// (`BuildOwner.scheduleRebuildFor`). Notification is therefore DEFERRED: the
/// registry queues the affected dependents and delivers `dependencyChanged`
/// after the current pass has drained. In a tree that a `TreeBinding`
/// mounted, the binding delivers when the build step that is running is
/// over, so the dependents build in the next frame. On a bare owner the
/// delivery comes from a microtask and the marked elements ride the owner's
/// next flush (the kernel schedules one off the `onNeedsFlush` edge; tests
/// pump the microtask queue and flush again).
///
/// **What each direction observably does.** A live dependent of a provider
/// is always a DESCENDANT of it, so it leaves the tree with it. The
/// arrival-side drain of pending dependents is the load-bearing direction: a
/// parked watcher rebuilds and re-resolves — still null when the new
/// provider is not its ancestor, the value when it is. A provider that a
/// `GlobalKey` moves announces its arrival at the new place.
///
/// The unmount-side ping is sent when the provider is unmounted, to the
/// dependents it had when it left the tree that are not back in it. Those
/// have been unmounted too, so delivery skips them: the direction is kept
/// for the contract and reaches nobody. A dependent that a `GlobalKey` took
/// to another place needs no ping, because the tree itself re-resolves it
/// there: its `didChangeDependencies` runs once for the move, and a watch
/// that now misses parks again.
final class ProviderScope extends SingleChildStatefulComponent {
  /// Creates the registry over [child] (null when placed in a [Nest]).
  const ProviderScope({super.child, super.key});

  @override
  SingleChildState<ProviderScope> createState() => _ProviderScopeState();
}

/// Adds the provider lookup verbs to [BuildContext] — two verbs, one lookup
/// system.
///
/// **Nullability follows the type argument.** Each verb is one lookup and one
/// cast. Every provider registers under the NULLABLE spelling of its type and
/// every lookup asks for that spelling, so `T` and `T?` resolve the same
/// `Provider<T>`. `watch<T>()` / `read<T>()` throw a [StateError] naming the
/// type and the requesting element when no provider of `T` is in scope — a
/// missing dependency is a composition defect. `watch<T?>()` / `read<T?>()`
/// return null for absence — nullable when asked, which is how a caller
/// declares absence a designed posture (`docs/STYLE.md` rules 3-4).
extension ProviderBuildContext on BuildContext {
  /// The build-time BINDING verb: the nearest [T], registering the dependency
  /// edge UNCONDITIONALLY — with the provider's element on a hit, or with the
  /// enclosing [ProviderScope]'s pending map on a miss.
  ///
  /// Nullable when asked: a miss throws [StateError] for a non-nullable [T]
  /// (after parking the pending registration, so the element still learns
  /// when a provider mounts) and returns null for a nullable [T]. The
  /// notification is bidirectional — mount and unmount announcements both
  /// reach the registered dependents — and DEFERRED: delivery comes after
  /// the flush pass the provider (un)mounted in, so the rebuild lands in the
  /// owner's next flush (see [ProviderScope] for scheduling and for what
  /// each direction observably does on this substrate).
  ///
  /// Use [read] for a non-binding snapshot lookup from an effect path.
  T watch<T>() {
    final value = dependOnInheritedValueOfExactType<T?>();
    if (value == null) {
      // MISS: the walk found no provider, so no element holds the edge. Park
      // the registration with the availability registry under `T?` — the
      // spelling every provider registers under, so `watch<X>()` and
      // `watch<X?>()` share one bucket. The registration rides the
      // substrate's own addDependent path (see _RegistryElement): the
      // registry element never notifies (its value is scope-lifetime stable),
      // and the dependency edge auto-releases when this element leaves the
      // tree.
      final registry = getInheritedValueOfExactType<AvailabilityRegistry?>();
      // Debug guard, release behavior unchanged: a scope-less miss is almost
      // always a composition mistake — the registration cannot park
      // anywhere, so the element would never learn when a Provider<T> mounts.
      // Applications should mount the scope near the tree root.
      assert(
        registry != null,
        'watch<$T>() missed with no ProviderScope ancestor: there is no '
        'availability registry to park the pending registration with, so this '
        'element can never be notified when a Provider<$T> mounts. Mount a '
        'ProviderScope near the tree root (above every watching element), or '
        'use read<$T>() if a one-shot snapshot is all that is needed.',
      );
      registry?._park<T?>(this);
      if (null is! T) {
        throw StateError(
          'watch<$T>() found no provider of $T in scope for element '
          '$elementId (key $key). Provide it above this element '
          '(Provider<$T>), or write watch<$T?>() if absence is acceptable.',
        );
      }
    }
    return value as T;
  }

  /// The effect-path SNAPSHOT verb: the nearest [T] without registering any
  /// dependency — neither live nor pending. A later change, mount, or unmount
  /// of the provider does not rebuild this element.
  ///
  /// Nullable when asked: a miss throws [StateError] for a non-nullable [T]
  /// and returns null for a nullable [T].
  T read<T>() {
    final value = getInheritedValueOfExactType<T?>();
    if (value == null && null is! T) {
      throw StateError(
        'read<$T>() found no provider of $T in scope for element '
        '$elementId (key $key). Provide it above this element '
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
/// element additionally announces its arrival and its unmount to the
/// availability registry.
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

  /// The registry captured at mount and at each activation — the unmount
  /// announcement must not re-walk a tree that is already coming down.
  AvailabilityRegistry? _registry;

  /// The dependents this element had when it left the tree. Kept until it is
  /// unmounted, which announces them, or put back, which forgets them.
  List<Element>? _departed;

  /// Live dependents, mirrored through the addDependent/removeDependent
  /// chokepoints (the base class set is a test-only surface).
  final Set<Element> _live = {};

  @override
  void addDependent(Element element, {Object? aspect}) {
    // Forward first: a plain provider rejects non-null aspects. Mirroring the
    // element before that rejection would leave a phantom live dependent.
    super.addDependent(element, aspect: aspect);
    _live.add(element);
  }

  @override
  void removeDependent(Element element) {
    _live.remove(element);
    super.removeDependent(element);
  }

  @override
  void mount(Element? parent, Object? slot) {
    // super.mount reconciles the child subtree first: descendants that watch
    // this type register live against THIS element (it is mounted before they
    // build); only then are the scope's parked dependents notified.
    (component as _ProviderInherited<T>).owner?._projection = this;
    super.mount(parent, slot);
    final registry = _registry =
        getInheritedValueOfExactType<AvailabilityRegistry?>();
    registry?.providerMounted(T);
  }

  @override
  void deactivate() {
    // Collected BEFORE the subtree is deactivated, while the live dependents
    // are still registered: each one releases its dependency as it leaves
    // the tree. Nothing is announced yet. A GlobalKey may take this element,
    // or a dependent, to another place before the flush ends, and the tree
    // re-resolves what it moves.
    _departed = List.of(_live);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _departed = null;
    // Taken by a GlobalKey, with the subtree: the scope above the new place
    // may be another one.
    final registry = _registry =
        getInheritedValueOfExactType<AvailabilityRegistry?>();
    registry?.providerMounted(T);
  }

  @override
  void unmount() {
    final owner = (component as _ProviderInherited<T>).owner;
    final departed = _departed;
    _departed = null;
    if (departed != null) {
      // A dependent that is back in the tree was re-resolved when it was
      // activated, and is not told twice.
      _registry?.providerUnmounted(T, [
        for (final dependent in departed)
          if (!dependent.active) dependent,
      ]);
    }
    _registry = null;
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

// --- ProviderScope internals ------------------------------------------------

final class _ProviderScopeState extends SingleChildState<ProviderScope> {
  /// The pending-dependents-by-type map — the scope's WHOLE state. Owned by
  /// the state so it survives reconcile; shared with providers and watchers
  /// as a scope-lifetime-stable inherited value (identity-equal across
  /// rebuilds, so InheritedComponent.updateShouldNotify never fires for it).
  final AvailabilityRegistry _registry = AvailabilityRegistry();

  @override
  void didChangeDependencies() {
    // The binding delivers what the registry announces, when there is one.
    _registry._binding = TreeBinding.maybeOf(context);
  }

  @override
  Component buildWithChild(BuildContext context, Component child) =>
      _RegistryComponent(value: _registry, child: child);
}

/// Registered under the nullable spelling, like every provider-layer value,
/// so `read<AvailabilityRegistry>()` resolves it.
final class _RegistryComponent
    extends InheritedComponent<AvailabilityRegistry?> {
  const _RegistryComponent({required super.value, required super.child});

  @override
  InheritedElement<AvailabilityRegistry?> createElement() =>
      _RegistryElement(this);
}

/// The registry's element: the substrate's addDependent path doubles as the
/// pending-registration chokepoint. A watcher that misses depends on THIS
/// element (see [ProviderBuildContext.watch]); the interception below files it
/// under the missed type, and the substrate calls [removeDependent] when the
/// watcher leaves the tree, auto-releasing the parked registration.
final class _RegistryElement extends InheritedElement<AvailabilityRegistry?> {
  _RegistryElement(_RegistryComponent super.component);

  @override
  void addDependent(Element element, {Object? aspect}) {
    // Forward first so a rejected aspect cannot park a pending registration
    // without a corresponding dependency edge in the substrate.
    super.addDependent(element, aspect: aspect);
    final registry = value!;
    final type = registry._registering;
    if (type != null) registry._addPending(type, element);
  }

  @override
  void removeDependent(Element element) {
    value!._dropPending(element);
    super.removeDependent(element);
  }
}

/// The pending-dependents-by-type map ([ProviderScope]'s only possession).
///
/// Public ONLY as a test seam (`@visibleForTesting`): the unmount-side
/// notification has no observable end-to-end effect (every dependent it is
/// sent for has been unmounted with the provider), so its receive-side
/// contract behavior is pinned by direct unit tests against this class, and
/// the provider element's transmit side through [debugNotifying]. Production
/// code composes [ProviderScope] and never names the registry.
///
/// **Release semantics.** A parked registration (per element, per type,
/// idempotent) is released by exactly three events:
///
/// 1. **Drain** — a [Provider] mount of the type removes the WHOLE bucket
///    ([providerMounted]); recipients that still miss re-file through their
///    own rebuild's watch miss.
/// 2. **Delivery consumes** — any notification delivered to a element first
///    drops ALL of that element's parked registrations (every type): the
///    rebuild the ping triggers re-files the element's CURRENT interests, so a
///    type the element stopped watching does not linger past its next
///    notification.
/// 3. **Leaving the tree** — the substrate's own dependency release
///    ([_RegistryElement.removeDependent], riding the registry-element edge the
///    watch miss registered) drops the element from every bucket when it is
///    deactivated. One that a `GlobalKey` puts back rebuilds and files again.
///
/// A mounted element that rebuilds WITHOUT issuing any watch keeps its prior
/// registrations until the next of these events — there is no substrate hook
/// on a hook-free rebuild — which is bounded (at most one entry per type, all
/// for live elements) and self-corrects at the element's next ping or unmount.
@visibleForTesting
final class AvailabilityRegistry {
  final Map<Type, Set<Element>> _pending = {};

  /// Branches queued for a deferred [Element.dependencyChanged] — provider
  /// (un)mount announcements land here mid-flush and are delivered after the
  /// in-progress pass has drained. Delivering
  /// synchronously would re-dirty a element the current flush pass already
  /// built, which the substrate forbids (`BuildOwner.scheduleRebuildFor`).
  final Set<Element> _notifying = {};
  bool _deliveryScheduled = false;

  // The binding of the scope's tree, or null on a bare owner.
  TreeBinding? _binding;

  /// Set by [ProviderBuildContext.watch] around its registry-dependency call so
  /// [_RegistryElement.addDependent] knows which missed type to file the
  /// dependent under (the capability handle deliberately never exposes its
  /// element; the substrate's own dependency path is the one place the element
  /// surfaces).
  Type? _registering;

  /// Parks [context]'s element under [K] — the nullable spelling `X?` the
  /// watch verb passes, matching the key every provider announces under —
  /// by depending on the registry element with [_registering] set.
  void _park<K>(BuildContext context) {
    _registering = K;
    try {
      context.dependOnInheritedValueOfExactType<AvailabilityRegistry?>();
    } finally {
      _registering = null;
    }
  }

  void _addPending(Type type, Element dependent) =>
      (_pending[type] ??= {}).add(dependent);

  /// Drops [dependent] from EVERY bucket — the shared release chokepoint for
  /// rules 2 (delivery consumes) and 3 (unmount, via
  /// [_RegistryElement.removeDependent]) of the release semantics.
  void _dropPending(Element dependent) {
    for (final waiting in _pending.values) {
      waiting.remove(dependent);
    }
  }

  /// Queues [dependents] for notification and schedules one delivery: with
  /// the tree's [TreeBinding] when there is one, which delivers when the
  /// build step that is running is over, and in a microtask otherwise.
  /// Delivery guards on [Element.mounted]: a element that unmounted between
  /// announcement and delivery is skipped, not retained.
  void _notifyDeferred(Iterable<Element> dependents) {
    _notifying.addAll(dependents);
    if (_deliveryScheduled || _notifying.isEmpty) return;
    _deliveryScheduled = true;
    final binding = _binding;
    if (binding != null) {
      binding.deferMark(_deliver);
    } else {
      scheduleMicrotask(_deliver);
    }
  }

  void _deliver() {
    // Reset FIRST — fail-closed: even if a dependent throws below, a later
    // announcement schedules a fresh delivery instead of wedging behind a
    // stuck flag.
    _deliveryScheduled = false;
    final batch = List.of(_notifying);
    _notifying.clear();
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final dependent in batch) {
      // Delivery CONSUMES the recipient's parked registrations (all types,
      // release semantics rule 2): the rebuild this ping triggers re-files
      // the element's current interests through its own watch misses, so a
      // stale interest cannot outlive the element's next notification.
      _dropPending(dependent);
      if (!dependent.mounted) continue;
      try {
        dependent.dependencyChanged();
      } catch (error, stackTrace) {
        // Exception-isolate the batch: one throwing dependent must not
        // swallow the remaining notifications. The first failure is
        // rethrown after the batch drains, so it still reaches the zone's
        // error handler — isolated, never silenced.
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }

  /// A [Provider] mounted under [type] — always the nullable spelling `X?` of
  /// its provided type, the one bucket its watchers park in: drain its pending dependents and notify
  /// each through [Element.dependencyChanged] — mark-needs-rebuild through the
  /// owner, DEFERRED past the flush pass the mount happened in. A notified
  /// dependent rebuilds in the owner's next flush; one that now resolves the
  /// value registers live with the provider's element (the migration), one
  /// that still misses re-registers pending on its own rebuild.
  void providerMounted(Type type) {
    final waiting = _pending.remove(type);
    if (waiting == null) return;
    _notifyDeferred(waiting);
  }

  /// A [Provider] of [type] unmounted: its [dependents] are notified
  /// (deferred, like the mount side). They are deliberately NOT re-parked
  /// here: a dependent that unmounted with the provider's subtree must not be
  /// retained by the registry, and a surviving one re-registers pending
  /// through its own rebuild's watch miss, which rides the
  /// [_RegistryElement] dependency path that IS released when it leaves the
  /// tree.
  void providerUnmounted(Type type, Iterable<Element> dependents) {
    _notifyDeferred(dependents);
  }

  /// The pending dependents parked under [type] — a read-only test probe
  /// (leak regressions assert no unmounted element is ever retained here).
  @visibleForTesting
  ///
  /// `watch<T>()` and `watch<T?>()` misses park in ONE bucket, keyed by the
  /// nullable spelling `T?`, so either spelling of [T] reads the same set.
  Set<Element> debugPendingOf<T>() => _pendingOf<T?>();

  Set<Element> _pendingOf<K>() =>
      Set.unmodifiable(_pending[K] ?? const <Element>{});

  /// The elements queued for the next delivery microtask — a read-only test
  /// probe. Pins the TRANSMIT side of the unmount announcement end-to-end:
  /// the provider element's mirrored live-dependent set has no other
  /// observable outlet (every recipient is down before delivery), so tests
  /// read the queue between the announcing flush and the delivery microtask.
  @visibleForTesting
  Set<Element> get debugNotifying => Set.unmodifiable(_notifying);
}
