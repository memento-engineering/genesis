import 'dart:async';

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

class _TwoEffects extends HookComponent {
  const _TwoEffects(this.log);
  final List<String> log;
  @override
  Component build(HookBuildContext context) {
    context.useEffect(() {
      log.add('e1');
      throw StateError('boom');
    }, const []);
    context.useEffect(() {
      log.add('e2');
      return null;
    }, const []);
    return const Leaf('effects');
  }
}

/// Flushes [owner] and returns the message of the one [StateError] that was
/// reported in it.
String _reportedByFlush(RecordingBuildOwner owner) {
  owner.flush();
  return (owner.takeErrors().single.exception as StateError).message;
}

/// Flushes [owner], expects one report of a key at two places, and expects
/// the flush after it to say nothing.
void _expectDuplicate(RecordingBuildOwner owner) {
  expect(_reportedByFlush(owner), contains('Duplicate GlobalKey'));
  owner.flush();
  expect(owner.errors, isEmpty);
}

Matcher _throwsMessage(String message) =>
    throwsA(isA<StateError>().having((e) => e.message, 'message', message));

/// The names of the nodes above the one element that carries [key].
List<String> _holderOf(Element root, Key key) => [
  for (final node in elementsWhere(root, (e) => e is NodeElement))
    if (elementsWhere(node, (e) => e.key == key).isNotEmpty)
      (node.component as Node).name,
];

List<String> _tags(Element root) => [
  for (final e in elementsWhere(root, (e) => e is LeafElement))
    (e.component as Leaf).tag,
];

void main() {
  for (final sameType in [true, false]) {
    test(
      'a key at two places is reported after a failed build was repaired by the '
      'setState of the element that threw '
      '(${sameType ? 'same type' : 'another type'})',
      () {
        final k = GlobalKey();
        late HostState f;
        late HostState b;
        late _GateState gate;
        Component tree() => Node(
          'r',
          children: [
            Node('A', children: [Leaf('x', key: k)]),
            Host(const Leaf('b'), (s) => b = s),
            _Gate((s) => gate = s),
          ],
        );
        final owner = RecordingBuildOwner();
        owner.mountRoot(Host(tree(), (s) => f = s));

        gate.fails = true;
        f.show(tree());
        expect(_reportedByFlush(owner), 'gate');
        gate.repair();
        owner.flush();
        expect(owner.errors, isEmpty);

        b.show(sameType ? Leaf('x', key: k) : Node('T2', key: k));
        _expectDuplicate(owner);
      },
    );
  }

  test('a move beside a build that failed, once it is reverted, leaves the '
      'child with the parent that declares it', () {
    final k = GlobalKey();
    final log = <String>[];
    late HostState f;
    final a = Node(
      'A',
      key: const ValueKey('a'),
      children: [_Life(log: log, key: k)],
    );
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(Host(Node('r', children: [a]), (s) => f = s));

    f.show(
      Node(
        'r',
        children: [
          Node(
            'B',
            children: [
              _Life(log: log, key: k),
              const Bomb(),
            ],
          ),
          const Node('A', key: ValueKey('a')),
        ],
      ),
    );
    expect(_reportedByFlush(owner), 'bomb');
    expect(_holderOf(root, k), ['r', 'B']);
    expect(elementsWhere(root, (e) => e.component is ErrorComponent), [
      isA<Element>(),
    ]);

    f.show(Node('r', children: [a]));
    owner.flush();
    expect(owner.errors, isEmpty);
    expect(_holderOf(root, k), ['r', 'A']);
    expect(log, ['init']);
  });

  test('a second duplicate of a key is reported after the first was reported '
      'and removed', () {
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
    b.show(Node('T2', key: k));
    _expectDuplicate(owner);
    b.show(const Leaf('b'));
    owner.flush();
    expect(owner.errors, isEmpty);

    c.show(Leaf('x', key: k));
    _expectDuplicate(owner);
  });

  test('two keys duplicated in one flush are both named by that flush, '
      'once', () {
    final k = GlobalKey();
    final k2 = GlobalKey();
    late HostState b;
    final owner = RecordingBuildOwner();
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
    b.show(
      Node(
        'B',
        children: [
          Node('T', key: k),
          Node('T', key: k2),
        ],
      ),
    );
    expect(
      _reportedByFlush(owner),
      allOf(contains('Duplicate GlobalKey'), contains('$k'), contains('$k2')),
    );

    // The second key is still at two places, and was named already.
    b.show(Node('B', children: [Node('T', key: k2)]));
    owner.flush();
    expect(owner.errors, isEmpty);
  });

  test('a state change is built by the next flush when onNeedsFlush threw', () {
    late HostState a;
    final owner = BuildOwner();
    final root = owner.mountRoot(Host(const Leaf('old'), (s) => a = s));
    owner.onNeedsFlush = () => throw StateError('driver');
    expect(() => a.show(const Leaf('new')), _throwsMessage('driver'));
    owner.flush();
    expect(_tags(root), ['new']);
  });

  test('onNeedsFlush is called for the next mark when it threw', () {
    late HostState a;
    final owner = BuildOwner();
    owner.mountRoot(Host(const Leaf('old'), (s) => a = s));
    var calls = 0;
    owner.onNeedsFlush = () {
      if (++calls == 1) throw StateError('driver');
    };
    expect(() => a.show(const Leaf('new')), _throwsMessage('driver'));
    a.show(const Leaf('newer'));
    expect(calls, 2);
  });

  test('flush, finalizeTree and unmountRoot throw from a dispose that the '
      'unwind of a failed mountRoot runs', () {
    final owner = BuildOwner();
    final accepted = <String>[];
    void attempt(String name, void Function() call) {
      try {
        call();
        accepted.add(name);
      } on StateError catch (_) {}
    }

    expect(
      () => owner.mountRoot(
        Node(
          'r',
          children: [
            _Life(
              onDispose: () {
                attempt('flush', owner.flush);
                attempt('finalizeTree', owner.finalizeTree);
                attempt('unmountRoot', owner.unmountRoot);
              },
            ),
            const _InitBomb(),
          ],
        ),
      ),
      _throwsMessage('bomb'),
    );
    expect(accepted, isEmpty);
  });

  test('an effect runs on a mounted element when the effect before it '
      'threw', () async {
    final log = <String>[];
    final errors = <Object>[];
    final owner = BuildOwner();
    runZonedGuarded(
      () => owner.mountRoot(_TwoEffects(log)),
      (error, _) => errors.add(error),
    );
    await pumpEventQueue();
    owner.flush();
    await pumpEventQueue();
    expect(errors, [
      isA<StateError>().having((e) => e.message, 'message', 'boom'),
    ]);
    expect(log, ['e1', 'e2']);
  });
}
