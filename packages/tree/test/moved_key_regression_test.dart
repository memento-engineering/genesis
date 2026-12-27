import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Throws from its build while [fails] is set; [repair] rebuilds it alone.
class _Gate extends StatefulComponent {
  const _Gate(this.onCreate);
  final void Function(_GateState state) onCreate;
  @override
  State<_Gate> createState() {
    final state = _GateState();
    onCreate(state);
    return state;
  }
}

class _GateState extends State<_Gate> {
  bool fails = false;
  void fail() => setState(() => fails = true);
  void repair() => setState(() => fails = false);
  @override
  Component build(BuildContext context) =>
      fails ? throw StateError('gate') : const Leaf('gate');
}

/// Logs the life of its state, and runs [onDispose] from `State.dispose`.
class _Life extends StatefulComponent {
  const _Life({this.log, this.onDispose, super.key});
  final List<String>? log;
  final void Function()? onDispose;
  @override
  State<_Life> createState() => _LifeState();
}

class _LifeState extends State<_Life> {
  @override
  void initState() => component.log?.add('init');
  @override
  Component build(BuildContext context) => const Leaf('life');
  @override
  void dispose() {
    component.log?.add('dispose');
    component.onDispose?.call();
  }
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

/// Flushes [owner] and returns the messages of the errors reported in it.
List<String> _reportedByFlush(RecordingBuildOwner owner) {
  owner.flush();
  return [
    for (final report in owner.takeErrors())
      (report.exception as StateError).message,
  ];
}

Matcher _naming(Key key) => contains('Duplicate GlobalKey $key');

NodeElement _node(Element root, String name) =>
    elementsWhere(root, (e) => e is NodeElement && e._name == name).single
        as NodeElement;

extension on Element {
  String get _name => (component as Node).name;
}

void main() {
  for (final sameType in [true, false]) {
    final type = sameType ? 'same type' : 'another type';
    // What the second place shows under the key.
    Component shown(GlobalKey k) =>
        sameType ? Leaf('x', key: k) : Node('T2', key: k);

    test('a move whose old place sits beside a build that failed before the '
        'move is no duplicate ($type)', () {
      final k = GlobalKey();
      late HostState f;
      late HostState b;
      late _GateState gate;
      Component tree(List<Component> inA) => Node(
        'F',
        children: [
          _Gate((s) => gate = s),
          Node('A', children: inA),
        ],
      );
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(
        Node(
          'r',
          children: [
            Host(tree([Leaf('x', key: k)]), (s) => f = s),
            Host(const Leaf('b'), (s) => b = s),
          ],
        ),
      );

      b.show(shown(k));
      gate.fails = true;
      f.show(tree(const []));
      expect(_reportedByFlush(owner), ['gate']);
      expect(_reportedByFlush(owner), isEmpty);

      for (final fails in [true, false]) {
        expect(_node(root, 'A').children, isEmpty);
        expect(elementsWhere(root, (e) => e.key == k), hasLength(1));
        if (!fails) break;
        gate.fails = false;
        f.show(tree(const []));
        expect(_reportedByFlush(owner), isEmpty);
      }
    });

    test('a key at two places is reported beside the build that failed '
        'before the second place was reached ($type)', () {
      final k = GlobalKey();
      late HostState f;
      late HostState b;
      late _GateState gate;
      Component tree() => Node(
        'F',
        children: [
          _Gate((s) => gate = s),
          Node('A', children: [Leaf('x', key: k)]),
        ],
      );
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        Node(
          'r',
          children: [
            Host(const Leaf('b'), (s) => b = s),
            Host(tree(), (s) => f = s),
          ],
        ),
      );

      b.show(shown(k));
      gate.fails = true;
      f.show(tree());
      expect(_reportedByFlush(owner), ['gate', _naming(k)]);
      expect(_reportedByFlush(owner), isEmpty);
    });

    test('a key at two places is reported by the flush whose dispose throws '
        'too ($type)', () {
      final k = GlobalKey();
      late HostState b;
      late HostState c;
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        Node(
          'r',
          children: [
            Node('A', children: [Leaf('x', key: k)]),
            Host(const Leaf('b'), (s) => b = s),
            Host(
              _Life(onDispose: () => throw StateError('dispose')),
              (s) => c = s,
            ),
          ],
        ),
      );

      b.show(shown(k));
      c.show(const Leaf('c'));
      expect(_reportedByFlush(owner), unorderedEquals(['dispose', _naming(k)]));
      expect(_reportedByFlush(owner), isEmpty);
    });

    test('a key that leaves a reported second place for a third in one flush '
        'is reported again ($type)', () {
      final k = GlobalKey();
      late HostState b;
      late HostState c;
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        Node(
          'r',
          children: [
            Node('A', children: [Leaf('x', key: k)]),
            Host(const Leaf('b'), (s) => b = s),
            Host(const Leaf('c'), (s) => c = s),
          ],
        ),
      );

      b.show(shown(k));
      expect(_reportedByFlush(owner), [_naming(k)]);
      expect(_reportedByFlush(owner), isEmpty);
      b.show(const Leaf('b'));
      c.show(shown(k));
      expect(_reportedByFlush(owner), [_naming(k)]);
    });
  }

  test('a parent beside a build that fails gets its child back in the flush '
      'in which the second place lets it go', () {
    final k = GlobalKey();
    late HostState b;
    late _GateState gate;
    Component tree() => Node(
      'F',
      children: [
        _Gate((s) => gate = s),
        Node('A', children: [Leaf('x', key: k)]),
      ],
    );
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(
      Node('r', children: [Host(const Leaf('b'), (s) => b = s), tree()]),
    );
    final child = _node(root, 'A').children.single;

    b.show(Leaf('x', key: k));
    gate.fail();
    expect(_reportedByFlush(owner), unorderedEquals(['gate', _naming(k)]));
    expect(_node(root, 'A').children, isEmpty);
    gate.repair();
    b.show(const Leaf('b'));
    expect(_reportedByFlush(owner), isEmpty);
    expect(_node(root, 'A').children, [same(child)]);
  });

  test('every parent that lost its child gets it back in the flush that drops '
      'the second places, and no other flush is asked for', () {
    final k = GlobalKey();
    final k2 = GlobalKey();
    late HostState b;
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(
      Node(
        'r',
        children: [
          Node('A', children: [Leaf('x', key: k)]),
          Node('A2', children: [Leaf('y', key: k2)]),
          Host(const Leaf('b'), (s) => b = s),
        ],
      ),
    );

    b.show(
      Node(
        'B',
        children: [
          Leaf('x', key: k),
          Leaf('y', key: k2),
        ],
      ),
    );
    expect(_reportedByFlush(owner), [allOf(_naming(k), contains('$k2'))]);
    b.show(const Leaf('b'));
    var announced = 0;
    owner.onNeedsFlush = () => announced++;
    expect(_reportedByFlush(owner), isEmpty);
    expect(announced, 0);
    expect(_node(root, 'A').children, hasLength(1));
    expect(_node(root, 'A2').children, hasLength(1));
  });

  test('a flush that gives one parent its child back reports the key that it '
      'finds at two places', () {
    final k = GlobalKey();
    final k2 = GlobalKey();
    late HostState b;
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(
      Node(
        'r',
        children: [
          Node('A', children: [Leaf('x', key: k)]),
          Node('A2', children: [Leaf('y', key: k2)]),
          Host(const Leaf('b'), (s) => b = s),
        ],
      ),
    );

    b.show(Leaf('x', key: k));
    expect(_reportedByFlush(owner), [_naming(k)]);
    b.show(Leaf('y', key: k2));
    expect(_reportedByFlush(owner), [_naming(k2)]);
    expect(_node(root, 'A').children, hasLength(1));
    expect(_reportedByFlush(owner), isEmpty);
  });

  for (final failed in [true, false]) {
    test(
      'a moved child keeps its state after an element of another type held '
      'its key (${failed ? 'in a build that failed' : 'in a duplicate'})',
      () {
        final k = GlobalKey();
        final log = <String>[];
        late HostState a;
        late HostState b;
        late HostState c;
        final owner = RecordingBuildOwner();
        owner.mountRoot(
          Node(
            'r',
            children: [
              Host(const Leaf('c'), (s) => c = s),
              Host(const Leaf('b'), (s) => b = s),
              Host(_Life(log: log, key: k), (s) => a = s),
            ],
          ),
        );

        b.show(
          Node(
            'B',
            children: [
              Node('T2', key: k),
              if (failed) const _InitBomb(),
            ],
          ),
        );
        expect(_reportedByFlush(owner), [failed ? 'bomb' : _naming(k)]);

        b.show(const Leaf('b'));
        c.show(_Life(log: log, key: k));
        a.show(const Leaf('a'));
        expect(_reportedByFlush(owner), isEmpty);
        expect(log, ['init']);
      },
    );
  }
}
