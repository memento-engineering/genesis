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

/// A notifier whose state may be null.
final class Maybe extends StateNotifier<int?> {
  Maybe() : super(null);

  void set(int? value) => state = value;
}

/// What a notifier looks up. Two are equal only when they are one object.
final class _Config {
  _Config(this.name);

  final String name;
}

/// A notifier that takes its dependencies from the tree: counts the calls of
/// its hooks, can write them to a shared event list, and runs a callback in
/// each. [onDispose] runs before the notifier is marked as disposed.
final class _Locating extends StateNotifier<int> with LocatorMixin {
  _Locating({
    int initial = 0,
    this.events,
    this.onInit,
    this.onUpdate,
    this.onDispose,
  }) : super(initial);

  final List<String>? events;
  final void Function(_Locating notifier)? onInit;
  final void Function(_Locating notifier, Locator watch)? onUpdate;
  final void Function(_Locating notifier)? onDispose;
  int inits = 0;
  int updates = 0;
  int disposals = 0;

  T find<T>() => read<T>();

  void set(int value) => state = value;

  @override
  void initState() {
    inits++;
    events?.add('initState');
    onInit?.call(this);
  }

  @override
  void update(Locator watch) {
    updates++;
    events?.add('update');
    onUpdate?.call(this, watch);
  }

  @override
  void dispose() {
    disposals++;
    events?.add('dispose notifier');
    onDispose?.call(this);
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

/// Watches `int?`, and records the value and its own [State] on every build.
final class _KeptWatcher extends StatefulComponent {
  const _KeptWatcher(this.states, this.values);

  final List<State<_KeptWatcher>> states;
  final List<int?> values;

  @override
  State<_KeptWatcher> createState() => _KeptWatcherState();
}

final class _KeptWatcherState extends State<_KeptWatcher> {
  @override
  Component build(BuildContext context) {
    component.states.add(this);
    component.values.add(context.watch<int?>());
    return const _Leaf();
  }
}

/// Runs [onInit] in `initState` and [onDispose] in `dispose`, and records its
/// own disposal.
final class _Tracked extends StatefulComponent {
  const _Tracked({
    this.onInit,
    this.onDispose,
    this.events,
    this.child = const _Leaf(),
  });

  final void Function(BuildContext context)? onInit;
  final void Function()? onDispose;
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
  void dispose() {
    component.events?.add('dispose state');
    component.onDispose?.call();
  }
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

/// The state, or the [StateError] that the lookup threw.
Object? _watchIntOrError(BuildContext context) {
  try {
    return context.watch<int>();
  } on StateError catch (error) {
    return error;
  }
}

/// What [callback] throws, or null. For an error inside a disposal, which the
/// tree reports and does not rethrow.
Object? _errorOf(void Function() callback) {
  try {
    callback();
  } catch (error) {
    return error;
  }
  return null;
}

/// Provides [notifier] as one that the tree created.
StateNotifierProvider<_Locating, int> _created(
  _Locating notifier, {
  Component child = const _Leaf(),
  Key? key,
}) => StateNotifierProvider<_Locating, int>(
  key: key,
  create: (_) => notifier,
  child: child,
);

/// The one child of [element].
Element _onlyChild(Element element) {
  final children = <Element>[];
  element.visitChildren(children.add);
  return children.single;
}

Matcher _isStateError(String message) =>
    isA<StateError>().having((e) => e.message, 'message', contains(message));

Matcher _throwsStateError(String message) => throwsA(_isStateError(message));

/// Flushes [owner], and expects one report that matches [error] and a
/// stand-in in the place of the whole child of [holder].
void _flushHolding(RecordingBuildOwner owner, Element holder, Matcher error) {
  owner.flush();
  expect(owner.takeErrors().single.exception, error);
  expect(_onlyChild(holder).component, isA<ErrorComponent>());
}

/// An owner that keeps its reports. A test fails for one it did not take.
RecordingBuildOwner _owner() {
  final owner = RecordingBuildOwner();
  addTearDown(() {
    owner.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });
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

    for (final (kind, provider) in [
      (
        'created',
        StateNotifierProvider<Counter, int>(
          create: (_) => Counter(),
          child: const _Leaf(),
        ),
      ),
      (
        '.value',
        StateNotifierProvider<Counter, int>.value(
          value: Counter(),
          child: const _Leaf(),
        ),
      ),
    ]) {
      test('exactly two elements stand between the parent and the child: '
          '$kind', () {
        final host = _owner().mountRoot(_Host(_HostState(provider)));

        final outer = _onlyChild(host);
        expect(outer, isA<InheritedProviderElement<Counter>>());
        expect(outer.component, same(provider));
        final inner = _onlyChild(outer);
        expect(inner, isA<InheritedProviderElement<int>>());
        expect(_onlyChild(inner), isA<_LeafElement>());
      });
    }

    test('a null state is no value, and a state that arrives rebuilds the same '
        'State', () async {
      final maybe = Maybe();
      final kept = <State<_KeptWatcher>>[];
      final values = <int?>[];
      final probed = <Object?>[];
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Maybe, int?>(
          create: (_) => maybe,
          child: _Slots([
            _KeptWatcher(kept, values),
            _Probe(_watchIntOrError, probed),
          ]),
        ),
      );
      expect(values, [null]);
      expect(probed, [isA<StateError>()]);

      maybe.set(1);
      await _pump();
      owner.flush();
      expect(values, [null, 1]);
      expect(kept, [same(kept.first), same(kept.first)]);
      expect(probed, [isA<StateError>(), 1]);

      maybe.set(null);
      await _pump();
      owner.flush();
      expect(values, [null, 1, null]);
      expect(kept.last, same(kept.first));
    });

    test('the provider leaves onError of the notifier alone', () {
      final counter = Counter();
      _owner().mountRoot(
        StateNotifierProvider<Counter, int>(
          create: (_) => counter,
          child: const _Leaf(),
        ),
      );
      expect(counter.onError, isNull);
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

    test('a rebuild of the provider takes a waiting state in that '
        'flush', () async {
      final counter = Counter(1);
      final states = <Object?>[];
      final child = _Probe(_watchInt, states);
      StateNotifierProvider<Counter, int> describe() =>
          StateNotifierProvider<Counter, int>.value(
            value: counter,
            child: child,
          );
      final host = _HostState(describe());
      final owner = _owner();
      owner.mountRoot(_Host(host));

      counter.set(99);
      host.swap(describe());
      owner.flush();
      expect(states, [1, 99]);

      await _pump();
      expect(owner.flush(), isEmpty);
      expect(states, [1, 99]);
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

    test('a replacement that cannot be listened to does not leave the earlier '
        'notifier unheard', () async {
      final first = Counter(1);
      final gone = Counter(2)..dispose();
      final states = <Object?>[];
      final child = _Probe(_watchInt, states);
      final host = _HostState(
        StateNotifierProvider<Counter, int>.value(value: first, child: child),
      );
      final owner = _owner();
      final root = owner.mountRoot(_Host(host));

      host.swap(
        StateNotifierProvider<Counter, int>.value(value: gone, child: child),
      );
      _flushHolding(owner, _onlyChild(root), isStateError);

      host.swap(
        StateNotifierProvider<Counter, int>.value(value: first, child: child),
      );
      owner.flush();
      expect(first.hasListeners, isTrue);

      first.set(5);
      await _pump();
      owner.flush();
      expect(states.last, 5);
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

    test('an update from created to .value is refused, and the created '
        'notifier is still disposed once', () {
      final created = Counter();
      final refused = Counter();
      final host = _HostState(
        StateNotifierProvider<Counter, int>(
          create: (_) => created,
          child: const _Leaf(),
        ),
      );
      final owner = _owner();
      final root = owner.mountRoot(_Host(host));

      host.swap(
        StateNotifierProvider<Counter, int>.value(
          value: refused,
          child: const _Leaf(),
        ),
      );
      // The host drops the provider, so its notifier goes in that flush.
      _flushHolding(owner, root, _isStateError('the provider kind is fixed'));
      expect(created.disposals, 1);

      owner.dispose();
      expect(created.disposals, 1);
      expect(refused.disposals, 0);
    });

    test('an update from .value to created is refused, and create does not '
        'run', () {
      final adopted = Counter();
      var creates = 0;
      final host = _HostState(
        StateNotifierProvider<Counter, int>.value(
          value: adopted,
          child: const _Leaf(),
        ),
      );
      final owner = _owner();
      final root = owner.mountRoot(_Host(host));

      host.swap(
        StateNotifierProvider<Counter, int>(
          create: (_) {
            creates++;
            return Counter();
          },
          child: const _Leaf(),
        ),
      );
      _flushHolding(owner, root, _isStateError('the provider kind is fixed'));
      expect(creates, 0);

      owner.dispose();
      expect(adopted.disposals, 0);
      expect(adopted.hasListeners, isFalse);
    });
  });

  group('a mount that fails', () {
    test('a create that throws is held by the element above the provider, and '
        'costs nothing beside that element', () {
      final events = <String>[];
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      final root =
          owner.mountRoot(
                _Slots([
                  _Tracked(events: events),
                  _Tracked(
                    child: StateNotifierProvider<Counter, int>(
                      create: (_) => throw const _Boom(),
                      child: const _Leaf(),
                    ),
                  ),
                ]),
              )
              as MultiChildElement;
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      expect(events, isEmpty);
      expect(_onlyChild(root.children.last).component, isA<ErrorComponent>());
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

    test('a create that returns a notifier with a listener throws a '
        'StateError', () {
      final counter = Counter();
      addTearDown(counter.dispose);
      counter.addListener((_) {});
      final owner = _owner();
      expect(
        () => owner.mountRoot(
          StateNotifierProvider<Counter, int>(
            create: (_) => counter,
            child: const _Leaf(),
          ),
        ),
        _throwsStateError('already has a listener'),
      );
      expect(counter.disposals, 0);
      expect(counter.hasListeners, isTrue);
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

  group('a notifier that mixes in LocatorMixin', () {
    final isConfigNotFound = isA<DependencyNotFoundException<_Config>>();

    // The two ways in which a value can be absent.
    final absences = <(String, Component Function(Component child))>[
      ('no provider is in scope', (child) => child),
      (
        'the nearest provider holds no value',
        (child) => Provider<_Config>.value(
          value: _Config('hidden'),
          child: Provider<_Config?>.value(value: null, child: child),
        ),
      ),
    ];

    test('is created, initialised and updated once each, before the first '
        'build of the child', () {
      final events = <String>[];
      final notifier = _Locating(events: events);
      _owner().mountRoot(
        StateNotifierProvider<_Locating, int>(
          create: (_) {
            events.add('create');
            return notifier;
          },
          child: _Probe((_) {
            events.add('build');
            return null;
          }, []),
        ),
      );
      expect(events, ['create', 'initState', 'update', 'build']);
    });

    test('is updated again when a value that update watched changes, before '
        'the watcher of its state builds', () {
      final events = <String>[];
      final first = _Config('first');
      final second = _Config('second');
      final seen = <_Config>[];
      final notifier = _Locating(
        events: events,
        onUpdate: (notifier, watch) {
          seen.add(watch<_Config>());
          notifier.set(seen.length);
        },
      );
      final provider = _created(
        notifier,
        child: _Probe((context) {
          events.add('build ${context.watch<int>()}');
          return null;
        }, []),
      );
      final host = _HostState(
        Provider<_Config>.value(value: first, child: provider),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));

      host.swap(Provider<_Config>.value(value: second, child: provider));
      owner.flush();
      expect(seen, [same(first), same(second)]);
      expect(events, ['initState', 'update', 'build 1', 'update', 'build 2']);
    });

    test('is not updated again when only the parent rebuilds', () {
      final config = _Config('kept');
      final notifier = _Locating(onUpdate: (_, watch) => watch<_Config>());
      final builds = <Object?>[];
      // A new provider component and a new child each time.
      Component describe() => Provider<_Config>.value(
        value: config,
        child: _created(notifier, child: _Probe(_watchInt, builds)),
      );
      final host = _HostState(describe());
      final owner = _owner();
      owner.mountRoot(_Host(host));

      host.swap(describe());
      owner.flush();
      expect(builds, hasLength(2));
      expect(notifier.updates, 1);
      expect(notifier.inits, 1);
    });

    test('read returns the nearest value and registers nothing', () {
      final outer = _Config('outer');
      final first = _Config('first');
      final second = _Config('second');
      final notifier = _Locating();
      final provider = _created(notifier);
      Component describe(_Config inner) => Provider<_Config>.value(
        value: outer,
        child: Provider<_Config>.value(value: inner, child: provider),
      );
      final host = _HostState(describe(first));
      final owner = _owner();
      owner.mountRoot(_Host(host));
      expect(notifier.find<_Config>(), same(first));

      host.swap(describe(second));
      owner.flush();
      expect(notifier.find<_Config>(), same(second));
      expect(notifier.updates, 1);
    });

    for (final (absence, wrap) in absences) {
      test('read follows the type argument when $absence', () {
        final notifier = _Locating();
        _owner().mountRoot(wrap(_created(notifier)));
        expect(() => notifier.find<_Config>(), throwsA(isConfigNotFound));
        expect(notifier.find<_Config?>(), isNull);
      });

      test('watch follows the type argument when $absence', () {
        Object? error;
        Object? value = 'not read';
        final notifier = _Locating(
          onUpdate: (_, watch) {
            error = _errorOf(() => watch<_Config>());
            value = watch<_Config?>();
          },
        );
        _owner().mountRoot(wrap(_created(notifier)));
        expect(error, isConfigNotFound);
        expect(value, isNull);
      });
    }

    test('is updated again when a value arrives in a provider that held '
        'none', () async {
      final maybe = Maybe();
      final seen = <int?>[];
      final notifier = _Locating(
        onUpdate: (_, watch) => seen.add(watch<int?>()),
      );
      final owner = _owner();
      owner.mountRoot(
        StateNotifierProvider<Maybe, int?>(
          create: (_) => maybe,
          child: _created(notifier),
        ),
      );
      expect(seen, [null]);

      maybe.set(1);
      await _pump();
      owner.flush();
      expect(seen, [null, 1]);
    });

    test('read inside update throws a StateError, and works after it', () {
      final config = _Config('above');
      Object? error;
      final notifier = _Locating(
        onUpdate: (notifier, _) =>
            error = _errorOf(() => notifier.find<_Config>()),
      );
      _owner().mountRoot(
        Provider<_Config>.value(value: config, child: _created(notifier)),
      );
      expect(
        error,
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('called inside update'),
        ),
      );
      expect(notifier.find<_Config>(), same(config));
    });

    test('a dependency mocked before an update is in force after it', () {
      final mock = _Config('mock');
      final notifier = _Locating(
        onInit: (notifier) => notifier.debugMockDependency<_Config>(mock),
        onUpdate: (_, watch) => watch<_Config>(),
      );
      final provider = _created(notifier);
      final host = _HostState(
        Provider<_Config>.value(value: _Config('first'), child: provider),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));
      expect(notifier.find<_Config>(), same(mock));

      host.swap(
        Provider<_Config>.value(value: _Config('second'), child: provider),
      );
      owner.flush();
      expect(notifier.updates, 2);
      expect(notifier.find<_Config>(), same(mock));
    });

    test('a dependency mocked inside create is replaced', () {
      final config = _Config('above');
      final notifier = _Locating();
      _owner().mountRoot(
        Provider<_Config>.value(
          value: config,
          child: StateNotifierProvider<_Locating, int>(
            create: (_) =>
                notifier..debugMockDependency<_Config>(_Config('mock')),
            child: const _Leaf(),
          ),
        ),
      );
      expect(notifier.find<_Config>(), same(config));
    });

    test('a watch kept from update throws a StateError once update '
        'returned', () {
      late Locator kept;
      final notifier = _Locating(onUpdate: (_, watch) => kept = watch);
      _owner().mountRoot(
        Provider<_Config>.value(
          value: _Config('above'),
          child: _created(notifier),
        ),
      );
      expect(
        () => kept<_Config>(),
        _throwsStateError('called after the update it was given to returned'),
      );
    });

    test('an update that throws in a later flush leaves read working, revokes '
        'its watch, and runs again', () {
      final second = _Config('second');
      final third = _Config('third');
      final seen = <_Config>[];
      late Locator kept;
      final notifier = _Locating(
        onUpdate: (_, watch) {
          kept = watch;
          final config = watch<_Config>();
          if (identical(config, second)) throw const _Boom();
          seen.add(config);
        },
      );
      // One instance, so that only its dependency rebuilds the provider: from
      // the dirty queue, with no element above to hold the error.
      final provider = _created(notifier);
      Component describe(_Config config) =>
          Provider<_Config>.value(value: config, child: provider);
      final host = _HostState(describe(_Config('first')));
      final owner = _owner();
      owner.mountRoot(_Host(host));

      host.swap(describe(second));
      owner.flush();
      final report = owner.takeErrors().single;
      expect(report.exception, isA<_Boom>());
      expect(report.context, 'while rebuilding dirty elements');
      expect(notifier.updates, 2);
      expect(notifier.find<_Config>(), same(second));
      expect(() => kept<_Config>(), _throwsStateError('called after'));

      host.swap(describe(third));
      owner.flush();
      expect(notifier.updates, 3);
      expect(seen.last, same(third));
      expect(notifier.disposals, 0);
    });

    test('read inside dispose throws a StateError, and what update watched can '
        'be called there', () {
      final events = <String>[];
      Object? error;
      late _Config kept;
      final notifier = _Locating(
        events: events,
        onUpdate: (_, watch) => kept = watch<_Config>(),
        onDispose: (notifier) {
          error = _errorOf(() => notifier.find<_Config>());
          events.add('call ${kept.name}');
        },
      );
      final owner = _owner();
      owner.mountRoot(
        Provider<_Config>(
          create: (_) => _Config('config'),
          dispose: (config) => events.add('dispose ${config.name}'),
          child: _created(notifier),
        ),
      );
      events.clear();

      owner.unmountRoot();
      expect(error, isA<StateError>());
      expect(events, ['dispose notifier', 'call config', 'dispose config']);
    });

    test('what the last update watched is what dispose calls', () {
      final second = _Config('second');
      late _Config kept;
      _Config? called;
      final notifier = _Locating(
        onUpdate: (_, watch) => kept = watch<_Config>(),
        onDispose: (_) => called = kept,
      );
      final provider = _created(notifier);
      final host = _HostState(
        Provider<_Config>.value(value: _Config('first'), child: provider),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));
      host.swap(Provider<_Config>.value(value: second, child: provider));
      owner.flush();

      owner.unmountRoot();
      expect(called, same(second));
    });

    test('read throws a StateError while the provider is inactive', () {
      final notifier = _Locating();
      Object? error;
      int? disposalsThen;
      final host = _HostState(
        _created(
          notifier,
          child: _Tracked(
            onDispose: () {
              error = _errorOf(() => notifier.find<_Config>());
              disposalsThen = notifier.disposals;
            },
          ),
        ),
      );
      final owner = _owner();
      owner.mountRoot(
        Provider<_Config>.value(value: _Config('above'), child: _Host(host)),
      );
      expect(notifier.find<_Config>().name, 'above');

      host.swap(const _Leaf());
      owner.flush();
      expect(error, isA<StateError>());
      expect(disposalsThen, 0);
      expect(notifier.disposals, 1);
    });

    test('a state set in initState is what the first build reads', () {
      final states = <Object?>[];
      final notifier = _Locating(onInit: (notifier) => notifier.set(5));
      _owner().mountRoot(_created(notifier, child: _Probe(_watchInt, states)));
      expect(states, [5]);
    });

    test('a state set in update is read in the same flush, in one '
        'build', () async {
      final states = <Object?>[];
      final notifier = _Locating(
        onUpdate: (notifier, watch) =>
            notifier.set(watch<_Config>().name.length),
      );
      final provider = _created(notifier, child: _Probe(_watchInt, states));
      final host = _HostState(
        Provider<_Config>.value(value: _Config('1'), child: provider),
      );
      final owner = _owner();
      owner.mountRoot(_Host(host));
      expect(states, [1]);

      host.swap(Provider<_Config>.value(value: _Config('22'), child: provider));
      owner.flush();
      expect(states, [1, 2]);

      await _pump();
      expect(owner.flush(), isEmpty);
      expect(states, [1, 2]);
    });

    test('is disposed once, after the states beneath it', () {
      final events = <String>[];
      final notifier = _Locating(events: events);
      final owner = _owner();
      owner.mountRoot(
        _created(
          notifier,
          child: _Tracked(
            events: events,
            child: _Tracked(events: events),
          ),
        ),
      );
      events.clear();

      owner.unmountRoot();
      expect(events, ['dispose state', 'dispose state', 'dispose notifier']);
    });

    for (final (place, notifier, beside, updates) in [
      (
        'beside the provider',
        _Locating(),
        _Tracked(onInit: (_) => throw const _Boom()),
        1,
      ),
      (
        'in its initState',
        _Locating(onInit: (_) => throw const _Boom()),
        const _Leaf(),
        0,
      ),
      (
        'in its first update',
        _Locating(onUpdate: (_, _) => throw const _Boom()),
        const _Leaf(),
        1,
      ),
    ]) {
      test('a mount that throws $place disposes it once', () {
        final owner = _owner();
        expect(
          () => owner.mountRoot(_Slots([_created(notifier), beside])),
          throwsA(isA<_Boom>()),
        );
        expect(notifier.inits, 1);
        expect(notifier.updates, updates);
        expect(notifier.disposals, 1);
        expect(owner.mountRoot(const _Leaf()).mounted, isTrue);
      });
    }

    test('is kept and updated again when a GlobalKey moves its provider', () {
      final left = _Config('left');
      final right = _Config('right');
      final seen = <_Config>[];
      final notifier = _Locating(
        onUpdate: (_, watch) => seen.add(watch<_Config>()),
      );
      Component provider() =>
          _created(notifier, key: const GlobalValueKey('moves'));
      Component describe({required bool atLeft}) => _Slots([
        Provider<_Config>.value(
          value: left,
          child: atLeft ? provider() : const _Leaf(),
        ),
        Provider<_Config>.value(
          value: right,
          child: atLeft ? const _Leaf() : provider(),
        ),
      ]);
      final host = _HostState(describe(atLeft: true));
      final owner = _owner();
      owner.mountRoot(_Host(host));

      host.swap(describe(atLeft: false));
      owner.flush();
      expect(notifier.inits, 1);
      expect(notifier.disposals, 0);
      expect(seen, [same(left), same(right)]);
      expect(notifier.find<_Config>(), same(right));
    });

    test('is not driven by StateNotifierProvider.value', () {
      final notifier = _Locating();
      addTearDown(notifier.dispose);
      final owner = _owner();
      owner.mountRoot(
        Provider<_Config>.value(
          value: _Config('above'),
          child: StateNotifierProvider<_Locating, int>.value(
            value: notifier,
            child: const _Leaf(),
          ),
        ),
      );
      expect(notifier.inits, 0);
      expect(notifier.updates, 0);
      expect(() => notifier.find<_Config>(), throwsA(isConfigNotFound));
    });
  });

  test('the library exports exactly seven names of state_notifier', () {
    final source = File('lib/genesis_tree.dart').readAsStringSync();
    final shown = RegExp(
      r"export 'package:state_notifier/state_notifier\.dart'\s+show([^;]*);",
    ).firstMatch(source);
    expect(shown, isNotNull);
    expect(shown!.group(1)!.split(',').map((name) => name.trim()), [
      'DependencyNotFoundException',
      'ErrorListener',
      'Locator',
      'LocatorMixin',
      'RemoveListener',
      'StateNotifier',
      'StateNotifierListenerError',
    ]);
  });
}
