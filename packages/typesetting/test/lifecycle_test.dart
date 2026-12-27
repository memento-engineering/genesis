/// Regions under the tree's lifecycle: the region of a dropped element leaves
/// the render tree when the element is deactivated, and the region of one
/// moved by a `GlobalKey` joins it again, at its new place, when the element
/// is activated.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// The real [Box], logging each paint and layout of its region.
class _LoggedBox extends Box {
  const _LoggedBox(this.log, {required super.title, super.key})
    : super(children: const [Text('cargo')]);

  final List<String> log;

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _LoggedRenderBox(log, title: title, accent: accent);
}

class _LoggedRenderBox extends RenderBox {
  _LoggedRenderBox(this._log, {required super.title, super.accent});

  final List<String> _log;

  @override
  void paint(CellGrid grid) {
    _log.add('paint');
    super.paint(grid);
  }

  @override
  void performLayout() {
    _log.add('layout');
    super.performLayout();
  }
}

/// A leaf whose State marks [host] dirty while it is being disposed.
class _Leaving extends StatefulComponent {
  const _Leaving(this.host);

  final _HostState Function() host;

  @override
  State<_Leaving> createState() => _LeavingState();
}

class _LeavingState extends State<_Leaving> {
  @override
  void dispose() {
    component.host().report('gone');
    super.dispose();
  }

  @override
  Component build(BuildContext context) => const Text('here');
}

class _Host extends StatefulComponent {
  const _Host(this.onState);

  final void Function(_HostState state) onState;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String status = 'present';
  bool show = true;

  void report(String value) => setState(() => status = value);

  void remove() => setState(() => show = false);

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) => Box(
    title: 'host',
    children: [Text(status), if (show) _Leaving(() => this)],
  );
}

StageElement _mount(
  TreeBinding binding,
  List<Component> children, {
  void Function(FrameRecord frame)? onFrame,
}) {
  binding.attachRoot(
    Stage(
      width: 20,
      height: 12,
      sink: RecordingSink(),
      onFrame: onFrame,
      children: children,
    ),
  );
  return binding.rootElement! as StageElement;
}

List<RenderRegion> _regions(StageElement stage) => stage.region.regions;

/// Shows [child] and logs its disposal.
class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log, {this.child = const Group()});

  final String name;
  final List<String> log;
  final Component child;

  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void dispose() {
    component.log.add('dispose ${component.name}');
    super.dispose();
  }

  @override
  Component build(BuildContext context) => component.child;
}

/// A component driven from outside through its state.
class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder);

  final void Function(_LiveState state) onState;
  final Component Function(_LiveState state) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  int n = 0;
  int builds = 0;

  void set(int value) => setState(() => n = value);

  void poke() => setState(() {});

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) {
    builds++;
    return component.builder(this);
  }
}

class _Provide extends StatefulComponent {
  const _Provide(this.value);

  final int value;

  @override
  State<_Provide> createState() => _ProvideState();
}

class _ProvideState extends State<_Provide> {
  @override
  Component build(BuildContext context) => InheritedComponent<int>(
    value: component.value,
    child: const _Dependent(),
  );
}

class _Dependent extends StatelessComponent {
  const _Dependent();

  @override
  Component build(BuildContext context) =>
      Text('v${context.dependOnInheritedValueOfExactType<int>()}');
}

/// The first element under [root], in tree order, that satisfies [test].
Element _find(Element root, bool Function(Element element) test) {
  Element? found;
  void walk(Element e) {
    if (found != null) return;
    if (test(e)) {
      found = e;
      return;
    }
    e.visitChildren(walk);
  }

  walk(root);
  return found!;
}

void main() {
  const cargoKey = GlobalValueKey<String>('cargo');

  // Both orders: the old place rebuilt before the new one, and after it.
  for (final (from, to) in [(0, 1), (1, 0)]) {
    test(
      'a Box moved by a GlobalValueKey from parent $from to parent $to is '
      'the same element, painted at its new place, its old rect cleared',
      () async {
        final at = StreamController<int>();
        final log = <String>[];
        final binding = TreeBinding();
        final stage = _mount(binding, [
          Watch<int>(
            at.stream,
            (holder) => Box(
              title: 'root',
              children: [
                for (var i = 0; i < 2; i++)
                  Box(
                    title: 'p$i',
                    key: ValueKey('p$i'),
                    children: [
                      if (holder == i)
                        _LoggedBox(log, title: 'c', key: cargoKey),
                    ],
                  ),
              ],
            ),
            initialValue: from,
          ),
        ]);
        RenderRegion parent(int i) => _regions(stage).single.regions[i];
        final cargo = parent(from).regions.single;
        final oldRect = cargo.rect;
        log.clear();

        at.add(to);
        await pumpEventQueue();

        final moved = parent(to).regions.single;
        expect(identical(moved, cargo), isTrue);
        expect(identical(moved.parent, parent(to)), isTrue);
        expect(moved.owner, isNotNull);
        expect(parent(from).regions, isEmpty);
        expect(moved.rect, isNot(oldRect));
        expect(log, containsAllInOrder(['layout', 'paint']));
        expect(log.where((e) => e == 'paint'), hasLength(1));
        expect(
          stage.grid.frontToString().trimRight().split('\n'),
          to == 1
              ? [
                  '┌─ root ───────────┐',
                  '│ ┌─ p0 ─────────┐ │',
                  '│ └──────────────┘ │',
                  '│ ┌─ p1 ─────────┐ │',
                  '│ │ ┌─ c ──────┐ │ │',
                  '│ │ │ cargo    │ │ │',
                  '│ │ └──────────┘ │ │',
                  '│ └──────────────┘ │',
                  '└──────────────────┘',
                ]
              : [
                  '┌─ root ───────────┐',
                  '│ ┌─ p0 ─────────┐ │',
                  '│ │ ┌─ c ──────┐ │ │',
                  '│ │ │ cargo    │ │ │',
                  '│ │ └──────────┘ │ │',
                  '│ └──────────────┘ │',
                  '│ ┌─ p1 ─────────┐ │',
                  '│ └──────────────┘ │',
                  '└──────────────────┘',
                ],
        );

        binding.dispose();
        await at.close();
      },
    );
  }

  test('a removed Box is not laid out or painted in the frame that removes it, '
      'and its cells are cleared', () async {
    final show = StreamController<bool>();
    final log = <String>[];
    final binding = TreeBinding();
    late final RenderRegion box;
    final stage = _mount(binding, [
      const Text('above'),
      // Last in the flow, so no other rect moves when it goes.
      Watch<bool>(show.stream, (visible) {
        if (visible) return _LoggedBox(log, title: 'gone');
        // A repaint queued in the removing frame must not survive removal.
        box.markNeedsPaint();
        return const Group();
      }, initialValue: true),
    ]);
    box = _regions(stage).last;
    final boxElement = _find(stage, (e) => e.component is _LoggedBox);
    log.clear();

    show.add(false);
    await pumpEventQueue();

    expect(log, isEmpty);
    expect(boxElement.mounted, isFalse);
    expect(box.parent, isNull);
    expect(box.owner, isNull);
    expect(stage.grid.frontToString().trimRight(), 'above');

    binding.dispose();
    await show.close();
  });

  test('work raised by a dispose at the end of a flush gets a follow-up '
      'frame', () async {
    late _HostState host;
    final records = <FrameRecord>[];
    final binding = TreeBinding();
    final stage = _mount(binding, [
      _Host((state) => host = state),
    ], onFrame: records.add);

    host.remove();
    await pumpEventQueue();

    expect(stage.grid.frontToString(), contains('gone'));
    expect(records, hasLength(3));

    binding.dispose();
  });

  test('a Stage replaced by another in one flush hands the surface over, and '
      'the owner is released when the binding is disposed', () async {
    final second = StreamController<bool>();
    final binding = TreeBinding();
    final sinks = [RecordingSink(), RecordingSink()];
    binding.attachRoot(
      Watch<bool>(second.stream, (swapped) {
        final i = swapped ? 1 : 0;
        return Stage(
          key: ValueKey(i),
          width: 10,
          height: 2,
          sink: sinks[i],
          children: [Text('stage $i')],
        );
      }, initialValue: false),
    );

    second.add(true);
    await pumpEventQueue();

    expect(sinks[0].payloads, hasLength(1), reason: 'only its frame 0');
    expect(sinks[1].payloads, hasLength(1));

    binding.dispose();
    expect(binding.owner.onNeedsFlush, isNull);
    await second.close();
  });

  for (final inFrame in [false, true]) {
    test('a child dropped by a direct update made '
        '${inFrame ? 'from onFrame' : 'outside a frame'} is unmounted and the '
        'stage goes on flushing', () async {
      final log = <String>[];
      late _LiveState other;
      void Function()? onFrame;
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 10,
          height: 4,
          sink: RecordingSink(),
          onFrame: (_) {
            final run = onFrame;
            onFrame = null;
            run?.call();
          },
          children: [
            _Logged('ctl', log, child: _Logged('gone', log)),
            _Live((s) => other = s, (_) => const Group()),
          ],
        ),
      );
      final ctl = _find(binding.rootElement!, (e) => e.component is _Logged);
      void update() => ctl.update(_Logged('ctl', log, child: const Group()));
      await pumpEventQueue();
      if (inFrame) {
        onFrame = update;
        // Group is no render element, so the rebuild alone gives a frame.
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

  test('a direct update made in onFrame is drawn, and so is a later '
      'setState elsewhere', () async {
    late _LiveState other;
    void Function()? hook;
    final binding = TreeBinding();
    binding.attachRoot(
      Stage(
        width: 20,
        height: 4,
        sink: RecordingSink(),
        onFrame: (_) {
          final h = hook;
          hook = null;
          h?.call();
        },
        children: [
          const _Provide(1),
          _Live((s) => other = s, (s) => Text('n${s.n}')),
        ],
      ),
    );
    final stage = binding.rootElement! as StageElement;
    String screen() => stage.grid.frontToString();
    await pumpEventQueue();
    expect(screen(), allOf(contains('v1'), contains('n0')));

    final p = _find(stage, (e) => e.component is _Provide);
    hook = () => p.update(const _Provide(2));
    other.set(1);
    await pumpEventQueue();
    expect(hook, isNull);
    final afterUpdate = screen();
    other.set(7);
    await pumpEventQueue();
    final afterSet = screen();
    expect(
      [afterUpdate.contains('v2'), afterSet.contains('n7')],
      [true, true],
      reason: 'after update: $afterUpdate / after setState: $afterSet',
    );
  });
}
