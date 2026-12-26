import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/element.dart' show buildFailedAtOrAbove;
import 'package:test/test.dart';

import 'src/fixtures.dart';

bool _gateFails = false;

class _Gate extends StatelessComponent {
  const _Gate({super.key});
  @override
  Component build(BuildContext context) =>
      _gateFails ? throw StateError('gate') : const Leaf('gate');
}

class _SGate extends StatefulComponent {
  const _SGate(this.onCreate);
  final void Function(_SGateState state) onCreate;
  @override
  State<_SGate> createState() {
    final state = _SGateState();
    onCreate(state);
    return state;
  }
}

class _SGateState extends State<_SGate> {
  bool fails = false;
  void repair() => setState(() => fails = false);
  @override
  Component build(BuildContext context) =>
      fails ? throw StateError('gate') : const Leaf('gate');
}

class _Watcher extends StatefulComponent {
  const _Watcher(this.onCreate);
  final void Function(_WatcherState state) onCreate;
  @override
  State<_Watcher> createState() {
    final state = _WatcherState();
    onCreate(state);
    return state;
  }
}

class _WatcherState extends State<_Watcher> {
  final seen = <String>[];
  bool disposed = false;
  void refresh() => setState(() {});
  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    seen.add(context.watch<String>());
    return const Leaf('watcher');
  }
}

void main() {
  group(
    'a child whose build failed under one parent and is taken by another',
    () {
      late GlobalKey k;
      late BuildOwner owner;
      late Element root;
      late HostState a;
      late HostState b;

      setUp(() {
        k = GlobalKey();
        owner = BuildOwner();
        _gateFails = false;
        root = owner.mountRoot(
          Node(
            'r',
            children: [
              Host(_Gate(key: k), (s) => a = s),
              Host(const Leaf('b'), (s) => b = s),
            ],
          ),
        );
        _gateFails = true;
        a.show(_Gate(key: k));
        expect(owner.flush, throwsStateError);
        _gateFails = false;
        b.show(_Gate(key: k));
      });

      test('is a key at two places, and the flush says so', () {
        expect(
          owner.flush,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Duplicate GlobalKey $k'),
            ),
          ),
        );
      });

      test('is back with the first parent once the second lets go', () {
        try {
          owner.flush();
        } on StateError catch (_) {}
        b.show(const Leaf('b'));
        for (var i = 0; i < 3; i++) {
          owner.flush();
        }
        expect(owner.needsFlush, isFalse);
        expect(elementsWhere(root, (e) => e.component.key == k), hasLength(1));
      });
    },
  );

  test('a key that a repaired ancestor takes from a host that built earlier '
      'in the flush is not a duplicate', () {
    final k = GlobalKey();
    late HostState f;
    late HostState h;
    late _SGateState gate;
    Component tree(Component second) => Node(
      'r',
      children: [
        Node('deeper', children: [_SGate((s) => gate = s)]),
        second,
      ],
    );
    final owner = BuildOwner();
    final root = owner.mountRoot(
      Host(tree(Host(Leaf('x', key: k), (s) => h = s)), (s) => f = s),
    );

    gate.fails = true;
    f.show(tree(Leaf('x', key: k)));
    expect(owner.flush, throwsStateError);

    h.show(Leaf('x', key: k));
    gate.repair();
    final rebuilt = owner.flush();
    expect(rebuilt.toSet(), hasLength(rebuilt.length));
    expect(elementsWhere(root, (e) => e.component is Host), hasLength(1));
    expect(elementsWhere(root, (e) => e.component.key == k), hasLength(1));
  });

  test('three keys at two places, each inside another, are reported and then '
      'no flush is owed', () {
    final k0 = GlobalKey();
    final k1 = GlobalKey();
    final k2 = GlobalKey();
    late HostState a;
    late HostState c;
    final owner = BuildOwner();
    owner.mountRoot(
      Node(
        'r',
        children: [
          Host(const Leaf('a'), (s) => a = s),
          Node(
            'b',
            key: k0,
            children: [Node('y', key: k2)],
          ),
          Host(const Leaf('c'), (s) => c = s),
        ],
      ),
    );
    a.show(
      Node(
        'a',
        key: k1,
        children: [Node('x', key: k0)],
      ),
    );
    expect(owner.flush, throwsStateError);
    expect(owner.needsFlush, isFalse);

    c.show(
      Node(
        'c',
        key: k2,
        children: [Node('z', key: k1)],
      ),
    );
    var flushes = 0;
    while (owner.needsFlush && flushes < 12) {
      try {
        owner.flush();
      } on StateError catch (_) {}
      flushes++;
    }
    expect(flushes, lessThan(12));
  });

  test('an element that builds twice in one flush, once before a repaired '
      'ancestor finishes and once after, is listed once', () {
    late HostState f;
    late _SGateState gate;
    late _WatcherState watcher;
    final watching = _Watcher((s) => watcher = s);
    // The gate stands deeper than the watcher, so the watcher builds first.
    Component deep(int levels, Component child) =>
        levels == 0 ? child : Node('deep', children: [deep(levels - 1, child)]);
    Component tree(String value) => Node(
      'r',
      children: [
        deep(6, _SGate((s) => gate = s)),
        Provider<String>.value(value, child: watching),
      ],
    );
    final owner = BuildOwner();
    owner.mountRoot(Host(tree('old'), (s) => f = s));

    gate.fails = true;
    f.show(tree('new'));
    expect(owner.flush, throwsStateError);
    expect(watcher.seen, ['old']);

    watcher.refresh();
    gate.repair();
    final rebuilt = owner.flush();
    expect(watcher.seen, ['old', 'old', 'new']);
    expect(rebuilt.where((e) => e.component is _Watcher), hasLength(1));
    expect(owner.needsFlush, isFalse);
  });

  test('a key shown at a place that an unfinished build is about to drop, '
      'and at one that stays, is not a duplicate', () {
    final k = GlobalKey();
    late HostState f;
    late HostState stays;
    late HostState leaves;
    late _SGateState gate;
    // The same instance in both trees: the build above never reaches into it.
    final kept = Host(Host(const Leaf('stays'), (s) => stays = s), (_) {});
    Component tree({required bool both}) => Node(
      'r',
      children: [
        Node('deeper', children: [_SGate((s) => gate = s)]),
        kept,
        if (both) Host(const Leaf('leaves'), (s) => leaves = s),
      ],
    );
    final owner = BuildOwner();
    final root = owner.mountRoot(Host(tree(both: true), (s) => f = s));

    // The build that drops the second host throws before it gets there.
    gate.fails = true;
    f.show(tree(both: false));
    expect(owner.flush, throwsStateError);

    leaves.show(Leaf('x', key: k));
    stays.show(Leaf('x', key: k));
    gate.repair();
    expect(owner.flush, returnsNormally);
    expect(owner.needsFlush, isFalse);
    expect(elementsWhere(root, buildFailedAtOrAbove), isEmpty);
    final keyed = elementsWhere(root, (e) => e.component.key == k);
    expect(keyed, hasLength(1));
    expect(elementsWhere(root, (e) => e.component is Host), hasLength(3));
  });

  group('the unkeyed siblings of a child whose replacement throws', () {
    late List<_WatcherState> made;
    late BuildOwner owner;
    late HostState host;
    late Component kept;

    setUp(() {
      made = [];
      owner = BuildOwner();
      kept = _Watcher(made.add);
      _gateFails = true;
    });
    tearDown(() => _gateFails = false);

    void mount(List<Component> children) => owner.mountRoot(
      Provider<String>.value(
        'v',
        child: Host(Node('r', children: children), (s) => host = s),
      ),
    );
    void fail(List<Component> children) {
      host.show(Node('r', children: children));
      expect(owner.flush, throwsStateError);
    }

    void succeed(List<Component> children) {
      host.show(Node('r', children: children));
      owner.flush();
    }

    test('keep their state when it builds', () {
      mount([const Leaf('x'), kept]);
      fail([const _Gate(), kept]);
      _gateFails = false;
      succeed([const _Gate(), kept]);
      expect(made, hasLength(1));
      expect(made.single.disposed, isFalse);
    });

    test('keep it through several failures, and more than one lost place', () {
      mount([const Leaf('x'), kept, const Leaf('y'), const Leaf('z'), kept]);
      final first = [...made];
      expect(first, hasLength(2));
      fail([const _Gate(), kept, const Leaf('y'), const Leaf('z'), kept]);
      fail([const _Gate(), kept, const _Gate(), const Leaf('z'), kept]);
      fail([const Leaf('x'), kept, const _Gate(), const _Gate(), kept]);
      _gateFails = false;
      succeed([const _Gate(), kept, const _Gate(), const _Gate(), kept]);
      expect(made, first);
      expect(made.any((state) => state.disposed), isFalse);
      // The places are counted once: a later reconcile matches as usual.
      succeed([const _Gate(), kept, const _Gate(), const _Gate(), kept]);
      expect(made, first);
    });

    test('are matched by position still: one that moves into the lost place '
        'is a new element', () {
      mount([const Leaf('x'), kept]);
      fail([const _Gate(), kept]);
      _gateFails = false;
      succeed([kept]);
      expect(made, hasLength(2));
      expect(made.first.disposed, isTrue);
    });
  });
}
