/// EXPERIMENTAL: this API may change before 1.0; it freezes only after a
/// second consumer adopts it.
library;

import 'package:state_notifier/state_notifier.dart';

import 'binding.dart';
import 'build_context.dart';
import 'component.dart';
import 'inherited_provider.dart';
import 'provider.dart';
import 'single_child.dart';

/// Provides a [StateNotifier] and the value it holds to its subtree.
///
/// EXPERIMENTAL: this API may change before 1.0.
///
/// [Controller] is the notifier's type and [Value] is the type of the state it
/// holds. Descendants bind to either one:
///
/// - `context.watch<Value>()` returns the current state and rebuilds the
///   element when the state changes;
/// - `context.read<Controller>()` returns the notifier, to call its methods. An
///   element that watches only [Controller] does not rebuild when the state
///   changes.
///
/// ```dart
/// class Counter extends StateNotifier<int> {
///   Counter() : super(0);
///
///   void increment() => state++;
/// }
///
/// StateNotifierProvider<Counter, int>(
///   create: (context) => Counter(),
///   child: const CounterView(),
/// )
/// ```
///
/// Like [Provider], it wraps its own `child` or takes its place as a link of a
/// [Nest]. It is two elements in the tree: one provides the notifier, and one
/// directly beneath it provides the notifier's state.
///
/// **A state that may be null.** A null state is no value. Beneath a provider
/// whose [Value] is `int?` and whose state is null, `watch<int?>()` returns
/// null and `watch<int>()` throws a [StateError].
///
/// **Ownership.** The tree disposes a notifier that `create` returned, after
/// the whole subtree is unmounted. It never disposes a notifier given to
/// [StateNotifierProvider.value]; it only stops listening to it.
///
/// The kind of a provider is fixed while it is mounted: updating a created
/// provider to a [StateNotifierProvider.value] one, or back, throws a
/// [StateError], which the element above holds: the provider is dropped, a
/// notifier it created is disposed, and the next rebuild of that element
/// mounts it fresh. Change the type or the key to remount instead.
///
/// **A notifier that needs other values.** A notifier reaches what is provided
/// above it by mixing in [LocatorMixin]:
///
/// ```dart
/// class Chat extends StateNotifier<int> with LocatorMixin {
///   Chat() : super(0);
///
///   Room? _room;
///
///   @override
///   void update(Locator watch) {
///     final room = watch<Room>();
///     if (identical(room, _room)) return;
///     _room?.leave();
///     _room = room..join();
///   }
///
///   void send(String text) {
///     read<Outbox>().add(text);
///     state++;
///   }
///
///   @override
///   void dispose() {
///     _room?.leave();
///     super.dispose();
///   }
/// }
/// ```
///
/// The provider drives a notifier that `create` returned, in the order
/// `create`, `initState()`, `update(watch)`, before the subtree is built. A
/// state set in either call is what that build reads. `update` runs again when
/// something it watched has changed, and not when only the parent rebuilt.
///
/// - `read` returns the nearest value and registers nothing. Use it in the
///   notifier's methods and in its `initState()`.
/// - `watch`, which `update` is given, returns the nearest value and binds the
///   provider to it.
///
/// When no provider of the type is in scope, or the nearest one holds no
/// value, both throw a [DependencyNotFoundException] for a non-nullable type
/// argument and return null for a nullable one.
///
/// `read` throws a [StateError] inside `update`, and once the provider has left
/// the tree, so in the notifier's `dispose` too. A `watch` that is kept and
/// called after its `update` returned throws one as well. A notifier that must
/// call something at its disposal takes it with `watch` in `update`, keeps it,
/// replaces it when `update` runs again, and calls what it kept from `dispose`,
/// as `Chat` does with its room.
///
/// **Delivery.** A change of state waits, and nothing happens in the tree
/// inside the call that makes it, so a notifier may change while the tree is
/// building. The change is delivered shortly after. In a tree mounted by a
/// [TreeBinding], one made during the build step of a frame is delivered when
/// that step is over. Any other change is delivered from a microtask. Watchers
/// see the new state in the next flush after the delivery. A rebuild of the
/// provider that comes first takes the waiting change, so watchers may then
/// see it earlier, and inside a running flush. Several changes made before
/// that arrive as one, with the last state. A state equal to the last
/// delivered one rebuilds no watcher.
final class StateNotifierProvider<
  Controller extends StateNotifier<Value>,
  Value
>
    extends InheritedProvider<Controller> {
  /// Provides a notifier the tree creates and owns.
  ///
  /// [create] runs once per mount, and not again when the provider is updated.
  /// Lookups in it must not bind: use `context.read`. The notifier is disposed
  /// when the provider unmounts.
  ///
  /// [create] must return a notifier that nothing listens to. One that already
  /// has a listener is provided by something else and would be disposed twice,
  /// so it throws a [StateError], and the notifier is not disposed. Use
  /// [StateNotifierProvider.value] for a notifier that something else owns.
  ///
  /// A notifier that mixes in [LocatorMixin] is given its `read` after
  /// [create] returned, so a dependency mocked inside [create] with
  /// `debugMockDependency` is replaced. One mocked in the notifier's
  /// `initState()` or later stays.
  const StateNotifierProvider({
    required Controller Function(BuildContext context) create,
    super.child,
    super.key,
  }) : _adopts = false,
       _create = create,
       _value = null;

  /// Provides [value], a notifier that something else owns.
  ///
  /// The tree never disposes it. Updating the provider with another notifier
  /// provides that one and its state, and stops listening to the old one.
  ///
  /// It does not drive a notifier that mixes in [LocatorMixin]: the notifier
  /// gets no `read`, no `initState()` and no `update` from this provider.
  const StateNotifierProvider.value({
    required Controller value,
    super.child,
    super.key,
  }) : _adopts = true,
       _create = null,
       _value = value;

  // The kind of the provider, which is fixed while it is mounted.
  final bool _adopts;
  final Controller Function(BuildContext context)? _create;
  final Controller? _value;

  @override
  InheritedProviderState<Controller, StateNotifierProvider<Controller, Value>>
  createState() => _StateNotifierProviderState<Controller, Value>();
}

final class _StateNotifierProviderState<
  Controller extends StateNotifier<Value>,
  Value
>
    extends
        InheritedProviderState<
          Controller,
          StateNotifierProvider<Controller, Value>
        > {
  // Whether the tree disposes the notifier. Taken from the configuration the
  // provider was mounted with: an update to the other kind is refused after
  // the new configuration is in place, so the current one cannot be asked.
  bool _owns = false;

  // The created notifier, when it takes its dependencies from the tree.
  // Null for a notifier without the mixin and for every adopted one.
  LocatorMixin? _located;

  @override
  void initState() {
    if (component._adopts) {
      setValue(component._value!);
      return;
    }
    final created = component._create!(context);
    if (created.hasListeners) {
      throw StateError(
        'StateNotifierProvider<$Controller, $Value>: create returned a '
        'notifier that already has a listener, so something else provides '
        'it, and it would be disposed twice. Return a new notifier, or '
        'provide this one with StateNotifierProvider.value.',
      );
    }
    _owns = true;
    setValue(created);
    // Held by now, so a hook of the notifier that throws leaves it to the
    // unwind, which disposes it.
    final Object notifier = created;
    if (notifier is! LocatorMixin) return;
    _located = notifier;
    notifier.read = _read;
    // ignore: invalid_use_of_protected_member
    notifier.initState();
  }

  T _read<T>() => _locate<T>(listen: false);

  T _locate<T>({required bool listen}) {
    final value = Provider.of<T?>(context, listen: listen);
    if (value == null && null is! T) throw DependencyNotFoundException<T>();
    return value as T;
  }

  @override
  void didChangeDependencies() {
    final notifier = _located;
    if (notifier == null) return;
    var updating = true;
    T watch<T>() {
      if (!updating) {
        throw StateError(
          'watch<$T>() called after the update it was given to returned. '
          'Call it inside update, and keep what it returned.',
        );
      }
      return _locate<T>(listen: true);
    }

    // ignore: invalid_use_of_protected_member
    final locator = notifier.read;
    notifier.read = <T>() => throw StateError(
      'read<$T>() called inside update. Use the watch that update is given.',
    );
    try {
      // ignore: invalid_use_of_protected_member
      notifier.update(watch);
    } finally {
      updating = false;
      notifier.read = locator;
    }
  }

  @override
  void didUpdateComponent(
    StateNotifierProvider<Controller, Value> oldComponent,
  ) {
    final adopts = component._adopts;
    if (adopts != oldComponent._adopts) {
      final (from, into) = adopts
          ? ('create:', '.value')
          : ('.value', 'create:');
      throw StateError(
        'StateNotifierProvider<$Controller, $Value> reconciled from $from '
        'into $into: the provider kind is fixed for the life of a mounted '
        'element. Change the type or key to remount instead.',
      );
    }
    if (adopts) setValue(component._value!);
  }

  // A new component each time: an identical one would be skipped, and the
  // provider beneath would not rebuild.
  @override
  Component buildWithChild(BuildContext context, Component child) =>
      _NotifierStateProvider<Value>(notifier: value, child: child);

  @override
  void disposeValue(Controller value) {
    if (_owns) value.dispose();
  }
}

/// Listens to [notifier] and provides its state.
final class _NotifierStateProvider<Value> extends InheritedProvider<Value> {
  const _NotifierStateProvider({required this.notifier, super.child});

  final StateNotifier<Value> notifier;

  @override
  InheritedProviderState<Value, _NotifierStateProvider<Value>> createState() =>
      _NotifierStateProviderState<Value>();
}

final class _NotifierStateProviderState<Value>
    extends InheritedProviderState<Value, _NotifierStateProvider<Value>> {
  // The notifier listened to, or null while there is none.
  StateNotifier<Value>? _listened;
  RemoveListener? _removeListener;

  @override
  void initState() => _listen();

  @override
  void didUpdateComponent(_NotifierStateProvider<Value> oldComponent) {
    if (identical(component.notifier, _listened)) return;
    _stopListening();
    _listen();
  }

  // Takes the current state at once, because this runs in a hook. A later
  // state is heard outside the hooks and waits for its delivery.
  void _listen() {
    final notifier = component.notifier;
    _removeListener = notifier.addListener(setValue, fireImmediately: true);
    _listened = notifier;
  }

  void _stopListening() {
    _removeListener?.call();
    _removeListener = null;
    _listened = null;
  }

  @override
  void dispose() => _stopListening();
}
