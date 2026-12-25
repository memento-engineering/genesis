/// Render elements under the tree's lifecycle: a dropped render element leaves
/// the render tree when it is deactivated, and one moved by a `GlobalKey`
/// joins it again, at its new place, when it is activated.
library;

import 'dart:async';

import 'package:genesis_perception/genesis_perception.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// The real [Box], logging each paint and layout of its element.
class _LoggedBox extends Box {
  const _LoggedBox(this.log, {required super.title, super.key})
    : super(children: const [Text('cargo')]);

  final List<String> log;

  @override
  BoxElement createElement() => _LoggedBoxElement(this);
}

class _LoggedBoxElement extends BoxElement {
  _LoggedBoxElement(_LoggedBox super.component);

  List<String> get _log => (component as _LoggedBox).log;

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

StageElement _mount(BuildOwner owner, List<Component> children) =>
    owner.mountRoot(
          Stage(
            width: 20,
            height: 12,
            sink: RecordingSink(),
            children: children,
          ),
        )
        as StageElement;

List<RenderElement> _boxes(StageElement stage) => stage.renderChildren;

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
        final owner = BuildOwner();
        final stage = _mount(owner, [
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
        RenderElement parent(int i) => _boxes(stage).single.renderChildren[i];
        final cargo = parent(from).renderChildren.single;
        final oldRect = cargo.rect;
        log.clear();

        at.add(to);
        await pumpEventQueue();

        final moved = parent(to).renderChildren.single;
        expect(identical(moved, cargo), isTrue);
        expect(identical(moved.renderParent, parent(to)), isTrue);
        expect(moved.binding, isNotNull);
        expect(parent(from).renderChildren, isEmpty);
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

        owner.dispose();
        await at.close();
      },
    );
  }

  test('a removed Box is not laid out or painted in the frame that removes it, '
      'and its cells are cleared', () async {
    final show = StreamController<bool>();
    final log = <String>[];
    final owner = BuildOwner();
    late final RenderElement box;
    final stage = _mount(owner, [
      const Text('above'),
      // Last in the flow, so no other rect moves when it goes.
      Watch<bool>(show.stream, (visible) {
        if (visible) return _LoggedBox(log, title: 'gone');
        // A repaint queued in the removing frame must not survive removal.
        box.markNeedsPaint();
        return const Node('empty');
      }, initialValue: true),
    ]);
    box = _boxes(stage).last;
    log.clear();

    show.add(false);
    await pumpEventQueue();

    expect(log, isEmpty);
    expect(box.mounted, isFalse);
    expect(box.renderParent, isNull);
    expect(box.binding, isNull);
    expect(stage.grid.frontToString().trimRight(), 'above');

    owner.dispose();
    await show.close();
  });

  test('work raised by a dispose at the end of a flush gets a follow-up '
      'frame', () async {
    late _HostState host;
    final owner = BuildOwner();
    final stage = _mount(owner, [_Host((state) => host = state)]);

    host.remove();
    await pumpEventQueue();

    expect(stage.grid.frontToString(), contains('gone'));
    expect(stage.frames, hasLength(3));

    owner.dispose();
  });

  test(
    'a Stage replaced by another in one flush hands the owner over',
    () async {
      final second = StreamController<bool>();
      final owner = BuildOwner();
      final sinks = [RecordingSink(), RecordingSink()];
      owner.mountRoot(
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

      owner.dispose();
      expect(owner.onNeedsFlush, isNull);
      await second.close();
    },
  );
}
