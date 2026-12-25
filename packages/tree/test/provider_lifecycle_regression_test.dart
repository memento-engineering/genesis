import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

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
      return ProviderScope(
        child: Node(
          'root',
          children: [
            Node('b', children: [if (!under) proxy]),
            Provider<String>.value(
              's',
              child: Node('a', children: [if (under) proxy]),
            ),
            ?extra,
          ],
        ),
      );
    }

    // The value the proxy provides now is the only one not yet disposed.
    void expectOnlyCurrentAlive(BuildOwner owner) {
      expect(watched, same(made.last));
      expect(made.where((v) => !v.dead), [same(watched)]);
      owner.unmountRoot();
      expect(made.where((v) => !v.dead), isEmpty);
    }

    test('across a flush that threw keeps its live value', () {
      late HostState host;
      final owner = BuildOwner()
        ..mountRoot(Host(tree(under: true), (s) => host = s));
      host.show(tree(under: false, extra: const Bomb()));
      expect(owner.flush, throwsStateError);
      expect(watched, isNull);
      host.show(tree(under: true));
      owner.flush();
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
    Component tree(String s, {required bool show}) => ProviderScope(
      child: Provider<String>.value(
        s,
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
        's',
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
      's',
      key: _g,
      child: _Probe(
        onDependencies: (context) {
          context.watch<String>();
          calls++;
        },
      ),
    );
    Component tree({required bool first}) => ProviderScope(
      child: Node(
        'root',
        children: [
          Node('a', children: [if (first) moved]),
          Node('b', children: [if (!first) moved]),
        ],
      ),
    );
    late HostState host;
    final owner = BuildOwner()
      ..mountRoot(Host(tree(first: true), (s) => host = s));
    expect(calls, 1);
    host.show(tree(first: false));
    owner.flush();
    expect(calls, 2);
    // The arrival announced to the scope is delivered in a microtask.
    await Future<void>.delayed(Duration.zero);
    owner.flush();
    expect(calls, 2);
  });
}
