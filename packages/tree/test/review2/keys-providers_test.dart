// Reproductions of review findings on global keys, providers and hooks.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import '../src/fixtures.dart';

/// A stateful component that logs its life and shows [child].
class S extends StatefulComponent {
  const S(this.name, this.log, {this.child = const Leaf('leaf'), super.key});
  final String name;
  final List<String> log;
  final Component child;
  @override
  State<S> createState() => _SState();
}

class _SState extends State<S> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component build(BuildContext context) => component.child;
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

/// Another type, for a type swap under one key.
class S2 extends StatelessComponent {
  const S2({this.child = const Leaf('leaf2'), super.key});
  final Component child;
  @override
  Component build(BuildContext context) => child;
}

class Link extends SingleChildStatefulComponent {
  const Link(this.name, this.log, {super.key});
  final String name;
  final List<String> log;
  @override
  SingleChildState<Link> createState() => _LinkState();
}

class _LinkState extends SingleChildState<Link> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

class V {
  V(this.name);
  final String name;
  bool disposed = false;
}

class Kid extends StatefulComponent {
  const Kid(this.log);
  final List<String> log;
  @override
  State<Kid> createState() => _KidState();
}

class _KidState extends State<Kid> {
  V? kept;
  @override
  void didChangeDependencies() {
    final old = kept;
    if (old != null) component.log.add('${old.name} disposed=${old.disposed}');
    kept = context.watch<V>();
  }

  @override
  Component build(BuildContext context) => const Leaf('kid');
}

class Participant with TreeLifecycleParticipant {
  Participant(this.log);
  final List<String> log;
  @override
  void dispose() => log.add('dispose participant');
}

class Hooked extends HookComponent {
  const Hooked(this.onBuild);
  final Component Function(HookBuildContext context) onBuild;
  @override
  Component build(HookBuildContext context) => onBuild(context);
}

final throwsBomb = throwsA(
  isA<StateError>().having((e) => e.message, 'message', 'bomb'),
);
final throwsDuplicateKey = throwsA(
  isA<StateError>().having(
    (e) => e.message,
    'message',
    contains('Duplicate GlobalKey'),
  ),
);

int holdersOf(Element root, GlobalKey key) =>
    elementsWhere(root, (e) => e.key == key).length;

void main() {
  late BuildOwner owner;
  late List<String> log;
  setUp(() {
    owner = BuildOwner();
    log = [];
  });

  test('a failed mount of another type under a held GlobalKey leaves the key '
      'with its holder, so the next duplicate is reported', () {
    final g = GlobalKey();
    late HostState q;
    final root = owner.mountRoot(
      Node(
        'r',
        children: [
          Node('p', children: [S('s', log, key: g)]),
          Host(const Node('q'), (s) => q = s),
        ],
      ),
    );
    q.show(
      Node(
        'q',
        children: [S2(key: g, child: const Bomb())],
      ),
    );
    expect(owner.flush, throwsBomb);
    expect(holdersOf(root, g), 1);
    q.show(Node('q', children: [S('s', log, key: g)]));
    expect(owner.flush, throwsDuplicateKey);
  });

  test(
    'a failed mountRoot disposes a proxy value replaced during the mount',
    () {
      expect(
        () => owner.mountRoot(
          Provider<int>.value(
            1,
            child: ProxyProvider<int, V>(
              create: (_) => V('seed'),
              update: (_, value, _) => V('v$value'),
              dispose: (v) => log.add(v.name),
              child: const Bomb(),
            ),
          ),
        ),
        throwsBomb,
      );
      expect(log, unorderedEquals(['seed', 'v1']));
    },
  );

  test('a parent that lost its keyed child in a flush that threw is reported '
      'by the flush that succeeds', () {
    final g = GlobalKey();
    late HostState q;
    late HostState z;
    owner.mountRoot(
      Node(
        'r',
        children: [
          Node('p', children: [S('s', log, key: g)]),
          Host(const Node('q'), (s) => q = s),
          Host(const Leaf('z'), (s) => z = s),
        ],
      ),
    );
    q.show(Node('q', children: [S('s', log, key: g)]));
    z.show(const Bomb());
    expect(owner.flush, throwsBomb);
    z.show(const Leaf('z'));
    expect(owner.flush, throwsDuplicateKey);
  });

  group('a type swap under a GlobalKey undone before the finalize', () {
    late GlobalKey g;
    late NodeElement q;
    setUp(() {
      g = GlobalKey();
      final root =
          owner.mountRoot(
                Node(
                  'r',
                  children: [
                    Node('p', children: [S('s', log, key: g)]),
                    const Node('q'),
                  ],
                ),
              )
              as NodeElement;
      q = root.children[1] as NodeElement;
      q.update(Node('q', children: [S2(key: g)]));
      q.update(const Node('q'));
    });

    test('is not reported as a duplicate', () {
      expect(owner.flush, returnsNormally);
    });

    test(
      'leaves the key with its holder, so a later duplicate is reported',
      () {
        try {
          owner.flush();
        } on StateError catch (_) {}
        expect(() {
          q.update(Node('q', children: [S('s', log, key: g)]));
          owner.flush();
        }, throwsDuplicateKey);
      },
    );
  });

  test('finalizeTree after a direct update keeps a keyed link that a pending '
      'rebuild takes', () {
    final a = Link('a', log, key: GlobalKey());
    final b = Link('b', log, key: GlobalKey());
    final root = owner.mountRoot(
      Nest(children: [a, b], child: const Leaf('l')),
    );
    log.clear();
    root.update(Nest(children: [b, a], child: const Leaf('l')));
    owner.finalizeTree();
    owner.flush();
    expect(log, isEmpty);
  });

  test('finalizeTree does not report a parent whose pending rebuild drops the '
      'key', () {
    final g = GlobalKey();
    late HostState p;
    final root =
        owner.mountRoot(
              Node(
                'r',
                children: [
                  Host(
                    Node('p', children: [S('s', log, key: g)]),
                    (s) => p = s,
                  ),
                  const Node('q'),
                ],
              ),
            )
            as NodeElement;
    p.show(const Node('p'));
    root.children[1].update(Node('q', children: [S('s', log, key: g)]));
    expect(owner.finalizeTree, returnsNormally);
    owner.flush();
    expect(log, ['init s']);
  });

  test('a proxy value replaced by a direct update is live in '
      'didChangeDependencies when finalizeTree runs before the flush', () {
    final kid = Kid(log);
    Component tree(int n) => Provider<int>.value(
      n,
      child: ProxyProvider<int, V>(
        update: (_, value, _) => V('v$value'),
        dispose: (v) => v.disposed = true,
        child: kid,
      ),
    );
    final root = owner.mountRoot(tree(1));
    root.update(tree(2));
    owner.finalizeTree();
    owner.flush();
    expect(log, ['v1 disposed=false']);
  });

  test('a failed mount disposes a LifecycleProvider participant after the '
      'states beneath it', () {
    expect(
      () => owner.mountRoot(
        LifecycleProvider<Participant>(
          create: () => Participant(log),
          child: Node('n', children: [S('s', log), const Bomb()]),
        ),
      ),
      throwsBomb,
    );
    expect(log, ['init s', 'dispose s', 'dispose participant']);
  });

  test(
    'replaced values of chained proxies are disposed inner before outer',
    () {
      Component tree(int n) => Provider<int>.value(
        n,
        child: Nest(
          children: [
            ProxyProvider<int, V>(
              update: (_, value, _) => V('outer$value'),
              dispose: (v) {
                v.disposed = true;
                log.add(v.name);
              },
            ),
            ProxyProvider<V, List<V>>(
              update: (_, value, _) => [value],
              dispose: (l) => log.add(
                'inner(${l.single.name}) outer disposed=${l.single.disposed}',
              ),
            ),
          ],
          child: const Leaf('l'),
        ),
      );
      late HostState host;
      owner.mountRoot(Host(tree(1), (s) => host = s));
      host.show(tree(2));
      owner.flush();
      expect(log, ['inner(outer1) outer disposed=false', 'outer1']);
    },
  );

  test('an effect that removes its element stops the later effects, and every '
      'cleanup returned is run', () async {
    late Element root;
    root = owner.mountRoot(
      Node(
        'r',
        children: [
          Hooked((context) {
            context.useEffect(() {
              log.add('e1');
              root.update(const Node('r'));
              owner.flush();
              return () => log.add('c1');
            }, const []);
            context.useEffect(() {
              log.add('e2 mounted=${context.mounted}');
              return () => log.add('c2');
            }, const []);
            return const Leaf('l');
          }),
        ],
      ),
    );
    await pumpEventQueue();
    expect(log, ['e1', 'c1']);
  });

  test('a StateCell can be set after a HookComponent build that threw', () {
    late StateCell<int> cell;
    owner.mountRoot(
      Hooked((context) {
        cell = context.useState(0);
        if (cell.value == 1) throw StateError('bomb');
        return const Leaf('l');
      }),
    );
    cell.value = 1;
    expect(owner.flush, throwsBomb);
    expect(() => cell.value = 2, returnsNormally);
    expect(owner.flush, returnsNormally);
  });
}
