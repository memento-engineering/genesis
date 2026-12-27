import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';

final class _Value {
  const _Value(this.name);
  final String name;

  @override
  bool operator ==(Object other) => other is _Value && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

final class _Other {
  const _Other(this.name);
  final String name;
}

final class _Third {
  const _Third();
}

/// The distinguishable failure a throwing `create` raises — never a
/// [StateError], so a test rethrow assertion cannot be satisfied by one of the
/// provider's own guard throws.
final class _Boom implements Exception {
  const _Boom();
}

/// The one child of [element].
Element _childOf(Element element) {
  final children = <Element>[];
  element.visitChildren(children.add);
  return children.single;
}

/// Expects one report, of a provider that refused another kind, and in place
/// of that provider a stand-in beneath [host].
void _expectRefusal(RecordingBuildOwner owner, Element host) {
  expect(
    owner.takeErrors().single.exception,
    isA<StateError>().having(
      (error) => error.message,
      'message',
      contains('the provider kind is fixed'),
    ),
  );
  expect(_childOf(host).component, isA<ErrorComponent>());
}

/// An ADOPTED instance carrying a dispose spy: it exposes the canonical
/// `dispose()` protocol a wrong tree implementation would reach for (an
/// auto-dispose of disposable-looking adopted values, or a disposal wrongly
/// armed for a `.value` provider), and records into the shared events list so
/// an erroneous call also corrupts the events-order assertion. The
/// falsifiable channel for "adopted values are never disposed".
final class _DisposeSpy {
  _DisposeSpy(this.events);

  final List<String> events;
  bool disposed = false;

  void dispose() {
    disposed = true;
    events.add('dispose adopted');
  }
}

/// Watches the owned `_Value` and the adopted `_DisposeSpy` — the dependent
/// that keeps both providers' elements genuinely load-bearing while mounted.
final class _SpyWatch extends StatelessComponent {
  const _SpyWatch(this.values);
  final List<Object?> values;

  @override
  Component build(BuildContext context) {
    values
      ..add(context.watch<_Value?>()?.name)
      ..add(context.watch<_DisposeSpy?>() != null);
    return const _Leaf();
  }
}

/// Lets every microtask run, so a test can show that nothing arrives late.
Future<void> _pump() => Future<void>.delayed(Duration.zero);

final class _Watch extends StatelessComponent {
  const _Watch(this.values);
  final List<String?> values;

  @override
  Component build(BuildContext context) {
    values.add(context.watch<_Value?>()?.name);
    return const _Leaf();
  }
}

final class _WatchBoth extends StatelessComponent {
  const _WatchBoth(this.values);
  final List<Object?> values;

  @override
  Component build(BuildContext context) {
    values
      ..add(context.watch<_Value?>()?.name)
      ..add(context.watch<_Other?>()?.name);
    return const _Leaf();
  }
}

/// A single-child component that provides nothing: it records the `_Value`
/// above it and passes its child through.
final class _RecordingLink extends SingleChildStatelessComponent {
  const _RecordingLink(this.values);
  final List<String?> values;

  @override
  Component buildWithChild(BuildContext context, Component child) {
    values.add(context.watch<_Value?>()?.name);
    return child;
  }
}

/// Depends with an aspect and records the substrate's rejection instead of
/// propagating it, so the mount completes.
final class _AspectWatch extends StatelessComponent {
  const _AspectWatch(this.errors);
  final List<ArgumentError> errors;

  @override
  Component build(BuildContext context) {
    try {
      context.dependOnInheritedValueOfExactType<_Value?>(aspect: 'name');
    } on ArgumentError catch (error) {
      errors.add(error);
    }
    return const _Leaf();
  }
}

/// Watches the non-nullable `_Value` and records the [StateError] of a miss
/// instead of propagating it, so the mount completes.
final class _RequiredWatch extends StatelessComponent {
  const _RequiredWatch(this.errors);
  final List<StateError> errors;

  @override
  Component build(BuildContext context) {
    try {
      context.watch<_Value>();
    } on StateError catch (error) {
      errors.add(error);
    }
    return const _Leaf();
  }
}

final class _Leaf extends Component {
  const _Leaf();
  @override
  Element createElement() => _LeafElement(this);
}

final class _LeafElement extends Element {
  _LeafElement(_Leaf super.component);
}

/// A rebuild/swap harness: [poke] forces a rebuild of the CURRENT subtree
/// description; [swap] replaces the described subtree entirely.
final class _Host extends StatefulComponent {
  const _Host({required this.onCreate, required this.describe});

  final void Function(_HostState state) onCreate;
  final Component Function() describe;

  @override
  State<_Host> createState() {
    final state = _HostState();
    onCreate(state);
    return state;
  }
}

final class _HostState extends State<_Host> {
  Component Function()? _override;

  void poke() => setState(() {});

  void swap(Component Function() describe) =>
      setState(() => _override = describe);

  @override
  Component build(BuildContext context) => (_override ?? component.describe)();
}

final class _Slots extends MultiChildComponent {
  _Slots(List<Component> children) : super(children: children);
}

/// A watcher whose OWN element can be dirtied directly ([poke]) — the shape
/// that lands the watch-calling element itself in the owner's drained set, as
/// opposed to being force-rebuilt by a parent's update cascade.
final class _PokableWatch extends StatefulComponent {
  const _PokableWatch({
    required this.onCreate,
    required this.values,
    super.key,
  });

  final void Function(_PokableWatchState state) onCreate;
  final List<String?> values;

  @override
  State<_PokableWatch> createState() {
    final state = _PokableWatchState();
    onCreate(state);
    return state;
  }
}

final class _PokableWatchState extends State<_PokableWatch> {
  void poke() => setState(() {});

  @override
  Component build(BuildContext context) {
    component.values.add(context.watch<_Value?>()?.name);
    return const _Leaf();
  }
}

final class _DependencyProbe extends StatefulComponent {
  const _DependencyProbe(this.values, this.dependencyChanges);

  final List<String?> values;
  final List<int> dependencyChanges;

  @override
  State<_DependencyProbe> createState() => _DependencyProbeState();
}

final class _DependencyProbeState extends State<_DependencyProbe> {
  @override
  void didChangeDependencies() {
    component.dependencyChanges.add(component.dependencyChanges.length + 1);
  }

  @override
  Component build(BuildContext context) {
    component.values.add(context.watch<_Value?>()?.name);
    return const _Leaf();
  }
}

final class _OtherDependencyProbe extends StatefulComponent {
  const _OtherDependencyProbe(this.values, this.dependencyChanges);

  final List<String?> values;
  final List<int> dependencyChanges;

  @override
  State<_OtherDependencyProbe> createState() => _OtherDependencyProbeState();
}

final class _OtherDependencyProbeState extends State<_OtherDependencyProbe> {
  @override
  void didChangeDependencies() {
    component.dependencyChanges.add(component.dependencyChanges.length + 1);
  }

  @override
  Component build(BuildContext context) {
    component.values.add(context.watch<_Other?>()?.name);
    return const _Leaf();
  }
}

final class _ProbeChildren extends MultiChildComponent {
  _ProbeChildren(List<Component> children) : super(children: children);
}

final class _ReadProbe extends StatefulComponent {
  const _ReadProbe({required this.onCreate, required this.builds});

  final void Function(_ReadProbeState state) onCreate;
  final List<int> builds;

  @override
  State<_ReadProbe> createState() {
    final state = _ReadProbeState();
    onCreate(state);
    return state;
  }
}

final class _ReadProbeState extends State<_ReadProbe> {
  String? readValue() => context.read<_Value?>()?.name;

  @override
  Component build(BuildContext context) {
    component.builds.add(component.builds.length + 1);
    return const _Leaf();
  }
}

/// Keeps the handle it took with `watch` in `didChangeDependencies` and uses
/// it from `State.dispose`, which looks nothing up. The value it kept must
/// be one the tree has NOT yet disposed.
final class _TeardownRead extends StatefulComponent {
  const _TeardownRead(this.events);
  final List<String> events;

  @override
  State<_TeardownRead> createState() => _TeardownReadState();
}

final class _TeardownReadState extends State<_TeardownRead> {
  _Value? _value;

  @override
  void didChangeDependencies() {
    _value = context.watch<_Value?>();
  }

  @override
  Component build(BuildContext context) => const _Leaf();

  @override
  void dispose() {
    component.events.add('teardown read ${_value?.name}');
  }
}

/// Re-provides a mutable `.value` pair on every [update] — the reconcile-in-
/// place surface for the notification tests.
final class _ValueHost extends StatefulComponent {
  const _ValueHost({required this.onCreate, required this.child});

  final void Function(_ValueHostState state) onCreate;
  final Component child;

  @override
  State<_ValueHost> createState() {
    final state = _ValueHostState();
    onCreate(state);
    return state;
  }
}

final class _ValueHostState extends State<_ValueHost> {
  _Value _value = const _Value('one');

  void update(_Value value) => setState(() => _value = value);

  @override
  Component build(BuildContext context) => Nest(
    children: [
      Provider<_Value>.value(value: _value),
      Provider<_Other>.value(value: const _Other('stable')),
    ],
    child: component.child,
  );
}

/// Runs [lookup] in every build.
final class _Lookup extends StatelessComponent {
  const _Lookup(this.lookup);
  final void Function(BuildContext context) lookup;

  @override
  Component build(BuildContext context) {
    lookup(context);
    return const _Leaf();
  }
}

/// Runs [lookup] in `initState`.
final class _InitLookup extends StatefulComponent {
  const _InitLookup(this.lookup);
  final void Function(BuildContext context) lookup;

  @override
  State<_InitLookup> createState() => _InitLookupState();
}

final class _InitLookupState extends State<_InitLookup> {
  @override
  void initState() => component.lookup(context);

  @override
  Component build(BuildContext context) => const _Leaf();
}

void main() {
  group('ownership and lifecycle', () {
    test('create runs exactly once per mount across forced rebuilds', () {
      var created = 0;
      final values = <String?>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _Host(
          onCreate: (state) => host = state,
          describe: () => Provider<_Value>(
            create: (_) {
              created++;
              return const _Value('owned');
            },
            child: _Watch(values),
          ),
        ),
      );
      expect(created, 1);
      expect(values, ['owned']);

      for (var i = 0; i < 3; i++) {
        host.poke();
        owner.flush();
      }
      // The provider reconciled in place three times: the child re-described
      // and rebuilt, the owned value was never re-created.
      expect(created, 1);
      expect(values, ['owned', 'owned', 'owned', 'owned']);
    });

    test('create(context) constructs from an ancestor-provided value', () {
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>(create: (_) => const _Value('cfg')),
            Provider<_Other>(
              // Dependency-free ambient lookup in initState: the read verb.
              create: (context) => _Other(context.read<_Value>().name),
            ),
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(values, ['cfg', 'cfg']);
    });

    test('created values are disposed at unmount, adopted values never', () {
      final events = <String>[];
      final values = <Object?>[];
      // The adopted instance is TEST-held and carries a dispose spy: a tree
      // that wrongly disposed an adopted value WOULD record — the assertion
      // after unmount is falsifiable, not vacuous.
      final spy = _DisposeSpy(events);
      final owner = BuildOwner();

      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>(
              create: (_) {
                events.add('create');
                return const _Value('owned');
              },
              dispose: (value) => events.add('dispose ${value.name}'),
            ),
            // Adopted: owner-held; ownership follows construction, so the
            // tree must leave the spy's dispose() untouched at unmount.
            Provider<_DisposeSpy>.value(value: spy),
          ],
          child: _SpyWatch(values),
        ),
      );
      expect(values, ['owned', true]);
      expect(events, ['create']);

      owner.dispose();
      // Ordering channel: a wrong adopted-dispose would also inject
      // 'dispose adopted' here and break the exact-events assertion.
      expect(events, ['create', 'dispose owned']);
      expect(
        spy.disposed,
        isFalse,
        reason:
            'an adopted value is held by its owner; the tree never '
            'disposes what it did not create',
      );
    });

    test('owned values dispose AFTER the subtree, inner before outer', () {
      final events = <String>[];
      final owner = BuildOwner();

      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>(
              create: (_) {
                events.add('create outer');
                return const _Value('outer');
              },
              dispose: (value) => events.add('dispose ${value.name}'),
            ),
            Provider<_Other>(
              // Constructed FROM the outer value — the dependency that makes
              // creation-order disposal unsound.
              create: (context) {
                events.add('create inner');
                return _Other('${context.read<_Value>().name}-derived');
              },
              dispose: (value) => events.add('dispose ${value.name}'),
            ),
          ],
          child: _TeardownRead(events),
        ),
      );
      expect(events, ['create outer', 'create inner']);

      owner.dispose();
      // Teardown is subtree-first: the descendant's State.dispose uses the
      // handle it kept while the owned value is still live, then the chain
      // disposes inner-before-outer —
      // REVERSE creation order, so the derived inner value goes down before
      // the outer value it was built from.
      expect(events, [
        'create outer',
        'create inner',
        'teardown read outer',
        'dispose outer-derived',
        'dispose outer',
      ]);
    });

    test('keyed identity: same key updates in place, new key remounts', () {
      var created = 0;
      final disposed = <String>[];
      final values = <String?>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      Component Function() describe(String key) =>
          () => Provider<_Value>(
            key: ValueKey(key),
            create: (_) {
              created++;
              return _Value('v$created');
            },
            dispose: (value) => disposed.add(value.name),
            child: _Watch(values),
          );

      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: describe('a')),
      );
      expect(created, 1);
      expect(values, ['v1']);

      host.swap(describe('a'));
      owner.flush();
      // Same runtimeType + key: reconciled in place, no re-create, no dispose.
      expect(created, 1);
      expect(disposed, isEmpty);
      expect(values, ['v1', 'v1']);

      host.swap(describe('b'));
      owner.flush();
      // Key change: unmount + remount by substrate rules.
      expect(created, 2);
      expect(disposed, ['v1']);
      expect(values.last, 'v2');
    });
  });

  group('failed mount unwind', () {
    test('a throwing create is held in the chain, whose values already '
        'created stay and go in reverse creation order with the tree', () {
      final events = <String>[];
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>(
              create: (_) {
                events.add('create outer');
                return const _Value('outer');
              },
              dispose: (value) => events.add('dispose ${value.name}'),
            ),
            Provider<_Other>(
              create: (context) {
                events.add('create inner');
                return _Other('${context.read<_Value>().name}-derived');
              },
              dispose: (value) => events.add('dispose ${value.name}'),
            ),
            Provider<_Third>(create: (_) => throw const _Boom()),
          ],
          child: const _Leaf(),
        ),
      );
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      expect(events, ['create outer', 'create inner']);

      owner.dispose();
      expect(owner.errors, isEmpty);
      expect(events, [
        'create outer',
        'create inner',
        'dispose outer-derived',
        'dispose outer',
      ]);
    });

    test('a mid-flush mount that no provider holds disposes a value that was '
        'already created, in that flush and exactly once', () {
      final events = <String>[];
      late _HostState host;
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: () => const _Leaf()),
      );

      host.swap(
        () => _Slots([
          Provider<_Value>(
            create: (_) {
              events.add('create');
              return const _Value('doomed');
            },
            dispose: (_) => events.add('dispose'),
            child: const _Leaf(),
          ),
          Provider<_Third>(
            create: (_) => throw const _Boom(),
            child: const _Leaf(),
          ),
        ]),
      );
      owner.flush();
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      // The host let go of all that its child had attached.
      expect(events, ['create', 'dispose']);
      owner.flush();
      expect(events, ['create', 'dispose']);
      owner.unmountRoot();
      expect(events, ['create', 'dispose']);
    });

    test('a provider whose create throws holds nothing, and a provider above '
        'it keeps the value it created', () {
      final events = <String>[];
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(
        Provider<_Value>(
          create: (_) {
            events.add('create');
            return const _Value('kept');
          },
          dispose: (_) => events.add('dispose'),
          child: Provider<_Third>(
            create: (_) => throw const _Boom(),
            child: const _Leaf(),
          ),
        ),
      );
      expect(owner.takeErrors().single.exception, isA<_Boom>());
      expect(_childOf(root).component, isA<ErrorComponent>());
      expect(events, ['create']);
      owner.unmountRoot();
      expect(events, ['create', 'dispose']);
    });

    test('a create that throws on its own leaves nothing to dispose and '
        'rethrows the original error', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      expect(
        () => owner.mountRoot(
          Provider<_Value>(
            create: (_) => throw const _Boom(),
            child: const _Leaf(),
          ),
        ),
        throwsA(isA<_Boom>()),
      );
    });
  });

  group('kind-swap guard', () {
    test('a mounted create-provider reconciled with .value is refused with a '
        'StateError', () {
      final values = <String?>[];
      late _HostState host;
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);

      final root = owner.mountRoot(
        _Host(
          onCreate: (state) => host = state,
          describe: () => Provider<_Value>(
            create: (_) => const _Value('owned'),
            child: _Watch(values),
          ),
        ),
      );
      expect(values, ['owned']);

      // Same runtimeType + key at the same slot: the substrate reconciles in
      // place, so the kind flip must be refused loudly — silently adopting
      // would shadow the owned value while its unmount disposal stays armed.
      host.swap(
        () => Provider<_Value>.value(
          value: const _Value('adopted'),
          child: _Watch(values),
        ),
      );
      owner.flush();
      _expectRefusal(owner, root);
      expect(values, ['owned']);
    });

    test('a mounted .value provider reconciled with create is refused with a '
        'StateError', () {
      final values = <String?>[];
      late _HostState host;
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);

      final root = owner.mountRoot(
        _Host(
          onCreate: (state) => host = state,
          describe: () => Provider<_Value>.value(
            value: const _Value('adopted'),
            child: _Watch(values),
          ),
        ),
      );
      expect(values, ['adopted']);

      host.swap(
        () => Provider<_Value>(
          create: (_) => const _Value('owned'),
          child: _Watch(values),
        ),
      );
      owner.flush();
      _expectRefusal(owner, root);
      expect(values, ['adopted']);
    });

    test('a failing direct update of an ATTACHED provider does not run the '
        'failed-mount unwind: the value stays live for the real unmount', () {
      final events = <String>[];
      final values = <String?>[];
      final owner = BuildOwner();

      final root = owner.mountRoot(
        Provider<_Value>(
          create: (_) => const _Value('owned'),
          dispose: (value) => events.add('dispose ${value.name}'),
          child: _Watch(values),
        ),
      );
      expect(values, ['owned']);

      // The kind flip throws in a hook of a provider that is mounted, and no
      // element above holds it. The element stays in the tree with the value
      // it holds: disposing here would leave it attached over a dead value
      // AND double-dispose at the real unmount.
      expect(
        () => root.update(
          Provider<_Value>.value(
            value: const _Value('adopted'),
            child: _Watch(values),
          ),
        ),
        throwsStateError,
      );
      owner.flush();
      expect(
        events,
        isEmpty,
        reason: 'a failed ATTACHED rebuild must not dispose the live value',
      );

      owner.dispose();
      expect(events, [
        'dispose owned',
      ], reason: 'disposal rides the real unmount, exactly once');
    });
  });

  group('no provider above', () {
    test('a watch that finds no provider returns null for a nullable type and '
        'throws a StateError for a non-nullable one', () {
      final values = <String?>[];
      final errors = <StateError>[];
      final builds = <int>[];
      late _ReadProbeState reader;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _Slots([
          _Watch(values),
          _RequiredWatch(errors),
          _ReadProbe(onCreate: (state) => reader = state, builds: builds),
        ]),
      );
      expect(values, [null]);
      expect(
        errors.single.message,
        contains('watch<_Value>() found no provider'),
      );
      expect(reader.readValue(), isNull);
    });
  });

  group('reconcile notification', () {
    test('.value update notifies dependents once; an equal value is silent', () {
      final valueValues = <String?>[];
      final valueDependencyChanges = <int>[];
      final otherValues = <String?>[];
      final otherDependencyChanges = <int>[];
      late _ValueHostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _ValueHost(
          onCreate: (state) => host = state,
          child: _ProbeChildren([
            _DependencyProbe(valueValues, valueDependencyChanges),
            _OtherDependencyProbe(otherValues, otherDependencyChanges),
          ]),
        ),
      );
      expect(valueValues, ['one']);
      expect(valueDependencyChanges, [1]);
      expect(otherValues, ['stable']);
      expect(otherDependencyChanges, [1]);

      host.update(_Value('one'));
      owner.flush();
      // Value-equal re-provide: InheritedComponent.updateShouldNotify declines.
      expect(valueDependencyChanges, [1]);
      expect(otherDependencyChanges, [1]);

      host.update(const _Value('two'));
      owner.flush();
      expect(valueDependencyChanges, [1, 2]);
      expect(valueValues.last, 'two');
      expect(otherDependencyChanges, [1]);
      expect(otherValues, ['stable']);
    });
  });

  group('availability', () {
    test('watch is null when absent and the nearest provider shadows', () {
      final shadowed = <String?>[];
      final owner = BuildOwner();
      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>.value(value: const _Value('outer')),
            Provider<_Value>.value(value: const _Value('inner')),
          ],
          child: _Watch(shadowed),
        ),
      );
      expect(shadowed, ['inner']);
      owner.dispose();

      final absent = <String?>[];
      final absentOwner = BuildOwner();
      absentOwner.mountRoot(_Watch(absent));
      expect(absent, [null]);
      absentOwner.dispose();
    });

    test('remount across a provider boundary moves the watcher null-to-value '
        'and back', () async {
      // Swapping the child between `watcher` and `Provider(child: watcher)`
      // changes the runtimeType at the slot, so the old _Watch element is
      // dropped and a FRESH one is mounted each time (canUpdate false).
      // Every transition below is the first build of a new element.
      final values = <String?>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      final watcher = _Watch(values);
      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: () => watcher),
      );
      expect(values, [null]);

      host.swap(
        () => Provider<_Value>.value(
          value: const _Value('armed'),
          child: watcher,
        ),
      );
      owner.flush();
      expect(values, [null, 'armed']);

      host.swap(() => watcher);
      owner.flush();
      expect(values, [null, 'armed', null]);

      // Nothing arrives later.
      await _pump();
      owner.flush();
      expect(values, [null, 'armed', null]);
    });

    test('read is the snapshot verb: it makes no dependency', () async {
      final builds = <int>[];
      late _ReadProbeState reader;
      late _HostState slot;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _Slots([
          _ReadProbe(onCreate: (state) => reader = state, builds: builds),
          _Host(
            onCreate: (state) => slot = state,
            describe: () => const _Leaf(),
          ),
        ]),
      );
      expect(builds, [1]);
      expect(reader.readValue(), isNull);

      // A provider of the missed type mounts beside the reader. read<T> made
      // no dependency, so the reader stays untouched.
      slot.swap(
        () => Provider<_Value>.value(
          value: const _Value('late'),
          child: const _Leaf(),
        ),
      );
      owner.flush();
      expect(builds, [1]);

      // Nor does anything arrive later.
      await _pump();
      owner.flush();
      expect(builds, [1]);
    });

    test('read sees a re-provided value without subscribing', () {
      final builds = <int>[];
      late _ValueHostState host;
      late _ReadProbeState reader;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _ValueHost(
          onCreate: (state) => host = state,
          child: _ReadProbe(
            onCreate: (state) => reader = state,
            builds: builds,
          ),
        ),
      );
      expect(builds, [1]);
      expect(reader.readValue(), 'one');

      host.update(const _Value('two'));
      owner.flush();
      // The snapshot moved with the tree; the reader itself never rebuilt.
      expect(reader.readValue(), 'two');
      expect(builds, [1]);
    });
  });

  group('a provider that comes to stand above a mounted element', () {
    test('a provider that mounts in a sibling subtree rebuilds no watcher that '
        'read null', () async {
      final values = <String?>[];
      late _PokableWatchState watcher;
      late _HostState slot;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        _Slots([
          _PokableWatch(onCreate: (state) => watcher = state, values: values),
          _Host(
            onCreate: (state) => slot = state,
            describe: () => const _Leaf(),
          ),
        ]),
      );
      expect(values, [null]);

      slot.swap(
        () => Provider<_Value>.value(
          value: const _Value('sibling'),
          child: const _Leaf(),
        ),
      );
      owner.flush();
      await _pump();
      owner.flush();
      expect(values, [null], reason: 'the watcher is not rebuilt');

      watcher.poke();
      owner.flush();
      expect(values, [null, null], reason: 'a sibling is not an ancestor');
    });

    test('a keyed watcher moved beneath a provider keeps its State and reads '
        'the value, and reads null when it is moved out', () {
      final values = <String?>[];
      final states = <_PokableWatchState>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final watcher = _PokableWatch(
        key: GlobalKey(),
        onCreate: states.add,
        values: values,
      );

      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: () => watcher),
      );
      expect(values.last, isNull);

      host.swap(
        () => Provider<_Value>.value(
          value: const _Value('above'),
          child: watcher,
        ),
      );
      owner.flush();
      expect(values.last, 'above');

      host.swap(() => watcher);
      owner.flush();
      expect(values.last, isNull);
      expect(states, hasLength(1));
    });

    test('a keyed provider that a rebuild moves keeps the States beneath it '
        'and they read its value', () {
      final values = <String?>[];
      final states = <_PokableWatchState>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final provider = Provider<_Value>(
        key: GlobalKey(),
        create: (_) => const _Value('moved'),
        child: _PokableWatch(onCreate: states.add, values: values),
      );
      Component Function() place({required bool first}) =>
          () => _Slots([
            _Slots([if (first) provider]),
            _Slots([if (!first) provider]),
          ]);

      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: place(first: true)),
      );
      expect(values, ['moved']);

      // There and back: one move drops the old place before the new one is
      // built, the other builds the new place first.
      for (final first in [false, true]) {
        values.clear();
        host.swap(place(first: first));
        owner.flush();
        expect(values, isNotEmpty, reason: 'a moved watcher reads again');
        expect(values.last, 'moved');

        values.clear();
        states.single.poke();
        owner.flush();
        expect(values, ['moved']);
      }
      expect(states, hasLength(1));
    });

    test('a provider put before a keyed provider in a Nest lets the leaf read '
        'both values', () {
      final values = <Object?>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final leaf = _WatchBoth(values);
      final p = Provider<_Value>.value(
        value: const _Value('p'),
        key: GlobalKey(),
      );
      const x = Provider<_Other>.value(value: _Other('x'));

      owner.mountRoot(
        _Host(
          onCreate: (state) => host = state,
          describe: () => Nest(children: [p], child: leaf),
        ),
      );
      expect(values, ['p', null]);

      values.clear();
      host.swap(() => Nest(children: [x, p], child: leaf));
      owner.flush();
      expect(values, hasLength(greaterThanOrEqualTo(2)));
      expect(values.sublist(values.length - 2), ['p', 'x']);
    });
  });

  group('composition', () {
    test('two providers under one Nest both resolve for the child', () {
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        Nest(
          children: [
            Provider<_Value>.value(value: const _Value('first')),
            Provider<_Other>.value(value: const _Other('second')),
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(values, ['first', 'second']);
    });
  });

  group('MultiProvider', () {
    test('provides every value of its list to the child', () {
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        MultiProvider(
          providers: [
            Provider<_Value>(create: (_) => const _Value('first')),
            Provider<_Other>(create: (_) => const _Other('second')),
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(values, ['first', 'second']);
    });

    test('a later entry reads an earlier one', () {
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        MultiProvider(
          providers: [
            Provider<_Value>(create: (_) => const _Value('a')),
            ProxyProvider<_Value, _Other>(
              update: (context, value, previous) =>
                  _Other('from ${value.name}'),
            ),
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(values, ['a', 'from a']);
    });

    test('mounts the same elements as a Nest of the same list', () {
      List<Type> elementTypes(Component component) {
        final owner = BuildOwner();
        addTearDown(owner.dispose);
        final types = <Type>[];
        void walk(Element element) {
          types.add(element.runtimeType);
          element.visitChildren(walk);
        }

        walk(owner.mountRoot(component));
        return types;
      }

      final links = <SingleChildComponent>[
        Provider<_Value>(create: (_) => const _Value('first')),
        Provider<_Other>(create: (_) => const _Other('second')),
      ];
      final multi = elementTypes(
        MultiProvider(providers: links, child: const _Leaf()),
      );
      final nest = elementTypes(Nest(children: links, child: const _Leaf()));
      expect(multi, nest);
      expect(multi.last, _LeafElement);
    });

    test('a rebuild with the same list keeps every State beneath it', () {
      var created = 0;
      final states = <_PokableWatchState>[];
      final values = <String?>[];
      late _HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      List<SingleChildComponent> links() => [
        Provider<_Value>(
          create: (_) {
            created++;
            return const _Value('kept');
          },
        ),
        const Provider<_Other>.value(value: _Other('other')),
      ];
      Component over(List<SingleChildComponent> providers) => MultiProvider(
        providers: providers,
        child: _PokableWatch(onCreate: states.add, values: values),
      );

      final same = links();
      owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: () => over(same)),
      );
      expect(values, ['kept']);

      // The very same list, and then a new list with the same entries.
      for (final describe in [() => over(same), () => over(links())]) {
        values.clear();
        host.swap(describe);
        owner.flush();
        expect(values, isNotEmpty, reason: 'the new child was built');
        expect(values, everyElement('kept'));
        expect(states, hasLength(1));
        expect(created, 1);
      }
    });

    test('is a Nest', () {
      expect(const MultiProvider(providers: [], child: _Leaf()), isA<Nest>());
    });

    test('takes a single-child component that provides nothing', () {
      final linkValues = <String?>[];
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        MultiProvider(
          providers: [
            Provider<_Value>(create: (_) => const _Value('first')),
            _RecordingLink(linkValues),
            Provider<_Other>(create: (_) => const _Other('second')),
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(linkValues, ['first']);
      expect(values, ['first', 'second']);
    });

    test('without a child takes the leaf of the chain it stands in, and '
        'is reported alone', () {
      final values = <Object?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      const inner = MultiProvider(
        providers: [Provider<_Other>.value(value: _Other('inner'))],
      );

      owner.mountRoot(
        MultiProvider(
          providers: [
            const Provider<_Value>.value(value: _Value('outer')),
            inner,
          ],
          child: _WatchBoth(values),
        ),
      );
      expect(values, ['outer', 'inner']);

      final aloneOwner = RecordingBuildOwner();
      addTearDown(aloneOwner.dispose);
      final alone = aloneOwner.mountRoot(inner);
      expect(aloneOwner.takeErrors().single.exception, isStateError);
      Element? child;
      alone.visitChildren((element) => child = element);
      expect(child!.component, isA<ErrorComponent>());
    });
  });

  group('aspect forwarding (genesis_tree 0.3.0)', () {
    test('a Provider REJECTS an aspect', () {
      final errors = <ArgumentError>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      owner.mountRoot(
        Provider<_Value>.value(
          value: const _Value('held'),
          child: _AspectWatch(errors),
        ),
      );

      expect(errors, hasLength(1));
      expect(errors.single.name, 'aspect');
    });
  });

  group('one element on the public base', () {
    // A host whose description a test swaps, and its owner.
    ({RecordingBuildOwner owner, _HostState host, Element root}) mountHost(
      Component Function() describe,
    ) {
      late _HostState host;
      final owner = RecordingBuildOwner();
      // Every report is taken by the test that expects it.
      addTearDown(() {
        owner.dispose();
        expect(owner.errors, isEmpty);
      });
      final root = owner.mountRoot(
        _Host(onCreate: (state) => host = state, describe: describe),
      );
      return (owner: owner, host: host, root: root);
    }

    List<Element> childrenOf(Element element) {
      final children = <Element>[];
      element.visitChildren(children.add);
      return children;
    }

    for (final (kind, provider) in <(String, Provider<_Value>)>[
      (
        'created',
        Provider<_Value>(
          create: (_) => const _Value('v'),
          child: const _Leaf(),
        ),
      ),
      (
        'adopted',
        const Provider<_Value>.value(value: _Value('v'), child: _Leaf()),
      ),
    ]) {
      test('exactly one element stands between the parent and the child: '
          '$kind', () {
        final tree = mountHost(() => provider);
        final between = childrenOf(tree.root).single;
        expect(between.component, same(provider));
        expect(between, isA<InheritedProviderElement<_Value>>());
        expect(childrenOf(between).single, isA<_LeafElement>());
      });
    }

    test('create runs once across updates, and dispose once, after the states '
        'beneath, with the callback it was mounted with', () {
      final events = <String>[];
      Component Function() describe(String config) =>
          () => Provider<_Value>(
            create: (_) {
              events.add('create $config');
              return _Value(config);
            },
            dispose: (value) => events.add('$config disposes ${value.name}'),
            child: _TeardownRead(events),
          );
      final tree = mountHost(describe('first'));

      tree.host.swap(describe('second'));
      tree.owner.flush();
      expect(events, ['create first']);

      tree.owner.unmountRoot();
      expect(events, [
        'create first',
        'teardown read first',
        'first disposes first',
      ]);
    });

    test('an adopted value is disposed neither when it is replaced nor at '
        'unmount', () {
      final events = <String>[];
      final first = _DisposeSpy(events);
      final second = _DisposeSpy(events);
      Component Function() adopting(_DisposeSpy spy) =>
          () => Provider<_DisposeSpy>.value(value: spy, child: const _Leaf());
      final tree = mountHost(adopting(first));

      tree.host.swap(adopting(second));
      tree.owner.flush();
      tree.owner.unmountRoot();
      expect(events, isEmpty);
    });

    test('an equal instance is read from then on and rebuilds nobody, and an '
        'unequal one rebuilds the watcher', () {
      final values = <String?>[];
      final first = _Value(['a'].join());
      final equal = _Value(['a'].join());
      expect(equal, isNot(same(first)));
      // The same child each time: only a dependency rebuilds it.
      final child = _Watch(values);
      Component Function() adopting(_Value value) =>
          () => Provider<_Value>.value(value: value, child: child);
      final tree = mountHost(adopting(first));
      final watcher = childrenOf(childrenOf(tree.root).single).single;

      tree.host.swap(adopting(equal));
      tree.owner.flush();
      expect(watcher.context.read<_Value>(), same(equal));
      expect(values, ['a']);

      tree.host.swap(adopting(const _Value('b')));
      tree.owner.flush();
      expect(values, ['a', 'b']);
    });

    for (final (name, from, into) in <(String, Component, Component)>[
      (
        'created to .value',
        Provider<_Value?>(create: (_) => null, child: const _Leaf()),
        const Provider<_Value?>.value(value: _Value('v'), child: _Leaf()),
      ),
      (
        'created to .value(value: null)',
        Provider<_Value?>(
          create: (_) => const _Value('v'),
          child: const _Leaf(),
        ),
        const Provider<_Value?>.value(value: null, child: _Leaf()),
      ),
      (
        '.value to created',
        const Provider<_Value?>.value(value: null, child: _Leaf()),
        Provider<_Value?>(create: (_) => null, child: const _Leaf()),
      ),
    ]) {
      test('an update from $name is refused with a StateError', () {
        final tree = mountHost(() => from);
        tree.host.swap(() => into);
        tree.owner.flush();
        _expectRefusal(tree.owner, tree.root);
      });
    }

    test('a null .value updated with null rebuilds no watcher', () {
      final values = <String?>[];
      final child = _Watch(values);
      Component describe() =>
          Provider<_Value?>.value(value: null, child: child);
      final tree = mountHost(describe);
      final provider = childrenOf(tree.root).single;
      final before = provider.component;

      tree.host.poke();
      tree.owner.flush();
      expect(provider.component, isNot(same(before)));
      expect(values, [null]);
    });

    test('works standing alone and as a link of a Nest', () {
      final alone = <Object?>[];
      final linked = <Object?>[];
      mountHost(
        () => Provider<_Value>(
          create: (_) => const _Value('v'),
          child: Provider<_Other>.value(
            value: const _Other('o'),
            child: _WatchBoth(alone),
          ),
        ),
      );
      mountHost(
        () => Nest(
          children: [
            Provider<_Value>(create: (_) => const _Value('v')),
            const Provider<_Other>.value(value: _Other('o')),
          ],
          child: _WatchBoth(linked),
        ),
      );
      expect(alone, ['v', 'o']);
      expect(linked, ['v', 'o']);
    });
  });

  group('Provider.of', () {
    BuildOwner newOwner() {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      return owner;
    }

    String missOf(Object? Function() lookup) {
      try {
        lookup();
      } on StateError catch (error) {
        return error.message;
      }
      fail('the lookup did not throw');
    }

    String assertionOf(void Function(BuildContext context) lookup) {
      try {
        newOwner().mountRoot(_InitLookup(lookup));
      } on AssertionError catch (error) {
        return '${error.message}';
      }
      fail('the lookup did not fail an assertion');
    }

    test('returns the nearest value and rebuilds the element on a change', () {
      final values = <String>[];
      late _ValueHostState host;
      final owner = newOwner();
      owner.mountRoot(
        Provider<_Value>.value(
          value: const _Value('outer'),
          child: _ValueHost(
            onCreate: (state) => host = state,
            child: _Lookup(
              (context) => values.add(Provider.of<_Value>(context).name),
            ),
          ),
        ),
      );
      expect(values, ['one']);

      host.update(const _Value('two'));
      owner.flush();
      expect(values, ['one', 'two']);
    });

    test('with listen false returns the value and registers nothing', () {
      final values = <String>[];
      late _ValueHostState host;
      final owner = newOwner();
      owner.mountRoot(
        _ValueHost(
          onCreate: (state) => host = state,
          child: _Lookup(
            (context) =>
                values.add(Provider.of<_Value>(context, listen: false).name),
          ),
        ),
      );
      expect(values, ['one']);

      host.update(const _Value('two'));
      owner.flush();
      expect(values, ['one']);
    });

    for (final (kind, place) in <(String, Component Function(Component child))>[
      ('no provider', (child) => child),
      (
        'a provider that holds no value',
        (child) => Provider<_Value?>.value(value: null, child: child),
      ),
    ]) {
      test('a miss throws the error of the verb it stands for: $kind', () {
        final misses = <String>[];
        newOwner().mountRoot(
          place(
            _Lookup(
              (context) => misses.addAll([
                missOf(() => Provider.of<_Value>(context)),
                missOf(() => context.watch<_Value>()),
                missOf(() => Provider.of<_Value>(context, listen: false)),
                missOf(() => context.read<_Value>()),
              ]),
            ),
          ),
        );
        expect(misses, hasLength(4));
        expect(misses[0], misses[1]);
        expect(misses[2], misses[3]);
        expect(misses[0], contains('watch<_Value>() found no provider'));
        expect(misses[2], contains('read<_Value>() found no provider'));
        expect(misses, everyElement(contains('holds no value')));
      });

      test('a nullable type argument gives null for absence: $kind', () {
        final values = <_Value?>[];
        newOwner().mountRoot(
          place(
            _Lookup(
              (context) => values.addAll([
                Provider.of<_Value?>(context),
                Provider.of<_Value?>(context, listen: false),
              ]),
            ),
          ),
        );
        expect(values, [null, null]);
      });
    }

    test('in initState fails the assertion of watch, and reads', () {
      final message = assertionOf((context) => Provider.of<_Value>(context));
      expect(message, assertionOf((context) => context.watch<_Value>()));
      expect(message, contains('called from initState'));

      final values = <String>[];
      newOwner().mountRoot(
        Provider<_Value>.value(
          value: const _Value('ambient'),
          child: _InitLookup(
            (context) =>
                values.add(Provider.of<_Value>(context, listen: false).name),
          ),
        ),
      );
      expect(values, ['ambient']);
    });
  });
}
