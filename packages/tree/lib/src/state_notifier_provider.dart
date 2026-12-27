/// EXPERIMENTAL: this API may change before 1.0; it freezes only after a
/// second consumer adopts it.
library;

import 'dart:async';

import 'package:state_notifier/state_notifier.dart';

import 'binding.dart';
import 'build_context.dart';
import 'component.dart';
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
/// [Nest].
///
/// **Ownership.** The tree disposes a notifier that `create` returned, after
/// the whole subtree is unmounted. It never disposes a notifier given to
/// [StateNotifierProvider.value]; it only stops listening to it.
///
/// **Delivery.** A change of state is delivered to the tree later, never
/// inside the change itself, so a notifier may change while the tree is
/// building. In a tree mounted by a [TreeBinding], a change made during the
/// build step of a frame is delivered when that step is over, and watchers
/// build in the next frame. Any other change is delivered from a microtask,
/// and watchers see the new state in the owner's next flush after it.
/// Several changes made before the delivery arrive as one, with the last
/// state. A new state equal to the last delivered one rebuilds no watcher.
final class StateNotifierProvider<
  Controller extends StateNotifier<Value>,
  Value extends Object
>
    extends SingleChildStatelessComponent {
  /// Provides a notifier the tree creates and owns.
  ///
  /// [create] runs once per mount, and not again when the provider is updated.
  /// Lookups in it must not bind: use `context.read`. The notifier is disposed
  /// when the provider unmounts. Never pass a notifier that something else owns
  /// through [create]; use [StateNotifierProvider.value] for it.
  const StateNotifierProvider({
    required Controller Function(BuildContext context) create,
    super.child,
    super.key,
  }) : _create = create,
       _value = null;

  /// Provides [value], a notifier that something else owns.
  ///
  /// The tree never disposes it. Updating the provider with another notifier
  /// provides that one and its state, and stops listening to the old one.
  const StateNotifierProvider.value({
    required Controller value,
    super.child,
    super.key,
  }) : _value = value,
       _create = null;

  final Controller Function(BuildContext context)? _create;
  final Controller? _value;

  @override
  Component buildWithChild(BuildContext context, Component child) {
    final projection = _StateProjection<Controller, Value>(child: child);
    final create = _create;
    if (create == null) {
      return Provider<Controller>.value(value: _value!, child: projection);
    }
    return Provider<Controller>(
      create: create,
      dispose: (controller) => controller.dispose(),
      child: projection,
    );
  }
}

/// Listens to the [Controller] provided above it and provides its state.
final class _StateProjection<
  Controller extends StateNotifier<Value>,
  Value extends Object
>
    extends SingleChildStatefulComponent {
  const _StateProjection({super.child});

  @override
  SingleChildState<_StateProjection<Controller, Value>> createState() =>
      _StateProjectionState<Controller, Value>();
}

final class _StateProjectionState<
  Controller extends StateNotifier<Value>,
  Value extends Object
>
    extends SingleChildState<_StateProjection<Controller, Value>> {
  Controller? _controller;
  RemoveListener? _removeListener;

  /// The last delivered state, which is what the subtree reads.
  late Value _current;

  /// The last state [_controller] announced that is not delivered yet.
  Value? _pending;
  bool _deliveryScheduled = false;

  // The binding of this tree, or null on a bare owner.
  TreeBinding? _binding;

  @override
  void didChangeDependencies() {
    _binding = TreeBinding.maybeOf(context);
    final controller = context.watch<Controller>();
    if (identical(controller, _controller)) return;
    _removeListener?.call();
    // A pending state belongs to the controller that announced it.
    _pending = null;
    _controller = controller;
    var subscribing = true;
    _removeListener = controller.addListener((state) {
      if (subscribing) {
        _current = state;
      } else {
        _deferDelivery(state);
      }
    }, fireImmediately: true);
    subscribing = false;
  }

  /// Keeps [state] and schedules one delivery. Marking the element dirty here
  /// would break the flush when the change is made during another element's
  /// build.
  void _deferDelivery(Value state) {
    _pending = state;
    if (_deliveryScheduled) return;
    _deliveryScheduled = true;
    final binding = _binding;
    if (binding != null) {
      binding.deferMark(_deliver);
    } else {
      scheduleMicrotask(_deliver);
    }
  }

  void _deliver() {
    _deliveryScheduled = false;
    final pending = _pending;
    _pending = null;
    if (pending == null || !context.mounted) return;
    setState(() => _current = pending);
  }

  @override
  Component buildWithChild(BuildContext context, Component child) =>
      Provider<Value>.value(value: _current, child: child);

  @override
  void dispose() => _removeListener?.call();
}
