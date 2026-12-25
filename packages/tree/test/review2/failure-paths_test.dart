/// Failure paths of the element lifecycle: what the tree and the owner must
/// still do after a build, a mount or a reconcile threw.
library;

import 'package:genesis_tree/genesis_tree.dart';
// ignore: depend_on_referenced_packages
import 'package:genesis_typesetting/genesis_typesetting.dart' show Stage;
import 'package:test/test.dart';

import '../src/fixtures.dart';

class _Sink implements Sink<List<int>> {
  @override
  void add(List<int> data) {}
  @override
  void close() {}
}

/// Logs init, build and dispose; shows [child].
class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log, {this.child = const Leaf('x'), super.key});
  final String name;
  final List<String> log;
  final Component child;
  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void initState() {
    super.initState();
    component.log.add('init ${component.name}');
  }

  @override
  void dispose() {
    component.log.add('dispose ${component.name}');
    super.dispose();
  }

  @override
  Component build(BuildContext context) => component.child;
}

class _Counter extends StatefulComponent {
  const _Counter(this.onCreate, this.onBuild, {this.onInit});
  final void Function(_CounterState state) onCreate;
  final Component Function(_CounterState state) onBuild;
  final void Function(_CounterState state)? onInit;
  @override
  State<_Counter> createState() {
    final state = _CounterState();
    onCreate(state);
    return state;
  }
}

class _CounterState extends State<_Counter> {
  int builds = 0;
  void poke() => setState(() {});
  @override
  void initState() {
    super.initState();
    component.onInit?.call(this);
  }

  @override
  Component build(BuildContext context) {
    builds++;
    return component.onBuild(this);
  }
}

class _KeyedBomb extends StatelessComponent {
  const _KeyedBomb({super.key});
  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

bool _panelFails = false;

class _Panel extends StatelessComponent {
  const _Panel(this.text, {super.key});
  final String text;
  @override
  Component build(BuildContext context) {
    if (_panelFails) throw StateError('panel');
    return Leaf(text);
  }
}

class _OnDeactivate extends StatefulComponent {
  const _OnDeactivate(this.callback);
  final void Function() callback;
  @override
  State<_OnDeactivate> createState() => _OnDeactivateState();
}

class _OnDeactivateState extends State<_OnDeactivate> {
  @override
  void deactivate() {
    component.callback();
    super.deactivate();
  }

  @override
  Component build(BuildContext context) => const Leaf('d');
}

List<String> _tags(Element root) => [
  for (final e in elementsWhere(root, (e) => e is LeafElement))
    (e.component as Leaf).tag,
];

Matcher _throwsBomb = throwsA(
  isA<StateError>().having((e) => e.message, 'message', 'bomb'),
);

void main() {
  setUp(() => _panelFails = false);

  for (final inFrame in [false, true]) {
    test('a child dropped by a direct update made '
        '${inFrame ? 'from onFrame' : 'outside a frame'} is unmounted and the '
        'stage goes on flushing', () async {
      final log = <String>[];
      late _CounterState other;
      void Function()? onFrame;
      final owner = BuildOwner();
      final root = owner.mountRoot(
        Stage(
          width: 10,
          height: 4,
          sink: _Sink(),
          onFrame: (_) {
            final run = onFrame;
            onFrame = null;
            run?.call();
          },
          children: [
            _Logged('ctl', log, child: _Logged('gone', log)),
            _Counter((s) => other = s, (_) => const Leaf('other')),
          ],
        ),
      );
      final ctl = elementsWhere(root, (e) => e.component is _Logged).first;
      void update() =>
          ctl.update(_Logged('ctl', log, child: const Leaf('none')));
      await pumpEventQueue();
      if (inFrame) {
        onFrame = update;
        // Leaf is no render element, so the rebuild alone gives a frame.
        other.poke();
      } else {
        update();
      }
      await pumpEventQueue();
      expect(onFrame, isNull, reason: 'the update must have run');
      final before = other.builds;
      other.poke();
      await pumpEventQueue();
      other.poke();
      await pumpEventQueue();
      expect((log.contains('dispose gone'), other.builds - before), (true, 2));
    });
  }

  group('a failed mount of another type under a GlobalKey', () {
    final k = GlobalKey(debugLabel: 'k');
    late List<String> log;
    late HostState a, b;
    late BuildOwner owner;
    late Element root;
    setUp(() {
      log = [];
      owner = BuildOwner();
      root = owner.mountRoot(
        Node(
          'root',
          children: [
            Host(const Leaf('a'), (s) => a = s),
            Host(_Logged('X', log, key: k), (s) => b = s),
          ],
        ),
      );
      a.show(_KeyedBomb(key: k));
      expect(owner.flush, _throwsBomb);
      a.show(const Leaf('a'));
      owner.flush();
      log.clear();
    });

    test('leaves the holder movable with its state', () {
      a.show(_Logged('X', log, key: k));
      b.show(const Leaf('b'));
      owner.flush();
      expect(log, isEmpty);
    });

    test('leaves a later duplicate of the key detected', () {
      a.show(_Logged('X', log, key: k));
      Object? error;
      try {
        owner.flush();
      } catch (e) {
        error = e;
      }
      final holders = elementsWhere(root, (e) => e.component.key == k).length;
      expect(error, isA<StateError>(), reason: '$holders active holders');
    });
  });

  test('a flush after a direct update that threw past a GlobalKey take '
      'reports no duplicate key', () {
    final k = GlobalKey(debugLabel: 'k');
    final log = <String>[];
    final owner = BuildOwner();
    Component x() => _Logged('X', log, key: k);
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
            Node('p2', key: const Key('p2'), children: [x(), const Bomb()]),
            const Node('p1', key: Key('p1')),
          ],
        ),
      ),
      _throwsBomb,
    );
    expect(owner.flush, returnsNormally, reason: '$log');
  });

  test('an element whose build threw is rebuilt by a retry with the same '
      'component instance', () {
    late HostState host;
    final owner = BuildOwner();
    final root = owner.mountRoot(Host(const _Panel('1'), (s) => host = s));
    _panelFails = true;
    host.show(const _Panel('2'));
    expect(owner.flush, throwsStateError);
    _panelFails = false;
    host.show(const _Panel('2'));
    owner.flush();
    expect(_tags(root), ['2']);
  });

  test('an element let go after its update threw is rebuilt when the same '
      'component instance takes it back', () {
    final k = GlobalKey(debugLabel: 'k');
    late HostState a, b;
    final owner = BuildOwner();
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          Host(const Leaf('a'), (s) => a = s),
          Host(_Panel('1', key: k), (s) => b = s),
        ],
      ),
    );
    final second = _Panel('2', key: k);
    _panelFails = true;
    a.show(second);
    b.show(const Leaf('b'));
    expect(owner.flush, throwsStateError);
    _panelFails = false;
    a.show(second);
    owner.flush();
    expect(_tags(root), ['2', 'b']);
  });

  test('setState works again after a setState during build threw', () {
    late _CounterState state;
    var pokeInBuild = false;
    var announced = 0;
    final owner = BuildOwner();
    final root = owner.mountRoot(
      _Counter((s) => state = s, (s) {
        if (pokeInBuild) s.poke();
        return Leaf('${s.builds}');
      }),
    );
    owner.onNeedsFlush = () => announced++;
    pokeInBuild = true;
    state.poke();
    expect(owner.flush, throwsStateError);
    pokeInBuild = false;
    announced = 0;
    state.poke();
    owner.flush();
    expect([state.builds, announced, ..._tags(root)], [3, 1, '3']);
  });

  group('during a build that mountRoot runs', () {
    for (final (name, call) in <(String, void Function(BuildOwner))>[
      ('flush', (o) => o.flush()),
      ('finalizeTree', (o) => o.finalizeTree()),
      ('unmountRoot', (o) => o.unmountRoot()),
    ]) {
      test('$name throws', () {
        final owner = BuildOwner();
        Object? error;
        owner.mountRoot(
          _Counter((_) {}, (_) {
            try {
              call(owner);
            } catch (e) {
              error = e;
            }
            return const Leaf('x');
          }),
        );
        expect(error, isA<StateError>());
      });
    }

    test('a flush orphans no State', () {
      final log = <String>[];
      final owner = BuildOwner();
      var flushed = false;
      try {
        owner.mountRoot(
          _Counter(
            (_) {},
            (_) => _Logged(
              'B',
              log,
              child: _Counter((_) {}, (_) {
                if (!flushed) {
                  flushed = true;
                  owner.flush();
                }
                return const Leaf('x');
              }),
            ),
            onInit: (s) => s.poke(),
          ),
        );
      } on StateError catch (_) {
        // The refusal the contract asks for; the mount is then unwound.
      }
      owner.unmountRoot();
      expect(
        log.where((e) => e == 'dispose B').length,
        log.where((e) => e == 'init B').length,
        reason: '$log',
      );
    });
  });

  test('flush throws from a State.deactivate that unmountRoot runs', () {
    final owner = BuildOwner();
    Object? error;
    owner.mountRoot(
      _OnDeactivate(() {
        try {
          owner.flush();
        } catch (e) {
          error = e;
        }
      }),
    );
    owner.unmountRoot();
    expect(error, isA<StateError>());
  });

  test('a driver attached after a direct update dropped a child is still '
      'called', () {
    late HostState host;
    final hostComponent = Host(const Leaf('a'), (s) => host = s);
    final owner = BuildOwner();
    final root = owner.mountRoot(
      Node('root', children: [hostComponent, const Leaf('gone')]),
    );
    root.update(Node('root', children: [hostComponent]));
    var calls = 0;
    owner.onNeedsFlush = () => calls++;
    host.show(const Leaf('b'));
    expect(calls, 1);
  });
}
