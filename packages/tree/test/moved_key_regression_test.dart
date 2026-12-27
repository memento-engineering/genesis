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

Matcher _throwsNaming(Key key) => throwsA(
  isA<StateError>().having(
    (e) => e.message,
    'message',
    contains('Duplicate GlobalKey $key'),
  ),
);

Matcher _throwsMessage(String message) =>
    throwsA(isA<StateError>().having((e) => e.message, 'message', message));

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

    test('a move whose old place sits under a build that failed before the '
        'move does not throw on the retry ($type)', () {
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
      final owner = BuildOwner();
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
      expect(owner.flush, _throwsMessage('gate'));
      expect(owner.flush, returnsNormally);

      gate.fails = false;
      f.show(tree(const []));
      owner.flush();
      expect(_node(root, 'A').children, isEmpty);
      expect(elementsWhere(root, (e) => e.key == k), hasLength(1));
    });

    test('a key at two places throws once the element whose failed build hid '
        'it repairs itself ($type)', () {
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
      final owner = BuildOwner();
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
      expect(owner.flush, _throwsMessage('gate'));
      gate.repair();
      expect(owner.flush, _throwsNaming(k));
    });

    test('a key at two places is thrown by the flush whose dispose throws '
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
      expect(owner.flush, _throwsNaming(k));
      expect(
        owner.takeErrors().single.exception,
        isA<StateError>().having((e) => e.message, 'message', 'dispose'),
      );
      expect(owner.flush, returnsNormally);
      expect(owner.errors, isEmpty);
    });

    test('a key that leaves a reported second place for a third in one flush '
        'is reported again ($type)', () {
      final k = GlobalKey();
      late HostState b;
      late HostState c;
      final owner = BuildOwner();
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
      expect(owner.flush, _throwsNaming(k));
      expect(owner.flush, returnsNormally);
      b.show(const Leaf('b'));
      c.show(shown(k));
      expect(owner.flush, _throwsNaming(k));
    });
  }

  test('a parent gets its child back after the element whose failed build hid '
      'the loss repaired itself', () {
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
    final owner = BuildOwner();
    final root = owner.mountRoot(
      Node(
        'r',
        children: [
          Host(const Leaf('b'), (s) => b = s),
          Host(tree(), (s) => f = s),
        ],
      ),
    );

    b.show(Leaf('x', key: k));
    gate.fails = true;
    f.show(tree());
    expect(owner.flush, _throwsMessage('gate'));
    gate.repair();
    b.show(const Leaf('b'));
    for (var i = 0; i < 3; i++) {
      owner.flush();
    }
    expect(_node(root, 'A').children, hasLength(1));
  });

  test('every parent that lost its child gets one back when onNeedsFlush '
      'throws while they are marked', () {
    final k = GlobalKey();
    final k2 = GlobalKey();
    late HostState b;
    final owner = BuildOwner();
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
    // Both keys are at two places now; let every report out.
    for (var i = 0; i < 3; i++) {
      try {
        owner.flush();
      } on StateError catch (_) {}
    }
    b.show(const Leaf('b'));
    var armed = true;
    owner.onNeedsFlush = () {
      if (!armed) return;
      armed = false;
      throw StateError('driver');
    };
    expect(owner.flush, _throwsMessage('driver'));
    owner.flush();
    owner.flush();
    expect(_node(root, 'A').children, hasLength(1));
    expect(_node(root, 'A2').children, hasLength(1));
  });

  test('a key at two places is reported by a later flush when onNeedsFlush '
      'threw in the flush that found it', () {
    final k = GlobalKey();
    final k2 = GlobalKey();
    late HostState b;
    final owner = BuildOwner();
    owner.mountRoot(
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
    expect(owner.flush, _throwsNaming(k));
    b.show(Leaf('y', key: k2));
    var armed = true;
    owner.onNeedsFlush = () {
      if (!armed) return;
      armed = false;
      throw StateError('driver');
    };
    expect(owner.flush, _throwsMessage('driver'));
    expect(owner.flush, _throwsNaming(k2));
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
        final owner = BuildOwner();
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
              if (failed) const Bomb(),
            ],
          ),
        );
        expect(owner.flush, failed ? _throwsMessage('bomb') : _throwsNaming(k));

        b.show(const Leaf('b'));
        c.show(_Life(log: log, key: k));
        a.show(const Leaf('a'));
        owner.flush();
        expect(log, ['init']);
      },
    );
  }
}
