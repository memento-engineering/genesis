// ignore_for_file: invalid_use_of_protected_member
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

const _k = GlobalValueKey('K');
const _k2 = GlobalValueKey('K2');

/// Records its lifecycle into [log].
final class _T extends StatefulComponent {
  const _T(this.log, {this.failInit = false, super.key});
  final List<String> log;
  final bool failInit;
  @override
  State<_T> createState() => _TState();
}

final class _TState extends State<_T> {
  void touch() => setState(() {});
  @override
  void initState() {
    component.log.add('init');
    if (component.failInit) throw StateError('bomb');
    component.log.add('init ok');
  }

  @override
  void deactivate() => component.log.add('deactivate');
  @override
  void activate() => component.log.add('activate');
  @override
  Component build(BuildContext context) {
    component.log.add('build');
    return const Leaf('leaf');
  }

  @override
  void dispose() => component.log.add('dispose');
}

final class _Frame extends SingleChildStatelessComponent {
  const _Frame({super.key});
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
}

final class _Reader extends StatelessComponent {
  const _Reader(this.seen);
  final List<String> seen;
  @override
  Component build(BuildContext context) {
    seen.add(context.watch<String>());
    return const Leaf('read');
  }
}

/// Two single slots, each reconciled with updateChild.
final class _Two extends Component {
  const _Two(this.a, this.b);
  final Component? a;
  final Component? b;
  @override
  _TwoElement createElement() => _TwoElement(this);
}

final class _TwoElement extends Element {
  _TwoElement(_Two super.component);
  Element? a;
  Element? b;
  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    final two = component as _Two;
    a = updateChild(a, two.a, 'a');
    b = updateChild(b, two.b, 'b');
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    if (a case final a?) visitor(a);
    if (b case final b?) visitor(b);
  }

  @override
  void forgetChild(Element child) {
    if (identical(a, child)) a = null;
    if (identical(b, child)) b = null;
    super.forgetChild(child);
  }
}

Node _lr(List<Component> l, List<Component> r) => Node(
  'root',
  children: [
    Node('l', key: const ValueKey('l'), children: l),
    Node('r', key: const ValueKey('r'), children: r),
  ],
);

Element _named(Element root, String name) => elementsWhere(root, (e) {
  final c = e.component;
  return c is Node && c.name == name;
}).single;

List<Element> _keyed(Element root, Key key) =>
    elementsWhere(root, (e) => e.key == key);

List<Element> _tracked(Element root) =>
    elementsWhere(root, (e) => e.component is _T);

final _throwsDuplicate = throwsA(
  isA<StateError>().having(
    (e) => e.message,
    'message',
    contains('Duplicate GlobalKey'),
  ),
);

final _throwsBomb = throwsA(
  isA<StateError>().having((e) => e.message, 'message', 'bomb'),
);

void main() {
  late BuildOwner owner;
  setUp(() => owner = BuildOwner());

  group('a Nest link that carries a GlobalKey mounts', () {
    test('a stateless link', () {
      final root = owner.mountRoot(
        const Nest(
          children: [_Frame(key: _k)],
          child: Leaf('leaf'),
        ),
      );
      final link = _keyed(root, _k).single;
      expect(link.active, isTrue);
      expect(elementsWhere(link, (e) => e.component is Leaf), hasLength(1));
    });

    test('a provider link', () {
      final seen = <String>[];
      final root = owner.mountRoot(
        Nest(
          children: [Provider<String>.value('v', key: _k)],
          child: _Reader(seen),
        ),
      );
      expect(_keyed(root, _k).map((e) => e.active), [true]);
      expect(seen, ['v']);
    });
  });

  group('an element taken by key when the taking parent\'s reconcile then '
      'throws', () {
    for (final moved in [false, true]) {
      test(
        moved
            ? 'leaves the tree and is disposed once'
            : 'stays where it is when it was not moved',
        () {
          final log = <String>[];
          late HostState host;
          final t = _T(log, key: _k);
          final root = owner.mountRoot(
            Host(moved ? _lr([t], []) : _lr([], [t]), (s) => host = s),
          );
          host.show(_lr([], [_T(log, key: _k), const Bomb()]));
          expect(owner.flush, _throwsBomb);
          owner.flush();

          expect(_tracked(root), hasLength(moved ? 0 : 1));
          expect(log.where((l) => l == 'dispose'), hasLength(moved ? 1 : 0));

          owner.unmountRoot();
          expect(log.where((l) => l == 'dispose'), hasLength(1));
          expect(log.where((l) => l == 'init'), hasLength(1));
        },
      );
    }

    test('does not pass its state to a later root', () {
      final log = <String>[];
      late HostState host;
      owner.mountRoot(Host(_lr([_T(log, key: _k)], const []), (s) => host = s));
      host.show(_lr(const [], [_T(log, key: _k), const Bomb()]));
      expect(owner.flush, _throwsBomb);
      owner.unmountRoot();
      expect(log.where((l) => l == 'dispose'), hasLength(1));

      final fresh = <String>[];
      owner.mountRoot(Node('fresh', children: [_T(fresh, key: _k)]));
      expect(fresh, ['init', 'init ok', 'build']);
    });
  });

  group('a keyed element left inactive by a pass that threw is held by one '
      'parent once another takes it', () {
    for (final takerFirst in [false, true]) {
      test(takerFirst ? 'the taker built first' : 'the taker built second', () {
        final log = <String>[];
        late HostState a;
        late HostState b;
        final ha = Host(_T(log, key: _k), (s) => a = s);
        final hb = Host(const Leaf('empty'), (s) => b = s);
        final root = owner.mountRoot(
          Node('root', children: takerFirst ? [hb, ha] : [ha, hb]),
        );
        final original = _tracked(root).single;
        final taker = elementsWhere(
          root,
          (e) => identical(e.component, hb),
        ).single;

        a.show(const Bomb());
        expect(owner.flush, _throwsBomb);
        b.show(_T(log, key: _k));
        owner.flush();
        expect(_tracked(root), [same(original)]);
        expect(_tracked(taker), [same(original)]);

        a.show(const Leaf('gone'));
        owner.flush();
        expect(_tracked(root), [same(original)]);
        expect(original.active, isTrue);
        expect(log.where((l) => l == 'init'), hasLength(1));
        expect(log, isNot(contains('dispose')));
      });
    }
  });

  test('a key taken out of a subtree that then comes back unchanged is a '
      'duplicate', () {
    final log = <String>[];
    final s = Node(
      'S',
      key: _k2,
      children: [_T(log, key: _k)],
    );
    Node tree(List<Component> l, List<Component> m, List<Component> r) => Node(
      'root',
      children: [
        Node('l', key: const ValueKey('l'), children: l),
        Node('m', key: const ValueKey('m'), children: m),
        Node('r', key: const ValueKey('r'), children: r),
      ],
    );
    late HostState host;
    owner.mountRoot(Host(tree([s], [], []), (h) => host = h));
    host.show(tree([], [_T(log, key: _k)], [s]));
    expect(owner.flush, _throwsDuplicate);
  });

  group('a keyed component moves without a duplicate error', () {
    const keyed = Leaf('t', key: _k);

    // Moves the keyed leaf to [place] by [move] and checks that it is the
    // same element, held there and nowhere else.
    void expectMoved(Element root, String place, void Function() move) {
      final element = _keyed(root, _k).single;
      move();
      owner.finalizeTree();
      expect(_keyed(root, _k), [same(element)]);
      expect(_keyed(_named(root, place), _k), [same(element)]);
      expect(element.active, isTrue);
    }

    test('in one direct update', () {
      final root = owner.mountRoot(_lr([], [keyed]));
      expectMoved(root, 'l', () => root.update(_lr([keyed], [])));
    });

    test('in a direct update that follows one that dropped nothing', () {
      var announced = 0;
      owner.onNeedsFlush = () => announced++;
      final root = owner.mountRoot(_lr([], [keyed]));
      root.update(_lr([], [keyed]));
      expect(announced, 0);
      expectMoved(root, 'l', () => root.update(_lr([keyed], [])));
    });

    test('away and back in two direct updates', () {
      final root = owner.mountRoot(_lr([keyed], []));
      expectMoved(root, 'l', () {
        root.update(_lr([], [keyed]));
        root.update(_lr([keyed], []));
      });
      expect(owner.flush(), isEmpty);
    });

    test('in a flush that follows a direct update', () {
      late HostState host;
      Component config() => Host(_lr([], [keyed]), (s) => host = s);
      final root = owner.mountRoot(config());
      root.update(config());
      expectMoved(root, 'l', () {
        host.show(_lr([keyed], []));
        owner.flush();
      });
    });
  });

  group('an element that moved deeper is not built once it is dropped', () {
    for (final (name, markedFirst) in [
      ('marked before and after the move', true),
      ('marked only after the move', false),
    ]) {
      test(name, () {
        final log = <String>[];
        Component a() => Node('A', key: _k, children: [_T(log)]);
        late HostState z;
        final root = owner.mountRoot(
          Node(
            'root',
            children: [
              Node('L', children: [a()]),
              Node(
                'p',
                children: [
                  Node('q', children: [Host(const Node('R'), (s) => z = s)]),
                ],
              ),
            ],
          ),
        );
        final e = _tracked(root).single as StatefulElement;
        final host = elementsWhere(root, (e) => e.component is Host).single;
        final l = _named(root, 'L');
        final r = _named(root, 'R');
        final depthBefore = e.depth;
        if (markedFirst) (e.state as _TState).touch();
        z.show(const Leaf('nothing'));
        l
          ..update(Node('L', children: [a()]))
          ..update(const Node('L'));
        r.update(Node('R', children: [a()]));
        expect(e.depth, greaterThan(depthBefore));
        (e.state as _TState).touch();
        log.clear();

        // The host is above the moved element, so it builds first and drops
        // it.
        expect(owner.flush(), [same(host)]);
        expect(log, ['deactivate', 'dispose']);
        expect(e.mounted, isFalse);
      });
    }
  });

  test('a component placed inside the subtree of the element that holds its '
      'key throws, whatever the types', () {
    expect(
      () => owner.mountRoot(
        const Node(
          'root',
          key: _k,
          children: [
            Leaf('x', key: _k),
            Leaf('y'),
          ],
        ),
      ),
      _throwsDuplicate,
    );
    // The failed mount left no root and no key behind.
    final root = owner.mountRoot(const Leaf('z', key: _k));
    expect(root.active, isTrue);
  });

  group('one key in two slots of the same parent', () {
    test('throws from the direct update that places it', () {
      final log = <String>[];
      final root = owner.mountRoot(const _Two(null, null));
      expect(
        () => root.update(_Two(_T(log, key: _k), _T(log, key: _k))),
        _throwsDuplicate,
      );
    });

    test('throws from mountRoot, which leaves nothing mounted', () {
      final log = <String>[];
      expect(
        () => owner.mountRoot(_Two(_T(log, key: _k), _T(log, key: _k))),
        _throwsDuplicate,
      );
      expect(log.where((l) => l == 'init'), hasLength(1));
      expect(log.where((l) => l == 'dispose'), hasLength(1));
    });
  });

  group('a keyed component whose first mount threw', () {
    late List<String> log;
    late HostState host;
    late Element root;

    setUp(() {
      log = [];
      root = owner.mountRoot(Host(const Node('p'), (s) => host = s));
      host.show(Node('p', children: [_T(log, key: _k, failInit: true)]));
      expect(owner.flush, _throwsBomb);
    });

    test('is mounted afresh by a retry', () {
      host.show(Node('p', children: [_T(log, key: _k)]));
      owner.flush();

      expect(_tracked(root).map((e) => e.active), [true]);
      expect(log.where((l) => l == 'init'), hasLength(2));
      expect(log.where((l) => l == 'init ok'), hasLength(1));
      expect(log.where((l) => l == 'build'), hasLength(1));
      expect(log.where((l) => l == 'dispose'), hasLength(1));
    });

    test('leaves its key free for a component of another type', () {
      host.show(const Node('p', children: [Leaf('x', key: _k)]));
      owner.flush();

      final element = _keyed(root, _k).single;
      expect(element, isA<LeafElement>());
      expect(element.active, isTrue);
      expect(log.where((l) => l == 'dispose'), hasLength(1));
    });
  });

  test('a key used once is not a duplicate after a flush that threw', () {
    Component box(String name) => Node(
      name,
      key: ValueKey(name),
      children: const [Leaf('k', key: _k)],
    );
    late HostState host;
    final root = owner.mountRoot(
      Host(Node('root', children: [box('old')]), (s) => host = s),
    );
    host.show(
      Node(
        'root',
        children: [
          Node('wrap', children: [box('new'), const Bomb()]),
        ],
      ),
    );
    expect(owner.flush, _throwsBomb);
    host.show(Node('root', children: [box('old')]));
    owner.flush();

    final element = _keyed(root, _k).single;
    expect(element.active, isTrue);
    expect(_keyed(_named(root, 'old'), _k), [same(element)]);
  });
}
