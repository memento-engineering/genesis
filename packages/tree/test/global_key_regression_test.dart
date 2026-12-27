// ignore_for_file: invalid_use_of_protected_member
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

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

/// Logs `init` and `dispose` under [name].
final class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log, {super.key});
  final String name;
  final List<String> log;
  @override
  State<_Logged> createState() => _LoggedState();
}

final class _LoggedState extends State<_Logged> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component build(BuildContext context) => const Leaf('logged');
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

/// A component of a second type, to swap types under one key.
final class _Wrapper extends StatelessComponent {
  const _Wrapper({super.key});
  @override
  Component build(BuildContext context) => const Leaf('wrapped');
}

/// Throws `StateError('bomb')` from `initState`, so no element between it and
/// the one above holds the error.
final class _InitBomb extends StatefulComponent {
  const _InitBomb({super.key});
  @override
  State<_InitBomb> createState() => _InitBombState();
}

final class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');
  @override
  Component build(BuildContext context) => const Leaf('never');
}

/// A stateful [Nest] link.
final class _Link extends SingleChildStatefulComponent {
  const _Link(this.name, this.log, {super.key});
  final String name;
  final List<String> log;
  @override
  SingleChildState<_Link> createState() => _LinkState();
}

final class _LinkState extends SingleChildState<_Link> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

void main() {
  late RecordingBuildOwner owner;
  setUp(() => owner = RecordingBuildOwner());
  // Every report is taken by the test that expects it.
  tearDown(() => expect(owner.errors, isEmpty));

  // Flushes, and returns the messages of the errors reported in it.
  List<String> reportedByFlush() {
    owner.flush();
    return [
      for (final report in owner.takeErrors())
        (report.exception as StateError).message,
    ];
  }

  final duplicate = contains('Duplicate GlobalKey');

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
          children: [Provider<String>.value(value: 'v', key: _k)],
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
      final how = moved ? 'when it was moved' : 'when it was not moved';
      test('leaves the tree and is disposed once in that flush, $how', () {
        final log = <String>[];
        late HostState host;
        final t = _T(log, key: _k);
        final root = owner.mountRoot(
          Host(moved ? _lr([t], []) : _lr([], [t]), (s) => host = s),
        );
        host.show(_lr([], [_T(log, key: _k), const _InitBomb()]));
        expect(reportedByFlush(), ['bomb']);

        expect(_tracked(root), isEmpty);
        expect(log.where((l) => l == 'dispose'), hasLength(1));

        owner.unmountRoot();
        expect(log.where((l) => l == 'dispose'), hasLength(1));
        expect(log.where((l) => l == 'init'), hasLength(1));
      });

      test('stays with its state beside a failure that its sibling holds, '
          '$how', () {
        final log = <String>[];
        late HostState host;
        final t = _T(log, key: _k);
        final root = owner.mountRoot(
          Host(moved ? _lr([t], []) : _lr([], [t]), (s) => host = s),
        );
        host.show(_lr([], [_T(log, key: _k), const Bomb()]));
        expect(reportedByFlush(), ['bomb']);

        expect(_tracked(_named(root, 'r')), hasLength(1));
        expect(_tracked(root), hasLength(1));
        expect(log, isNot(contains('dispose')));

        owner.unmountRoot();
        expect(log.where((l) => l == 'dispose'), hasLength(1));
        expect(log.where((l) => l == 'init'), hasLength(1));
      });
    }

    test('does not pass its state to a later root', () {
      final log = <String>[];
      late HostState host;
      owner.mountRoot(Host(_lr([_T(log, key: _k)], const []), (s) => host = s));
      host.show(_lr(const [], [_T(log, key: _k), const _InitBomb()]));
      expect(reportedByFlush(), ['bomb']);
      owner.unmountRoot();
      expect(log.where((l) => l == 'dispose'), hasLength(1));

      final fresh = <String>[];
      owner.mountRoot(Node('fresh', children: [_T(fresh, key: _k)]));
      expect(fresh, ['init', 'init ok', 'build']);
    });
  });

  group('a keyed element let go by a place that then shows a failed build is '
      'held by the parent that takes it in the same flush', () {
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
        b.show(_T(log, key: _k));
        expect(reportedByFlush(), ['bomb']);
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

  test('a keyed element whose place shows a failed build is unmounted in that '
      'flush, and its key makes a fresh one later', () {
    final log = <String>[];
    late HostState a;
    late HostState b;
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          Host(_T(log, key: _k), (s) => a = s),
          Host(const Leaf('empty'), (s) => b = s),
        ],
      ),
    );
    a.show(const Bomb());
    expect(reportedByFlush(), ['bomb']);
    expect(log.where((l) => l == 'dispose'), hasLength(1));

    b.show(_T(log, key: _k));
    expect(reportedByFlush(), isEmpty);
    expect(_tracked(root).map((e) => e.active), [true]);
    expect(log.where((l) => l == 'init'), hasLength(2));
    expect(log.where((l) => l == 'dispose'), hasLength(1));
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
    expect(reportedByFlush(), [duplicate]);
    expect(reportedByFlush(), isEmpty);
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

    test('is reported by mountRoot, which keeps its root and one element', () {
      final log = <String>[];
      final root = owner.mountRoot(_Two(_T(log, key: _k), _T(log, key: _k)));
      expect(
        (owner.takeErrors().single.exception as StateError).message,
        duplicate,
      );
      expect(owner.hasRoot, isTrue);
      expect(_tracked(root).map((e) => e.active), [true]);
      expect(reportedByFlush(), isEmpty);
      owner.unmountRoot();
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
      expect(reportedByFlush(), ['bomb']);
      expect(_keyed(root, _k), isEmpty);
    });

    test('is mounted afresh by the next good build', () {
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

  test('a key used once is not a duplicate after a build that failed', () {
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
          Node('wrap', children: [box('new'), const _InitBomb()]),
        ],
      ),
    );
    expect(reportedByFlush(), ['bomb']);
    host.show(Node('root', children: [box('old')]));
    owner.flush();

    final element = _keyed(root, _k).single;
    expect(element.active, isTrue);
    expect(_keyed(_named(root, 'old'), _k), [same(element)]);
  });

  group('a failed mount of another type under a held GlobalKey, when the '
      'component under the key throws', () {
    final g = GlobalKey(debugLabel: 'k');
    late List<String> log;
    late HostState a;
    late HostState b;
    late Element root;

    setUp(() {
      log = [];
      root = owner.mountRoot(
        Node(
          'root',
          children: [
            Host(const Leaf('a'), (s) => a = s),
            Host(_Logged('X', log, key: g), (s) => b = s),
          ],
        ),
      );
      a.show(_InitBomb(key: g));
      expect(reportedByFlush(), ['bomb']);
      a.show(const Leaf('a'));
      owner.flush();
      log.clear();
    });

    test('leaves the holder movable with its state', () {
      a.show(_Logged('X', log, key: g));
      b.show(const Leaf('b'));
      owner.flush();
      expect(log, isEmpty);
    });

    test('leaves a later duplicate of the key detected', () {
      a.show(_Logged('X', log, key: g));
      final reported = reportedByFlush();
      final holders = _keyed(root, g).length;
      expect(reported, [duplicate], reason: '$holders active holders');
    });
  });

  test('a failed mount of another type under a held GlobalKey, when a '
      'descendant throws, leaves the key with its holder, so the next '
      'duplicate is reported', () {
    final log = <String>[];
    final g = GlobalKey();
    late HostState q;
    final root = owner.mountRoot(
      Node(
        'r',
        children: [
          Node('p', children: [_Logged('s', log, key: g)]),
          Host(const Node('q'), (s) => q = s),
        ],
      ),
    );
    q.show(
      Node(
        'q',
        children: [
          Node('swapped', key: g, children: const [_InitBomb()]),
        ],
      ),
    );
    expect(reportedByFlush(), ['bomb']);
    expect(_keyed(root, g).single.component, isA<_Logged>());
    q.show(Node('q', children: [_Logged('s', log, key: g)]));
    expect(reportedByFlush(), [duplicate]);
  });

  test('a flush after a direct update that threw past a GlobalKey take '
      'reports no duplicate key', () {
    final g = GlobalKey(debugLabel: 'k');
    final log = <String>[];
    Component x() => _Logged('X', log, key: g);
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          const Node('p2', key: Key('p2')),
          Node('p1', key: const Key('p1'), children: [x()]),
        ],
      ),
    );
    expect(
      () => root.update(
        Node(
          'root',
          children: [
            Node(
              'p2',
              key: const Key('p2'),
              children: [x(), const _InitBomb()],
            ),
            const Node('p1', key: Key('p1')),
          ],
        ),
      ),
      _throwsBomb,
    );
    expect(owner.flush, returnsNormally, reason: '$log');
  });

  test('a parent that lost its keyed child in a flush in which a build failed '
      'is reported by that flush, once', () {
    final log = <String>[];
    final g = GlobalKey();
    late HostState q;
    late HostState z;
    owner.mountRoot(
      Node(
        'r',
        children: [
          Node('p', children: [_Logged('s', log, key: g)]),
          Host(const Node('q'), (s) => q = s),
          Host(const Leaf('z'), (s) => z = s),
        ],
      ),
    );
    q.show(Node('q', children: [_Logged('s', log, key: g)]));
    z.show(const Bomb());
    expect(reportedByFlush(), unorderedEquals(['bomb', duplicate]));
    z.show(const Leaf('z'));
    expect(reportedByFlush(), isEmpty);
  });

  group('a type swap under a GlobalKey undone before the finalize', () {
    late List<String> log;
    late GlobalKey g;
    late NodeElement q;

    setUp(() {
      log = [];
      g = GlobalKey();
      final root =
          owner.mountRoot(
                Node(
                  'r',
                  children: [
                    Node('p', children: [_Logged('s', log, key: g)]),
                    const Node('q'),
                  ],
                ),
              )
              as NodeElement;
      q = root.children[1] as NodeElement;
      q.update(Node('q', children: [_Wrapper(key: g)]));
      q.update(const Node('q'));
    });

    test('is not reported as a duplicate', () {
      expect(owner.flush, returnsNormally);
    });

    test('leaves the key with its holder, so a later duplicate is '
        'reported', () {
      owner.flush();
      q.update(Node('q', children: [_Logged('s', log, key: g)]));
      expect(reportedByFlush(), [duplicate]);
    });
  });

  test('finalizeTree after a direct update keeps a keyed Nest link that a '
      'pending rebuild takes', () {
    final log = <String>[];
    final a = _Link('a', log, key: GlobalKey());
    final b = _Link('b', log, key: GlobalKey());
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
    final log = <String>[];
    final g = GlobalKey();
    late HostState p;
    final root =
        owner.mountRoot(
              Node(
                'r',
                children: [
                  Host(
                    Node('p', children: [_Logged('s', log, key: g)]),
                    (s) => p = s,
                  ),
                  const Node('q'),
                ],
              ),
            )
            as NodeElement;
    p.show(const Node('p'));
    root.children[1].update(Node('q', children: [_Logged('s', log, key: g)]));
    expect(owner.finalizeTree, returnsNormally);
    owner.flush();
    expect(log, ['init s']);
  });
}
