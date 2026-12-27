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
/// [StateError]. Change the type or the key to remount instead.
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
