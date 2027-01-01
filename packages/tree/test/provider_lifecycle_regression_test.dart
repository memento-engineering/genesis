import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

const _g = GlobalValueKey<String>('g');

class _V {
  _V(this.name);
  final String name;
  int kills = 0;
  bool get dead => kills > 0;
  void kill() => kills++;
}

/// A State whose hooks are callbacks.
class _Probe extends StatefulComponent {
  const _Probe({this.onDependencies, this.onDispose});
  final void Function(BuildContext context)? onDependencies;
  final void Function()? onDispose;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void didChangeDependencies() => component.onDependencies?.call(context);
  @override
  void dispose() => component.onDispose?.call();
  @override
  Component build(BuildContext context) => const Leaf('probe');
}

/// Throws `StateError('bomb')` from `initState`, so no element between it and
/// the one above holds the error.
class _InitBomb extends StatefulComponent {
  const _InitBomb();
  @override
  State<_InitBomb> createState() => _InitBombState();
}

class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');
  @override
  Component build(BuildContext context) => const Leaf('never');
}

class _Fn extends StatelessComponent {
  const _Fn(this.fn);
  final Component Function(BuildContext context) fn;
  @override
  Component build(BuildContext context) => fn(context);
}

class _Hook extends HookComponent {
  const _Hook(this.fn);
  final Component Function(HookBuildContext context) fn;
  @override
  Component build(HookBuildContext context) => fn(context);
}

/// Logs `init` and `dispose` under [name].
class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component build(BuildContext context) => const Leaf('logged');
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

/// A notifier the tree drives, which logs its disposal.
class _Located extends StateNotifier<int> with LocatorMixin {
  _Located(this.log) : super(0);
  final List<String> log;
  @override
  void dispose() {
    log.add('dispose notifier');
    super.dispose();
  }
}

void main() {
  group('a ProxyProvider that loses its input and finds it again', () {
    late List<_V> made;
    late List<_V?> previous;
    // Whether the first value was live in each build of the watcher.
    late List<bool> firstLive;
    _V? watched;

    setUp(() {
      made = [];
      previous = [];
      firstLive = [];
      watched = null;
    });

    _V makeNew() {
      final value = _V('v${made.length + 1}');
      made.add(value);
      return value;
    }

    // The place without a String comes first, so that a move back to the place
    // under the provider drops the old position before it builds the new one.
    Component tree({
      required bool under,
      Component? extra,
      _V Function()? make,
      _V Function()? create,
    }) {
      final proxy = ProxyProvider<String, _V>(
        key: _g,
        create: create == null ? null : (_) => create(),
        update: (_, _, last) {
          previous.add(last);
          return (make ?? makeNew)();
        },
        dispose: (v) => v.kill(),
        child: _Fn((context) {
          watched = context.watch<_V?>();
          if (made.isNotEmpty) firstLive.add(!made.first.dead);
          return const Leaf('w');
        }),
      );
      return Node(
        'root',
        children: [
          Node('b', children: [if (!under) proxy]),
          Provider<String>.value(
            value: 's',
            child: Node('a', children: [if (under) proxy]),
          ),
          ?extra,
        ],
      );
    }

    // After the flush that finished: a second value took the place of the
    // first, and the one the proxy provides is the only one not disposed.
    void expectOnlyCurrentAlive(BuildOwner owner) {
      expect(previous, [null, null]);
      expect(made, hasLength(2));
      expect(made.first.dead, isTrue);
      expect(watched, same(made.last));
      expect(made.where((v) => !v.dead), [same(watched)]);
      owner.unmountRoot();
      expect([for (final v in made) v.kills], [1, 1]);
    }

    test('across a flush in which a build failed makes a new value, and the '
        'first is disposed when that flush has ended', () {
      late HostState host;
      final owner = RecordingBuildOwner()
        ..mountRoot(Host(tree(under: true), (s) => host = s));
      host.show(tree(under: false, extra: const Bomb()));
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(watched, isNull);
      expect(made.single.kills, 1);
      expect(firstLive, [true, true], reason: 'live until the flush ended');
      host.show(tree(under: true));
      owner.flush();
      expect(owner.errors, isEmpty);
      expectOnlyCurrentAlive(owner);
    });

    test('before one finalize makes a new value, and the first is disposed '
        'when the flush has ended', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(tree(under: true));
      root.update(tree(under: false));
      expect(watched, isNull);
      root.update(tree(under: true));
      expect(made, hasLength(2));
      expect(made.first.dead, isFalse);
      expect(firstLive, everyElement(isTrue));
      // The watcher is dirty, so finalizeTree() would wait for this flush.
      owner.flush();
      expectOnlyCurrentAlive(owner);
    });

    test('and whose update returns the identical value keeps it', () {
      final only = _V('only');
      final owner = BuildOwner();
      Component place({required bool under}) =>
          tree(under: under, make: () => only);
      final root = owner.mountRoot(place(under: true));
      root.update(place(under: false));
      expect(watched, isNull);
      root.update(place(under: true));
      owner.flush();
      expect(previous, [null, null]);
      expect(watched, same(only));
      expect(only.kills, 0);
      owner.unmountRoot();
      expect(only.kills, 1);
    });

    // The first update provides [seed], the created value, which is then lost
    // and, by the call returned, made again before its disposal has run.
    // [second] is the second update.
    (RecordingBuildOwner, void Function() find) loseCreated(
      _V seed,
      _V Function() second,
    ) {
      Component place({required bool under}) => tree(
        under: under,
        create: () => seed,
        make: () => previous.length == 1 ? seed : second(),
      );
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(place(under: true));
      expect(watched, same(seed));
      root.update(place(under: false));
      expect(watched, isNull);
      return (owner, () => root.update(place(under: true)));
    }

    test('and whose create returns the lost value again disposes it once, '
        'when the flush has ended', () {
      final seed = _V('seed');
      final (owner, find) = loseCreated(seed, makeNew);
      find();
      expect(owner.errors, isEmpty);
      expect(previous, [same(seed), same(seed)]);
      expect(seed.kills, 0, reason: 'a state may keep it until the flush ends');
      owner.flush();
      expect(seed.kills, 1);
      expect(watched, same(made.single));
      owner.unmountRoot();
      expect([seed.kills, made.single.kills], [1, 1]);
    });

    test('and whose create returns the lost value again disposes it once when '
        'no update takes it before the unmount', () {
      final seed = _V('seed');
      final (owner, find) = loseCreated(seed, () => throw StateError('update'));
      // The proxy holds the error, and the next call to the owner reports it.
      find();
      expect(previous, [same(seed), same(seed)]);
      expect(seed.kills, 0);
      owner.unmountRoot();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(seed.kills, 1);
    });
  });

  group('a ProxyProvider whose create returns the lost value again and whose '
      'update then throws', () {
    late List<_V> made;
    late List<_V?> previous;
    _V? watched;
    // What the update returns on 3, when it is not the previous value.
    _V? onThree;

    setUp(() {
      made = [];
      previous = [];
      watched = null;
      onThree = null;
    });

    // Takes the input through 1, null and 2 before one flush, and flushes.
    (RecordingBuildOwner, void Function(int? input) show) failAtTwo(
      _V Function() create,
    ) {
      Component tree(int? input) => Provider<int?>.value(
        value: input,
        child: ProxyProvider<int, _V>(
          create: (_) {
            final value = create();
            made.add(value);
            return value;
          },
          update: (_, input, last) {
            previous.add(last);
            if (input == 2) throw StateError('update');
            return (input == 3 ? onThree : null) ?? last!;
          },
          dispose: (v) => v.kill(),
          child: _Fn((context) {
            watched = context.watch<_V?>();
            return const Leaf('w');
          }),
        ),
      );
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(tree(1));
      root.update(tree(null));
      root.update(tree(2));
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(made, hasLength(2));
      expect(previous, [same(made.first), same(made.last)]);
      return (owner, (input) => root.update(tree(input)));
    }

    test('keeps it live across the flush, without a retry, for the next '
        'update, and disposes it once at unmount', () {
      final seed = _V('seed');
      final (owner, show) = failAtTwo(() => seed);
      expect(seed.kills, 0);
      owner.flush();
      expect(owner.errors, isEmpty);
      expect(previous, hasLength(2));
      expect(seed.kills, 0);
      show(3);
      expect(previous.last, same(seed));
      expect(seed.kills, 0);
      owner.flush();
      expect(owner.errors, isEmpty);
      expect(watched, same(seed));
      expect(made, hasLength(2));
      expect(seed.kills, 0);
      owner.unmountRoot();
      expect(seed.kills, 1);
    });

    test('disposes it once at an unmount right after that flush', () {
      final seed = _V('seed');
      final (owner, _) = failAtTwo(() => seed);
      owner.unmountRoot();
      expect(seed.kills, 1);
    });

    test('disposes it at once when the next update returns another value', () {
      final seed = _V('seed');
      final other = onThree = _V('other');
      final (owner, show) = failAtTwo(() => seed);
      expect(seed.kills, 0);
      show(3);
      expect(previous.last, same(seed));
      expect(seed.kills, 1);
      owner.flush();
      expect(watched, same(other));
      owner.unmountRoot();
      expect([seed.kills, other.kills], [1, 1]);
    });

    test('disposes a lost value that create did not return again once, when '
        'the flush has ended', () {
      final (owner, _) = failAtTwo(() => _V('v${made.length + 1}'));
      expect([for (final v in made) v.kills], [1, 0]);
      owner.unmountRoot();
      expect([for (final v in made) v.kills], [1, 1]);
    });
  });

  test('a State dropped in the flush that replaces a proxy value disposes '
      'with a live handle', () {
    var n = 0;
    _V? handle;
    bool? deadAtDispose;
    Component tree(String s, {required bool show}) => Provider<String>.value(
      value: s,
      child: ProxyProvider<String, _V>(
        update: (_, _, _) => _V('v${++n}'),
        dispose: (v) => v.kill(),
        child: Node(
          'box',
          children: [
            if (show)
              _Probe(
                onDependencies: (context) => handle = context.watch<_V>(),
                onDispose: () => deadAtDispose = handle!.dead,
              ),
          ],
        ),
      ),
    );
    late HostState host;
    final owner = BuildOwner()
      ..mountRoot(Host(tree('1', show: true), (s) => host = s));
    host.show(tree('2', show: false));
    owner.flush();

    expect(n, 2);
    expect(deadAtDispose, isFalse);
    // The replaced value is disposed once the flush is over.
    expect(handle!.dead, isTrue);
  });

  group('a pending useEffect', () {
    var ran = 0;
    // Where the effect's element is: under 'a', under 'b', or nowhere.
    Component tree(String? under) {
      final hook = Node(
        'm',
        key: _g,
        children: [
          _Hook((context) {
            context.useEffect(() {
              ran++;
              context.read<String>();
              return null;
            }, const []);
            return const Leaf('h');
          }),
        ],
      );
      return Provider<String>.value(
        value: 's',
        child: Node(
          'root',
          children: [
            Node('a', children: [if (under == 'a') hook]),
            Node('b', children: [if (under == 'b') hook]),
          ],
        ),
      );
    }

    setUp(() => ran = 0);

    test('does not run on a dropped element', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final owner = BuildOwner();
        owner.onNeedsFlush = () => scheduleMicrotask(owner.flush);
        final root = owner.mountRoot(tree('a'));
        // Dropped before the effect's microtask has run.
        root.update(tree(null));
        await Future<void>.delayed(Duration.zero);
      }, (error, _) => errors.add(error));
      expect(errors, isEmpty);
      expect(ran, 0);
    });

    test('runs once after its element is taken back', () async {
      final owner = BuildOwner();
      final root = owner.mountRoot(tree('a'));
      root.update(tree(null));
      // The effect's microtask finds the element out of the tree.
      await Future<void>.delayed(Duration.zero);
      expect(ran, 0);

      root.update(tree('b'));
      await Future<void>.delayed(Duration.zero);
      expect(ran, 1);
      owner.finalizeTree();
      await Future<void>.delayed(Duration.zero);
      expect(ran, 1);
    });
  });

  test('a move of a provider with its watcher runs didChangeDependencies '
      'once', () async {
    var calls = 0;
    final moved = Provider<String>.value(
      value: 's',
      key: _g,
      child: _Probe(
        onDependencies: (context) {
          context.watch<String>();
          calls++;
        },
      ),
    );
    Component tree({required bool first}) => Node(
      'root',
      children: [
        Node('a', children: [if (first) moved]),
        Node('b', children: [if (!first) moved]),
      ],
    );
    late HostState host;
    final owner = BuildOwner()
      ..mountRoot(Host(tree(first: true), (s) => host = s));
    expect(calls, 1);
    host.show(tree(first: false));
    owner.flush();
    expect(calls, 2);
    // Nothing arrives later, in a microtask either.
    await Future<void>.delayed(Duration.zero);
    owner.flush();
    expect(calls, 2);
  });

  test('a failed mountRoot disposes a proxy value replaced during the '
      'mount', () {
    final disposed = <String>[];
    expect(
      () => BuildOwner().mountRoot(
        Node(
          'root',
          children: [
            Provider<int>.value(
              value: 1,
              child: ProxyProvider<int, _V>(
                create: (_) => _V('seed'),
                update: (_, value, _) => _V('v$value'),
                dispose: (v) => disposed.add(v.name),
                child: const Leaf('l'),
              ),
            ),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(disposed, unorderedEquals(['seed', 'v1']));
  });

  test('a proxy value replaced by a direct update is live in '
      'didChangeDependencies when finalizeTree runs before the flush', () {
    final log = <String>[];
    _V? kept;
    // One instance, so the update does not rebuild it by itself.
    final kid = _Probe(
      onDependencies: (context) {
        final old = kept;
        if (old != null) log.add('${old.name} disposed=${old.dead}');
        kept = context.watch<_V>();
      },
    );
    Component tree(int n) => Provider<int>.value(
      value: n,
      child: ProxyProvider<int, _V>(
        update: (_, value, _) => _V('v$value'),
        dispose: (v) => v.kill(),
        child: kid,
      ),
    );
    final owner = BuildOwner();
    final root = owner.mountRoot(tree(1));
    root.update(tree(2));
    owner.finalizeTree();
    owner.flush();
    expect(log, ['v1 disposed=false']);
  });

  test('a failed mount disposes a created LocatorMixin notifier exactly once, '
      'after the states beneath it', () {
    final log = <String>[];
    final owner = BuildOwner();
    expect(
      () => owner.mountRoot(
        Node(
          'root',
          children: [
            StateNotifierProvider<_Located, int>(
              create: (_) => _Located(log),
              child: Node('n', children: [_Logged('s', log)]),
            ),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(log, ['init s', 'dispose s', 'dispose notifier']);
    owner.dispose();
    expect(log, ['init s', 'dispose s', 'dispose notifier']);
  });

  test('replaced values of chained proxies are disposed inner before '
      'outer', () {
    final log = <String>[];
    Component tree(int n) => Provider<int>.value(
      value: n,
      child: Nest(
        children: [
          ProxyProvider<int, _V>(
            update: (_, value, _) => _V('outer$value'),
            dispose: (v) {
              v.kill();
              log.add(v.name);
            },
          ),
          ProxyProvider<_V, List<_V>>(
            update: (_, value, _) => [value],
            dispose: (l) => log.add(
              'inner(${l.single.name}) outer disposed=${l.single.dead}',
            ),
          ),
        ],
        child: const Leaf('l'),
      ),
    );
    late HostState host;
    final owner = BuildOwner()..mountRoot(Host(tree(1), (s) => host = s));
    host.show(tree(2));
    owner.flush();
    expect(log, ['inner(outer1) outer disposed=false', 'outer1']);
  });
}
