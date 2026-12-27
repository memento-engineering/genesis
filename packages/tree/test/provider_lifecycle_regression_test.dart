import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

const _g = GlobalValueKey<String>('g');

class _V {
  _V(this.name);
  final String name;
  bool dead = false;
  void kill() => dead = true;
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

class _Participant with TreeLifecycleParticipant {
  _Participant(this.log);
  final List<String> log;
  @override
  void dispose() => log.add('dispose participant');
}

void main() {
  group('a ProxyProvider that loses and regains its input', () {
    late List<_V> made;
    _V? watched;

    setUp(() {
      made = [];
      watched = null;
    });

    // The place without a String comes first, so that a move back to the place
    // under the provider drops the old position before it builds the new one.
    Component tree({required bool under, Component? extra}) {
      final proxy = ProxyProvider<String, _V>(
        key: _g,
        update: (_, _, _) {
          final value = _V('v${made.length + 1}');
          made.add(value);
          return value;
        },
        dispose: (v) => v.kill(),
        child: _Fn((context) {
          watched = context.watch<_V?>();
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

    // The value the proxy provides now is the only one not yet disposed.
    void expectOnlyCurrentAlive(BuildOwner owner) {
      expect(watched, same(made.last));
      expect(made.where((v) => !v.dead), [same(watched)]);
      owner.unmountRoot();
      expect(made.where((v) => !v.dead), isEmpty);
    }

    test('across a flush in which a build failed keeps its live value', () {
      late HostState host;
      final owner = RecordingBuildOwner()
        ..mountRoot(Host(tree(under: true), (s) => host = s));
      host.show(tree(under: false, extra: const Bomb()));
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(watched, isNull);
      host.show(tree(under: true));
      owner.flush();
      expect(owner.errors, isEmpty);
      expectOnlyCurrentAlive(owner);
    });

    test('before one finalize keeps its live value', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(tree(under: true));
      root.update(tree(under: false));
      expect(watched, isNull);
      root.update(tree(under: true));
      expect(watched!.dead, isFalse);
      // The watcher is dirty, so finalizeTree() would wait for this flush.
      owner.flush();
      expectOnlyCurrentAlive(owner);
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

  test('a failed mount disposes a LifecycleProvider participant after the '
      'states beneath it', () {
    final log = <String>[];
    expect(
      () => BuildOwner().mountRoot(
        Node(
          'root',
          children: [
            LifecycleProvider<_Participant>(
              create: () => _Participant(log),
              child: Node('n', children: [_Logged('s', log)]),
            ),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(log, ['init s', 'dispose s', 'dispose participant']);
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
