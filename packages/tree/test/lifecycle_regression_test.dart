import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// A scriptable stateful component. [builder] is read on every build, so a
/// test changes what is built by changing the variables it closes over.
class _Box extends StatefulComponent {
  const _Box(
    this.name,
    this.log, {
    required this.builder,
    this.onInit,
    this.onDeactivate,
    this.onDispose,
    super.key,
  });
  final String name;
  final List<String> log;
  final Component Function(_BoxState state) builder;
  final void Function(_BoxState state)? onInit;
  final void Function(_BoxState state)? onDeactivate;
  final void Function(_BoxState state)? onDispose;
  @override
  State<_Box> createState() => _BoxState();
}

class _BoxState extends State<_Box> {
  @override
  void initState() {
    component.log.add('init ${component.name}');
    component.onInit?.call(this);
  }

  @override
  Component build(BuildContext context) {
    component.log.add('build ${component.name}');
    return component.builder(this);
  }

  @override
  void deactivate() => component.onDeactivate?.call(this);

  @override
  void dispose() {
    component.log.add('dispose ${component.name}');
    component.onDispose?.call(this);
  }

  void refresh() => setState(() {});
}

class _Asker extends StatelessComponent {
  const _Asker(this.seen);
  final List<String?> seen;
  @override
  Component build(BuildContext context) {
    seen.add(context.dependOnInheritedValueOfExactType<String>());
    return const Leaf('asked');
  }
}

class _StatefulAsker extends StatefulComponent {
  const _StatefulAsker(this.log);
  final List<String> log;
  @override
  State<_StatefulAsker> createState() => _StatefulAskerState();
}

class _StatefulAskerState extends State<_StatefulAsker> {
  String? _value;
  @override
  void didChangeDependencies() {
    _value = context.dependOnInheritedValueOfExactType<String>();
    component.log.add('didChange $_value');
  }

  @override
  Component build(BuildContext context) {
    component.log.add('build $_value');
    return const Leaf('asked');
  }
}

/// Its child writes to its cell from `State.deactivate`, when this element is
/// already out of the tree.
class _CellHook extends HookComponent {
  const _CellHook(this.seen, this.log, this.cells);
  final List<int> seen;
  final List<String> log;
  final List<StateCell<int>> cells;
  @override
  Component build(HookBuildContext context) {
    final cell = context.useState(0);
    cells.add(cell);
    seen.add(cell.value);
    return _Box(
      'S',
      log,
      builder: (_) => const Leaf('s'),
      onDeactivate: (_) => cell.value = 1,
    );
  }
}

const _takingDown = 'taking the tree down';

/// Flushes [owner] and returns the message of the one [StateError] that was
/// reported in it.
String _reportedByFlush(RecordingBuildOwner owner) {
  owner.flush();
  return (owner.takeErrors().single.exception as StateError).message;
}

Component _leaf(_BoxState _) => const Leaf('leaf');

List<String> _disposals(List<String> log) => [
  for (final entry in log)
    if (entry.startsWith('dispose')) entry,
];

List<Element> _boxes(Element root, String name) => elementsWhere(root, (e) {
  final component = e.component;
  return component is _Box && component.name == name;
});

/// Makes every [_Panel] build throw while set.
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

/// Its `initState` throws while [_panelFails] is set, so no element between
/// it and the one above holds the error.
class _InitPanel extends StatefulComponent {
  const _InitPanel(this.text);
  final String text;
  @override
  State<_InitPanel> createState() => _InitPanelState();
}

class _InitPanelState extends State<_InitPanel> {
  @override
  void initState() {
    if (_panelFails) throw StateError('panel');
  }

  @override
  Component build(BuildContext context) => Leaf(component.text);
}

List<String> _tags(Element root) => [
  for (final e in elementsWhere(root, (e) => e is LeafElement))
    (e.component as Leaf).tag,
];

void main() {
  test('a mark made after a flush in which a build failed is announced', () {
    final log = <String>[];
    final owner = RecordingBuildOwner();
    var announced = 0;
    var fail = false;
    late _BoxState p;
    final root = owner.mountRoot(
      _Box(
        'P',
        log,
        onInit: (s) => p = s,
        builder: (_) => fail ? const Bomb() : _Box('A', log, builder: _leaf),
      ),
    );
    owner.onNeedsFlush = () => announced++;
    fail = true;
    p.refresh();
    expect(announced, 1);
    expect(_reportedByFlush(owner), 'bomb');
    expect(announced, 1);

    fail = false;
    p.refresh();
    expect(announced, 2);
    owner.flush();
    expect(_boxes(root, 'A').map((e) => e.active), [true]);
  });

  group('a State.deactivate that throws', () {
    test('at unmountRoot still takes the whole tree down', () {
      final log = <String>[];
      final values = <String>[];
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(
        Node(
          'root',
          children: [
            Provider<String>(
              create: (_) => 'v',
              dispose: values.add,
              child: _Box('A', log, builder: _leaf),
            ),
            _Box(
              'B',
              log,
              onDeactivate: (_) => throw StateError('bomb'),
              builder: (_) => _Box('B1', log, builder: _leaf),
            ),
          ],
        ),
      );
      final all = elementsWhere(root, (_) => true);

      owner.unmountRoot();

      expect(
        owner.takeErrors().single,
        isA<TreeErrorDetails>()
            .having((report) => report.context, 'context', _takingDown)
            .having(
              (report) => report.exception,
              'exception',
              isA<StateError>().having((e) => e.message, 'message', 'bomb'),
            ),
      );
      expect(
        _disposals(log),
        unorderedEquals(['dispose A', 'dispose B', 'dispose B1']),
      );
      expect(values, ['v']);
      expect(all.where((e) => e.mounted), isEmpty);
      // Nothing is left to take down.
      owner.unmountRoot();
      expect(_disposals(log), hasLength(3));
      expect(owner.errors, isEmpty);
    });

    test('in a flush still drops the subtree, which that flush unmounts', () {
      final log = <String>[];
      final owner = RecordingBuildOwner();
      var drop = false;
      late _BoxState r;
      final root = owner.mountRoot(
        _Box(
          'R',
          log,
          onInit: (s) => r = s,
          builder: (_) => drop
              ? const Leaf('none')
              : _Box(
                  'B',
                  log,
                  onDeactivate: (_) => throw StateError('bomb'),
                  builder: (_) => _Box('B1', log, builder: _leaf),
                ),
        ),
      );
      final dropped = [..._boxes(root, 'B'), ..._boxes(root, 'B1')];
      drop = true;
      r.refresh();

      expect(_reportedByFlush(owner), 'bomb');
      expect(
        (root as BuildableElement).child!.component,
        isA<ErrorComponent>(),
      );
      expect(_disposals(log), ['dispose B1', 'dispose B']);
      expect(dropped.map((e) => e.mounted), [false, false]);
      expect(owner.flush(), isEmpty);
      expect(owner.errors, isEmpty);
    });
  });

  test('a child dropped by a place that then shows a failed build belongs to '
      'no parent, so another parent takes it in that flush and keeps it', () {
    final log = <String>[];
    final owner = RecordingBuildOwner();
    final g = GlobalKey();
    var pFails = false;
    var qHolds = false;
    var dropP = false;
    late _BoxState r, p, q;
    final built = <_BoxState>[];
    Component keyed() => _Box(
      'G',
      log,
      key: g,
      builder: (s) {
        built.add(s);
        return const Leaf('leaf');
      },
    );
    final root = owner.mountRoot(
      _Box(
        'R',
        log,
        onInit: (s) => r = s,
        builder: (_) => Node(
          'many',
          children: [
            if (!dropP)
              _Box(
                'P',
                log,
                key: const ValueKey('p'),
                onInit: (s) => p = s,
                builder: (_) => pFails ? const Bomb() : keyed(),
              ),
            _Box(
              'Q',
              log,
              key: const ValueKey('q'),
              onInit: (s) => q = s,
              builder: (_) => qHolds ? keyed() : const Leaf('q'),
            ),
          ],
        ),
      ),
    );
    final element = _boxes(root, 'G').single;

    pFails = true;
    p.refresh();
    qHolds = true;
    q.refresh();
    expect(_reportedByFlush(owner), 'bomb');
    expect(_boxes(_boxes(root, 'Q').single, 'G'), [same(element)]);
    expect(built.last, same(built.first));

    dropP = true;
    r.refresh();
    owner.flush();
    expect(_boxes(root, 'P'), isEmpty);
    expect(_boxes(root, 'G'), [same(element)]);
    expect(element.active, isTrue);
    expect(log.where((e) => e == 'init G'), hasLength(1));
    expect(log, isNot(contains('dispose G')));
  });

  group('the next good build after one whose child failed', () {
    for (final (name, retried) in [
      ('of the type the child had', 'A'),
      ('of another type', 'leaf'),
    ]) {
      test('builds a fresh, active child $name', () {
        final log = <String>[];
        final owner = RecordingBuildOwner();
        var step = 0;
        late _BoxState p;
        final root = owner.mountRoot(
          _Box(
            'P',
            log,
            onInit: (s) => p = s,
            builder: (_) => switch (step) {
              0 => _Box('A', log, builder: _leaf),
              1 => const Bomb(),
              _ when retried == 'A' => _Box('A', log, builder: _leaf),
              _ => const Leaf('recovered'),
            },
          ),
        );
        final first = _boxes(root, 'A').single;

        step = 1;
        p.refresh();
        expect(_reportedByFlush(owner), 'bomb');
        expect(first.mounted, isFalse);
        step = 2;
        p.refresh();
        owner.flush();
        expect(owner.errors, isEmpty);

        final child = (root as BuildableElement).child!;
        expect(child, isNot(same(first)));
        expect(child.active, isTrue);
        if (retried == 'A') {
          expect((child.component as _Box).name, 'A');
          expect(log.where((e) => e == 'init A'), hasLength(2));
        } else {
          expect((child.component as Leaf).tag, 'recovered');
        }
        expect(_disposals(log), ['dispose A']);
      });
    }
  });

  test('a flush asked for from a dispose is refused, and the element it would '
      'have taken is not lost', () {
    final log = <String>[];
    final owner = RecordingBuildOwner();
    final g = GlobalKey();
    var drop = false;
    var qHolds = false;
    late _BoxState r, q;
    final built = <_BoxState>[];
    final disposed = <_BoxState>[];
    Component keyed() => _Box(
      'G',
      log,
      key: g,
      onDispose: disposed.add,
      builder: (s) {
        built.add(s);
        return const Leaf('g');
      },
    );
    // One instance, so the drop of D and G does not rebuild Q.
    final qBox = _Box(
      'Q',
      log,
      key: const ValueKey('q'),
      onInit: (s) => q = s,
      builder: (_) => qHolds ? keyed() : const Leaf('q'),
    );
    final root = owner.mountRoot(
      _Box(
        'R',
        log,
        onInit: (s) => r = s,
        builder: (_) => Node(
          'many',
          children: [
            if (!drop)
              _Box(
                'D',
                log,
                key: const ValueKey('d'),
                builder: _leaf,
                onDispose: (_) {
                  qHolds = true;
                  q.refresh();
                  owner.flush();
                },
              ),
            if (!drop) keyed(),
            qBox,
          ],
        ),
      ),
    );
    final first = built.single;
    drop = true;
    r.refresh();

    // The refusal leaves the dispose, so it is reported as its error.
    owner.flush();
    expect(
      owner.takeErrors().single.exception,
      isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('BuildOwner.flush() called while'),
      ),
    );
    expect(disposed, [same(first)]);

    owner.flush();
    final element = _boxes(_boxes(root, 'Q').single, 'G').single;
    expect(element.active, isTrue);
    expect(built.last, isNot(same(first)));
    expect(disposed, [same(first)]);
    expect(owner.errors, isEmpty);
  });

  group('a move under a new provider, after a lookup that found nothing,', () {
    late BuildOwner owner;
    late HostState host;

    Component tree(Component inner, GlobalKey key, {required bool provide}) {
      final moved = Node('moved', key: key, children: [inner]);
      return provide
          ? InheritedComponent<String>(value: 'v', child: moved)
          : Node('plain', children: [moved]);
    }

    void moveUnderProvider(Component inner) {
      final key = GlobalKey();
      owner = BuildOwner()
        ..mountRoot(
          Host(tree(inner, key, provide: false), (state) => host = state),
        );
      host.show(tree(inner, key, provide: true));
      owner.flush();
    }

    test('rebuilds the element that looked', () {
      final seen = <String?>[];
      moveUnderProvider(_Asker(seen));
      expect(seen, [null, 'v']);
    });

    test('runs didChangeDependencies on the State that looked, once', () {
      final log = <String>[];
      moveUnderProvider(_StatefulAsker(log));
      expect(log, ['didChange null', 'build null', 'didChange v', 'build v']);
    });
  });

  test('a StateCell set while its hook element is inactive is built when the '
      'element is taken again', () {
    final log = <String>[];
    final seen = <int>[];
    final cells = <StateCell<int>>[];
    final owner = BuildOwner();
    final g = GlobalKey();
    final hook = _CellHook(seen, log, cells);
    var right = false;
    late _BoxState r;
    owner.mountRoot(
      _Box(
        'R',
        log,
        onInit: (s) => r = s,
        builder: (_) {
          final moved = Node('moved', key: g, children: [hook]);
          return Node(
            'many',
            children: [
              Node('left', children: [if (!right) moved]),
              Node('right', children: [if (right) moved]),
            ],
          );
        },
      ),
    );
    right = true;
    r.refresh();
    owner.flush();

    expect(seen, [0, 1]);
    expect(cells.last, same(cells.first));
  });

  test('State.deactivate reads what is above it, for a dropped subtree and at '
      'unmountRoot', () {
    // The same tree, A dropped by a flush or taken down by unmountRoot.
    List<String?> lookups({required bool byFlush}) {
      final log = <String>[];
      final owner = BuildOwner();
      var drop = false;
      final found = <String?>[];
      late _BoxState r;
      void look(_BoxState s) =>
          found.add(s.context.getInheritedValueOfExactType<String>());
      owner.mountRoot(
        InheritedComponent<String>(
          value: 'v',
          child: _Box(
            'R',
            log,
            onInit: (s) => r = s,
            builder: (_) => drop
                ? const Leaf('none')
                : _Box(
                    'A',
                    log,
                    onDeactivate: look,
                    builder: (_) =>
                        _Box('A1', log, onDeactivate: look, builder: _leaf),
                  ),
          ),
        ),
      );
      if (byFlush) {
        drop = true;
        r.refresh();
        owner.flush();
      } else {
        owner.unmountRoot();
      }
      return found;
    }

    expect(lookups(byFlush: false), ['v', 'v']);
    expect(lookups(byFlush: true), ['v', 'v']);
  });

  test('unmountRoot called from a build is refused by name, and the element '
      'that called it stays with a stand-in', () {
    final log = <String>[];
    final owner = RecordingBuildOwner();
    var shutdown = false;
    late _BoxState r;
    final root = owner.mountRoot(
      _Box(
        'R',
        log,
        onInit: (s) => r = s,
        builder: (_) {
          if (shutdown) owner.unmountRoot();
          return _Box(
            'C${shutdown ? 1 : 0}',
            log,
            key: ValueKey(shutdown),
            builder: _leaf,
          );
        },
      ),
    );
    shutdown = true;
    r.refresh();

    expect(
      _reportedByFlush(owner),
      contains('BuildOwner.unmountRoot() called while'),
    );
    expect((root as BuildableElement).child!.component, isA<ErrorComponent>());
    expect(root.active, isTrue);
    expect(_disposals(log), ['dispose C0']);
    expect(log, isNot(contains('init C1')));

    owner.unmountRoot();
    expect(_disposals(log), ['dispose C0', 'dispose R']);
  });

  group('the component instance whose build threw,', () {
    setUp(() => _panelFails = false);

    test('handed over again, leaves the stand-in in place, and another '
        'instance replaces it', () {
      late HostState host;
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(Host(const _Panel('1'), (s) => host = s));
      const second = _Panel('2');
      _panelFails = true;
      host.show(second);
      expect(_reportedByFlush(owner), 'panel');
      _panelFails = false;
      host.show(second);
      owner.flush();
      expect(_tags(root), isEmpty);

      // ignore: prefer_const_constructors, another instance
      host.show(_Panel('2'));
      owner.flush();
      expect(_tags(root), ['2']);
      expect(owner.errors, isEmpty);
    });

    test('moved by its key to the place that shows its stand-in, is built '
        'there by the next mark', () {
      final g = GlobalKey(debugLabel: 'k');
      late HostState a, b;
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(
        Node(
          'root',
          children: [
            Host(const Leaf('a'), (s) => a = s),
            Host(_Panel('1', key: g), (s) => b = s),
          ],
        ),
      );
      final panel = elementsWhere(root, (e) => e.key == g).single;
      _panelFails = true;
      a.show(_Panel('2', key: g));
      b.show(const Leaf('b'));
      expect(_reportedByFlush(owner), 'panel');
      expect(elementsWhere(root, (e) => e.key == g), [same(panel)]);
      expect(_tags(root), ['b']);
      _panelFails = false;
      panel.markNeedsRebuild();
      owner.flush();
      expect(_tags(root), ['2', 'b']);
      expect(owner.errors, isEmpty);
    });

    test('takes back an element that was let go after its update threw, and '
        'builds it', () {
      final g = GlobalKey(debugLabel: 'k');
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(Node('root', children: [Node('1', key: g)]));
      final taken = elementsWhere(root, (e) => e.key == g).single;
      final second = Node('2', key: g, children: const [_InitPanel('2')]);
      Component moved() => Node(
        'root',
        children: [
          Node('in', children: [second]),
        ],
      );
      _panelFails = true;
      expect(() => root.update(moved()), throwsStateError);
      _panelFails = false;
      root.update(moved());
      owner.flush();
      expect(_tags(root), ['2']);
      expect(elementsWhere(root, (e) => e.key == g), [same(taken)]);
      expect(owner.errors, isEmpty);
    });
  });

  test('setState works again after a setState during build was refused', () {
    late _BoxState state;
    var pokeInBuild = false;
    var builds = 0;
    var announced = 0;
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(
      _Box(
        'S',
        <String>[],
        onInit: (s) => state = s,
        builder: (s) {
          builds++;
          if (pokeInBuild) s.refresh();
          return Leaf('$builds');
        },
      ),
    );
    owner.onNeedsFlush = () => announced++;
    pokeInBuild = true;
    state.refresh();
    expect(_reportedByFlush(owner), contains('setState during build'));
    pokeInBuild = false;
    announced = 0;
    state.refresh();
    owner.flush();
    expect([builds, announced, ..._tags(root)], [3, 1, '3']);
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
          _Box(
            'R',
            <String>[],
            builder: (_) {
              try {
                call(owner);
              } catch (e) {
                error = e;
              }
              return const Leaf('x');
            },
          ),
        );
        expect(error, isA<StateError>());
      });
    }

    test('a flush orphans no State', () {
      final log = <String>[];
      final owner = RecordingBuildOwner();
      var flushed = false;
      owner.mountRoot(
        _Box(
          'R',
          log,
          onInit: (s) => s.refresh(),
          builder: (_) => _Box(
            'B',
            log,
            builder: (_) => _Box(
              'C',
              log,
              builder: (_) {
                if (!flushed) {
                  flushed = true;
                  owner.flush();
                }
                return const Leaf('x');
              },
            ),
          ),
        ),
      );
      // The refusal the contract asks for, which the element C holds.
      expect(owner.takeErrors().single.exception, isStateError);
      expect(owner.hasRoot, isTrue);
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
      _Box(
        'D',
        <String>[],
        onDeactivate: (_) {
          try {
            owner.flush();
          } catch (e) {
            error = e;
          }
        },
        builder: _leaf,
      ),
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
