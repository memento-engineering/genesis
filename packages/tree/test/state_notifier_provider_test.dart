// The behaviour of StateNotifierProvider: what it provides, when a change is
// delivered, who disposes the notifier, and how it composes. Importing only
// genesis_tree is part of the test: `Counter` below is declared without a
// direct import of state_notifier.
import 'dart:io';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';

/// The fake notifier: counts its disposals and can write to a shared event
/// list.
final class Counter extends StateNotifier<int> {
  Counter([super.initial = 0, this.events]);

  final List<String>? events;
  int disposals = 0;

  void set(int value) => state = value;

  @override
  void dispose() {
    disposals++;
    events?.add('dispose notifier');
    super.dispose();
  }
}

/// Never a [StateError], so no guard of the tree can stand in for it.
final class _Boom implements Exception {
  const _Boom();
}

final class _Leaf extends Component {
  const _Leaf();

  @override
  Element createElement() => _LeafElement(this);
}

final class _LeafElement extends Element {
  _LeafElement(_Leaf super.component);
}

/// Records what [lookup] returns on every build.
final class _Probe extends StatelessComponent {
  const _Probe(this.lookup, this.values);

  final Object? Function(BuildContext context) lookup;
  final List<Object?> values;

  @override
  Component build(BuildContext context) {
    values.add(lookup(context));
    return const _Leaf();
  }
}

/// Runs [onInit] in `initState` and records its own disposal.
final class _Tracked extends StatefulComponent {
  const _Tracked({this.onInit, this.events, this.child = const _Leaf()});

  final void Function(BuildContext context)? onInit;
  final List<String>? events;
  final Component child;

  @override
  State<_Tracked> createState() => _TrackedState();
}

final class _TrackedState extends State<_Tracked> {
  @override
  void initState() => component.onInit?.call(context);

  @override
  Component build(BuildContext context) => component.child;

  @override
  void dispose() => component.events?.add('dispose state');
}

final class _Throws extends StatelessComponent {
  const _Throws();

  @override
  Component build(BuildContext context) => throw const _Boom();
}

final class _Slots extends MultiChildComponent {
  const _Slots(List<Component> children) : super(children: children);
}

/// A host whose description a test can swap.
final class _Host extends StatefulComponent {
  const _Host(this.state);

  final _HostState state;

  @override
  State<_Host> createState() => state;
}

final class _HostState extends State<_Host> {
  _HostState(this._description);

  Component _description;

  void swap(Component description) =>
      setState(() => _description = description);

  @override
  Component build(BuildContext context) => _description;
}

/// Drains the microtask queue, and with it the delivery of a state change.
Future<void> _pump() => Future<void>.delayed(Duration.zero);

int _watchInt(BuildContext context) => context.watch<int>();
int? _watchIntOrNull(BuildContext context) => context.watch<int?>();
Counter _watchCounter(BuildContext context) => context.watch<Counter>();

BuildOwner _owner() {
  final owner = BuildOwner();
  addTearDown(owner.dispose);
  return owner;
}

void main() {
  group('what it provides', () {
    test('watch<int> returns the state and read<Counter> returns the created '
        'notifier', () {
      final counter = Counter(7);
      final states = <Object?>[];
      final notifiers = <Object?>[];
      _owner().mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: _Slots([
            _Probe(_watchInt, states),
            _Probe((context) => context.read<Counter>(), notifiers),
          ]),
        ),
      );
      expect(states, [7]);
      expect(notifiers, [same(counter)]);
    });

    test('as a link of a Nest it provides to the child of the nest', () async {
      final counter = Counter(3);
      final states = <Object?>[];
      final owner = _owner();
      owner.mountRoot(
        Nest(
          children: [
            StateNotifierProvider<Counter, int>(create: (_) => counter),
          ],
          child: _Probe(_watchInt, states),
        ),
      );
      expect(states, [3]);

      counter.set(4);
      await _pump();
      owner.flush();
      expect(states, [3, 4]);
    });
  });

  group('delivery', () {
    test('a change rebuilds the watcher of the state and not the watcher of '
        'the notifier', () async {
      final counter = Counter();
      final states = <Object?>[];
      final notifiers = <Object?>[];
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: _Slots([
            _Probe(_watchInt, states),
            _Probe(_watchCounter, notifiers),
          ]),
        ),
      );

      counter.set(1);
      await _pump();
      owner.flush();
      expect(states, [0, 1]);
      expect(notifiers, hasLength(1));
    });

    test('a change made in the initState of a descendant during a flush '
        'arrives in a later flush', () async {
      final states = <Object?>[];
      final host = _HostState(const _Leaf());
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => Counter(),
          child: _Slots([_Probe(_watchInt, states), _Host(host)]),
        ),
      );

      host.swap(_Tracked(onInit: (context) => context.read<Counter>().set(5)));
      owner.flush();
      expect(states, [0]);

      await _pump();
      owner.flush();
      expect(states, [0, 5]);
    });

    test('three changes before the delivery arrive as one rebuild with the '
        'last state', () async {
      final counter = Counter();
      final states = <Object?>[];
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: _Probe(_watchInt, states),
        ),
      );

      counter
        ..set(1)
        ..set(2)
        ..set(3);
      expect(owner.flush(), isEmpty);

      await _pump();
      owner.flush();
      expect(states, [0, 3]);
    });

    test('a delivery after the provider unmounted does nothing', () async {
      final counter = Counter();
      final states = <Object?>[];
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>.value(
          value: counter,
          child: _Probe(_watchInt, states),
        ),
      );

      counter.set(1);
      owner.unmountRoot();
      await _pump();
      expect(owner.flush(), isEmpty);
      expect(states, [0]);
    });
  });

  group('replacing the notifier of a .value provider', () {
    test('provides the new notifier and its state, and stops listening to the '
        'old one', () async {
      final first = Counter(1);
      final second = Counter(2);
      final states = <Object?>[];
      final notifiers = <Object?>[];
      final child = _Slots([
        _Probe(_watchInt, states),
        _Probe(_watchCounter, notifiers),
      ]);
      final host = _HostState(
        StateNotifierProvider<Counter, int>.value(value: first, child: child),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));
      expect(first.hasListeners, isTrue);

      host.swap(
        StateNotifierProvider<Counter, int>.value(value: second, child: child),
      );
      owner.flush();
      expect(states, [1, 2]);
      expect(notifiers, [same(first), same(second)]);
      expect(first.hasListeners, isFalse);
      expect(second.hasListeners, isTrue);

      second.set(3);
      await _pump();
      owner.flush();
      expect(states, [1, 2, 3]);
    });

    test('drops a pending state of the old notifier', () async {
      final first = Counter(1);
      final second = Counter(2);
      final states = <Object?>[];
      final child = _Probe(_watchInt, states);
      final host = _HostState(
        StateNotifierProvider<Counter, int>.value(value: first, child: child),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));

      first.set(99);
      host.swap(
        StateNotifierProvider<Counter, int>.value(value: second, child: child),
      );
      owner.flush();
      expect(states, [1, 2]);

      await _pump();
      owner.flush();
      expect(states, [1, 2]);
    });

    test('delivers a change of the new notifier from the microtask the old '
        'one scheduled', () async {
      final first = Counter(1);
      final second = Counter(2);
      final states = <Object?>[];
      final child = _Probe(_watchInt, states);
      final host = _HostState(
        StateNotifierProvider<Counter, int>.value(value: first, child: child),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));

      first.set(99);
      host.swap(
        StateNotifierProvider<Counter, int>.value(value: second, child: child),
      );
      owner.flush();
      second.set(3);
      await _pump();
      owner.flush();
      expect(states, [1, 2, 3]);
    });
  });

  group('ownership', () {
    test('a created notifier is disposed once, after the states beneath '
        'it', () {
      final events = <String>[];
      final counter = Counter(0, events);
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: _Tracked(
            events: events,
            child: _Tracked(events: events),
          ),
        ),
      );

      owner.unmountRoot();
      expect(events, ['dispose state', 'dispose state', 'dispose notifier']);
      expect(counter.disposals, 1);
    });

    test('a notifier given to .value is not disposed and has no listener '
        'left', () {
      final counter = Counter();
      addTearDown(counter.dispose);
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>.value(
          value: counter,
          child: const _Leaf(),
        ),
      );
      expect(counter.hasListeners, isTrue);

      owner.unmountRoot();
      expect(counter.disposals, 0);
      expect(counter.hasListeners, isFalse);
    });

    test('create runs once per mount and not on an update', () {
      var creates = 0;
      final states = <Object?>[];
      // A new component and a new child each time, so that an update reaches
      // the provider and the probe.
      StateNotifierProvider<Counter, int> describe() =>
          StateNotifierProvider<Counter, int>(
            create: (_) => Counter(++creates),
            child: _Probe(_watchInt, states),
          );
      final host = _HostState(describe());
      final owner = _owner();
      owner.mountRoot(_Host(host));

      host.swap(describe());
      owner.flush();
      expect(creates, 1);
      expect(states, [1, 1]);

      host.swap(const _Leaf());
      owner.flush();
      host.swap(describe());
      owner.flush();
      expect(creates, 2);
      expect(states, [1, 1, 2]);
    });
  });

  group('a mount that fails', () {
    test('a create that throws is held by the provider, and costs nothing '
        'beside it', () {
      final events = <String>[];
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      final root =
          owner.mountRoot(
                _Slots([
                  _Tracked(events: events),
                  StateNotifierProvider<Counter, int>(
                    create: (_) => throw const _Boom(),
                    child: const _Leaf(),
                  ),
                ]),
              )
              as MultiChildElement;
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      expect(events, isEmpty);
      final provider = root.children.last as BuildableElement;
      expect(provider.child!.component, isA<ErrorComponent>());
    });

    test('a build that throws beneath the provider leaves the created '
        'notifier, which goes once with the tree', () {
      final counter = Counter();
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: const _Throws(),
        ),
      );
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      expect(counter.disposals, 0);
      owner.unmountRoot();
      expect(counter.disposals, 1);
    });

    test('a failed mountRoot disposes the created notifier once', () {
      final counter = Counter();
      final owner = _owner();
      expect(
        () => owner.mountRoot(
          _Slots([
            StateNotifierProvider<Counter, int>(
              create: (_) => counter,
              child: const _Leaf(),
            ),
            _Tracked(onInit: (_) => throw const _Boom()),
          ]),
        ),
        throwsA(isA<_Boom>()),
      );
      expect(counter.disposals, 1);
      expect(owner.mountRoot(const _Leaf()).mounted, isTrue);
    });
  });

  group('a provider put above a watcher', () {
    test('a provider put above a watcher remounts it, and it reads the state '
        'on its first build', () {
      final states = <Object?>[];
      final events = <String>[];
      final watcher = _Tracked(
        events: events,
        child: _Probe(_watchIntOrNull, states),
      );
      final host = _HostState(watcher);
      final owner = _owner();
      owner.mountRoot(_Host(host));
      expect(states, [null]);

      host.swap(
        StateNotifierProvider<Counter, int>(
          create: (_) => Counter(8),
          child: watcher,
        ),
      );
      owner.flush();
      expect(events, ['dispose state']);
      expect(states, [null, 8]);
    });
  });

  test('the library exports exactly four names of state_notifier', () {
    final source = File('lib/genesis_tree.dart').readAsStringSync();
    final shown = RegExp(
      r"export 'package:state_notifier/state_notifier\.dart'\s+show([^;]*);",
    ).firstMatch(source);
    expect(shown, isNotNull);
    expect(shown!.group(1)!.split(',').map((name) => name.trim()), [
      'ErrorListener',
      'RemoveListener',
      'StateNotifier',
      'StateNotifierListenerError',
    ]);
  });
}
