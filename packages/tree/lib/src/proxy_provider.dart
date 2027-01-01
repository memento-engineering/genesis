import 'package:genesis_tree/genesis_tree.dart';

import 'inherited_provider.dart' show runInInitStatePhase;

/// Derives an [R] from one ambient [T] and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder<T, R> =
    R Function(BuildContext context, T value, R? previous);

/// Derives an [R] from two ambient values and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder2<T1, T2, R> =
    R Function(BuildContext context, T1 value1, T2 value2, R? previous);

/// Derives an [R] from three ambient values and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder3<T1, T2, T3, R> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      R? previous,
    );

/// Derives an [R] from four ambient values and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder4<T1, T2, T3, T4, R> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      T4 value4,
      R? previous,
    );

/// Derives an [R] from five ambient values and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder5<T1, T2, T3, T4, T5, R> =
    R Function(
      BuildContext context,
      T1 value1,
      T2 value2,
      T3 value3,
      T4 value4,
      T5 value5,
      R? previous,
    );

/// Derives an [R] from six ambient values and the previous [R], which is
/// null when there is none.
typedef ProxyProviderBuilder6<T1, T2, T3, T4, T5, T6, R> =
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

/// Provides an [R] that [update] makes and replaces, with no declared input.
///
/// Use it for a value that depends on what the tree provides and that may
/// come and go. Here a service exists while the configuration enables it:
///
/// ```dart
/// ProxyProvider0<SomeService?>(
///   update: (context, previous) =>
///       context.watch<Config>().enabled ? previous ?? SomeService() : null,
///   dispose: (service) => service?.dispose(),
/// )
/// ```
///
/// [update] may call `watch` on its context. It runs at mount, after a value
/// it watched has changed, after the provider was given a new configuration,
/// and after a [GlobalKey] has moved a provider that had watched something. It
/// runs once in such a rebuild and in no other. One that threw runs again at
/// the next rebuild.
///
/// Null from a nullable [R] is no value: the provider stays mounted, whoever
/// watches the value reads null, and the value held before is disposed when
/// the flush has ended. The optional `create` runs once, at mount, and what it
/// returns is given to the first [update] as the previous value. Values are
/// announced and disposed as [ProxyProvider] describes.
final class ProxyProvider0<R> extends InheritedProvider<R> {
  /// Creates a proxy provider with no declared input.
  const ProxyProvider0({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Returns the [R] to provide from now on, given the one provided until now,
  /// or null when there is none.
  final R Function(BuildContext context, R? value) update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider0<R>> createState() =>
      _ProxyState0<R>();
}

final class _ProxyState0<R> extends _ProxyState<R, ProxyProvider0<R>> {
  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() => true;

  @override
  R _runUpdate(R? previous) => component.update(context, previous);
}

/// Provides an [R] derived from an ambient [T].
///
/// What is said here holds for [ProxyProvider2] to [ProxyProvider6] too, for
/// each of their inputs.
///
/// **Inputs.** The proxy watches its input. Whether it needs one follows from
/// the type argument. A non-nullable [T] is required: while none is in scope,
/// or the nearest provider holds none, [update] is not called and the proxy
/// holds no value. A nullable [T] is optional: an absent one is passed to
/// [update] as null.
///
/// **Without a value.** The proxy stays mounted, and so does everything
/// beneath it. It hides an outer provider of the same type meanwhile,
/// `watch<R?>()` beneath it returns null, and whoever watches the value is
/// rebuilt when it comes and when it goes. With a nullable [R], null from
/// [update] means no value as well.
///
/// **When [update] runs.** At mount, after a watched value has changed, after
/// the proxy was given a new configuration, and after a [GlobalKey] has moved
/// it. It runs once in such a rebuild, also when several of these come
/// together, and in no other. One that threw runs again at the next rebuild.
///
/// **The previous value.** [update] receives the value it returned last. The
/// first one receives what the optional `create` returned, which seeds it and
/// is not provided itself. When a held value was lost together with a required
/// input, `create` runs again once the input is back, and [update] receives
/// what it returned. Without a `create` it receives null in both cases.
/// `create` cannot `watch`: use `read` there.
///
/// **When values are disposed.** The proxy owns every value that `create` and
/// [update] return, and gives each to the `dispose` callback of the
/// configuration it was mounted with. A value that was replaced, or that went
/// absent, is disposed when the flush has ended, after the states that the
/// flush dropped: a descendant that kept it can still call it from
/// `didChangeDependencies` and from `dispose`. The last one is disposed after
/// the subtree is unmounted. Either disposal waits while something that a
/// [GlobalKey] moved away may still call the value. A created value that the
/// first [update] did not return is disposed at once. An [update] that returns
/// the identical value rebuilds nobody and disposes nothing; any other value
/// rebuilds everyone who watches, also an equal one. The callback is never
/// given null.
///
/// There is deliberately no `.value` form: adoption remains [Provider.value].
final class ProxyProvider<T, R> extends InheritedProvider<R> {
  /// Creates a one-input proxy provider.
  const ProxyProvider({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from [T] and the previous [R], which is null when
  /// there is none.
  final ProxyProviderBuilder<T, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider<T, R>> createState() =>
      _ProxyState1<T, R>();
}

final class _ProxyState1<T, R> extends _ProxyState<R, ProxyProvider<T, R>> {
  T? _value;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value = context.watch<T?>();
    return _value != null || null is T;
  }

  @override
  R _runUpdate(R? previous) => component.update(context, _value as T, previous);
}

/// Provides an [R] derived from two ambient values, by the rules of
/// [ProxyProvider].
final class ProxyProvider2<T1, T2, R> extends InheritedProvider<R> {
  /// Creates a two-input proxy provider.
  const ProxyProvider2({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from both inputs and the previous [R], which is
  /// null when there is none.
  final ProxyProviderBuilder2<T1, T2, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider2<T1, T2, R>> createState() =>
      _ProxyState2<T1, T2, R>();
}

final class _ProxyState2<T1, T2, R>
    extends _ProxyState<R, ProxyProvider2<T1, T2, R>> {
  T1? _value1;
  T2? _value2;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value1 = context.watch<T1?>();
    _value2 = context.watch<T2?>();
    return (_value1 != null || null is T1) && (_value2 != null || null is T2);
  }

  @override
  R _runUpdate(R? previous) =>
      component.update(context, _value1 as T1, _value2 as T2, previous);
}

/// Provides an [R] derived from three ambient values, by the rules of
/// [ProxyProvider].
final class ProxyProvider3<T1, T2, T3, R> extends InheritedProvider<R> {
  /// Creates a three-input proxy provider.
  const ProxyProvider3({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from all three inputs and the previous [R], which is
  /// null when there is none.
  final ProxyProviderBuilder3<T1, T2, T3, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider3<T1, T2, T3, R>> createState() =>
      _ProxyState3<T1, T2, T3, R>();
}

final class _ProxyState3<T1, T2, T3, R>
    extends _ProxyState<R, ProxyProvider3<T1, T2, T3, R>> {
  T1? _value1;
  T2? _value2;
  T3? _value3;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value1 = context.watch<T1?>();
    _value2 = context.watch<T2?>();
    _value3 = context.watch<T3?>();
    return (_value1 != null || null is T1) &&
        (_value2 != null || null is T2) &&
        (_value3 != null || null is T3);
  }

  @override
  R _runUpdate(R? previous) => component.update(
    context,
    _value1 as T1,
    _value2 as T2,
    _value3 as T3,
    previous,
  );
}

/// Provides an [R] derived from four ambient values, by the rules of
/// [ProxyProvider].
final class ProxyProvider4<T1, T2, T3, T4, R> extends InheritedProvider<R> {
  /// Creates a four-input proxy provider.
  const ProxyProvider4({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from all four inputs and the previous [R], which is
  /// null when there is none.
  final ProxyProviderBuilder4<T1, T2, T3, T4, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider4<T1, T2, T3, T4, R>> createState() =>
      _ProxyState4<T1, T2, T3, T4, R>();
}

final class _ProxyState4<T1, T2, T3, T4, R>
    extends _ProxyState<R, ProxyProvider4<T1, T2, T3, T4, R>> {
  T1? _value1;
  T2? _value2;
  T3? _value3;
  T4? _value4;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value1 = context.watch<T1?>();
    _value2 = context.watch<T2?>();
    _value3 = context.watch<T3?>();
    _value4 = context.watch<T4?>();
    return (_value1 != null || null is T1) &&
        (_value2 != null || null is T2) &&
        (_value3 != null || null is T3) &&
        (_value4 != null || null is T4);
  }

  @override
  R _runUpdate(R? previous) => component.update(
    context,
    _value1 as T1,
    _value2 as T2,
    _value3 as T3,
    _value4 as T4,
    previous,
  );
}

/// Provides an [R] derived from five ambient values, by the rules of
/// [ProxyProvider].
final class ProxyProvider5<T1, T2, T3, T4, T5, R> extends InheritedProvider<R> {
  /// Creates a five-input proxy provider.
  const ProxyProvider5({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from all five inputs and the previous [R], which is
  /// null when there is none.
  final ProxyProviderBuilder5<T1, T2, T3, T4, T5, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider5<T1, T2, T3, T4, T5, R>>
  createState() => _ProxyState5<T1, T2, T3, T4, T5, R>();
}

final class _ProxyState5<T1, T2, T3, T4, T5, R>
    extends _ProxyState<R, ProxyProvider5<T1, T2, T3, T4, T5, R>> {
  T1? _value1;
  T2? _value2;
  T3? _value3;
  T4? _value4;
  T5? _value5;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value1 = context.watch<T1?>();
    _value2 = context.watch<T2?>();
    _value3 = context.watch<T3?>();
    _value4 = context.watch<T4?>();
    _value5 = context.watch<T5?>();
    return (_value1 != null || null is T1) &&
        (_value2 != null || null is T2) &&
        (_value3 != null || null is T3) &&
        (_value4 != null || null is T4) &&
        (_value5 != null || null is T5);
  }

  @override
  R _runUpdate(R? previous) => component.update(
    context,
    _value1 as T1,
    _value2 as T2,
    _value3 as T3,
    _value4 as T4,
    _value5 as T5,
    previous,
  );
}

/// Provides an [R] derived from six ambient values, by the rules of
/// [ProxyProvider].
final class ProxyProvider6<T1, T2, T3, T4, T5, T6, R>
    extends InheritedProvider<R> {
  /// Creates a six-input proxy provider.
  const ProxyProvider6({
    ProviderCreate<R>? create,
    required this.update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  }) : _create = create,
       _dispose = dispose;

  /// Derives the next [R] from all six inputs and the previous [R], which is
  /// null when there is none.
  final ProxyProviderBuilder6<T1, T2, T3, T4, T5, T6, R> update;

  final ProviderCreate<R>? _create;
  final ProviderDispose<R>? _dispose;

  @override
  InheritedProviderState<R, ProxyProvider6<T1, T2, T3, T4, T5, T6, R>>
  createState() => _ProxyState6<T1, T2, T3, T4, T5, T6, R>();
}

final class _ProxyState6<T1, T2, T3, T4, T5, T6, R>
    extends _ProxyState<R, ProxyProvider6<T1, T2, T3, T4, T5, T6, R>> {
  T1? _value1;
  T2? _value2;
  T3? _value3;
  T4? _value4;
  T5? _value5;
  T6? _value6;

  @override
  ProviderCreate<R>? get _create => component._create;

  @override
  ProviderDispose<R>? get _configuredDispose => component._dispose;

  @override
  bool _watchInputs() {
    _value1 = context.watch<T1?>();
    _value2 = context.watch<T2?>();
    _value3 = context.watch<T3?>();
    _value4 = context.watch<T4?>();
    _value5 = context.watch<T5?>();
    _value6 = context.watch<T6?>();
    return (_value1 != null || null is T1) &&
        (_value2 != null || null is T2) &&
        (_value3 != null || null is T3) &&
        (_value4 != null || null is T4) &&
        (_value5 != null || null is T5) &&
        (_value6 != null || null is T6);
  }

  @override
  R _runUpdate(R? previous) => component.update(
    context,
    _value1 as T1,
    _value2 as T2,
    _value3 as T3,
    _value4 as T4,
    _value5 as T5,
    _value6 as T6,
    previous,
  );
}

/// The rules for `create`, `update` and `dispose` that every proxy shares. A
/// subclass adds its typed inputs and its typed call.
abstract class _ProxyState<R, P extends InheritedProvider<R>>
    extends InheritedProviderState<R, P> {
  /// The callbacks of the configuration the proxy has now.
  ProviderCreate<R>? get _create;
  ProviderDispose<R>? get _configuredDispose;

  /// Watches and stores every input. False when a required one is absent.
  ///
  /// Watches all of them before it checks any: an early return would leave the
  /// later ones without a dependency.
  bool _watchInputs();

  /// Calls `update` with the stored inputs and [previous].
  R _runUpdate(R? previous);

  /// The callback of the configuration the proxy was mounted with.
  ProviderDispose<R>? _dispose;

  /// What `create` returned, until an `update` has taken it. It is not
  /// provided. A created value and a provided one are never held together.
  R? _created;

  /// The values that were provided and are not disposed yet: the one held, and
  /// those whose disposal waits for the end of the flush.
  final Set<R> _provided = Set.identity();

  /// Whether a held value was lost with an input, so that `create` runs again
  /// before the next `update`.
  bool _createOwed = false;
  bool _updateOwed = true;
  bool _inputsPresent = false;

  @override
  void initState() {
    _dispose = _configuredDispose;
    _created = _create?.call(context);
  }

  @override
  void didUpdateComponent(P oldComponent) => _updateOwed = true;

  @override
  void didChangeDependencies() {
    _inputsPresent = _watchInputs();
    _updateOwed = true;
  }

  @override
  Component buildWithChild(BuildContext context, Component child) {
    if (_updateOwed) _runOwed();
    return child;
  }

  void _runOwed() {
    if (!_inputsPresent) {
      if (hasValue) {
        // Before the clear, which tells the dependents and may throw.
        _createOwed = true;
        clearValue();
      }
      _updateOwed = false;
      return;
    }
    // What is owed is noted as done after the callback has returned, so that
    // one that threw runs again at the next rebuild.
    if (_createOwed) {
      final create = _create;
      if (create != null) {
        _created = runInInitStatePhase(this, () => create(context));
      }
      _createOwed = false;
    }
    final created = _created;
    final next = _runUpdate(created ?? (hasValue ? value : null));
    _updateOwed = false;
    _created = null;
    if (next != null) _provided.add(next);
    try {
      setValue(next);
    } finally {
      if (created != null && !identical(created, next)) {
        _disposeCreated(created);
      }
    }
  }

  /// Disposes [created], which no `update` returned. Nobody has read it, so it
  /// does not wait for the flush.
  ///
  /// A `create` that ran again may have returned a value that was provided
  /// before and is not disposed yet. That one is left to the disposal that
  /// waits for it: a state may have kept it.
  void _disposeCreated(R created) {
    if (!_provided.contains(created)) disposeValue(created);
  }

  /// Always true: the previous value is about to be disposed, so everyone who
  /// kept it is told.
  @override
  bool updateShouldNotify(R previous, R current) => true;

  /// True for what `create` returned and no `update` has taken. The flush that
  /// dropped the states which might have kept it has ended, so from now on it
  /// is a created value that nobody has read.
  @override
  bool takesOverDisposalOf(R value) {
    if (!identical(value, _created)) return false;
    _provided.remove(value);
    return true;
  }

  @override
  void disposeValue(R value) {
    _provided.remove(value);
    _dispose?.call(value);
  }

  @override
  void dispose() {
    final created = _created;
    _created = null;
    if (created != null) _disposeCreated(created);
  }
}
