// Guards what a stage shows and records when a GlobalKey moves a region, or
// the stage itself: including a relayout asked for while the region is out of
// the tree, a region its parent never placed, a region that changes stages
// between a stage's render step and its paint, and a stage that is moved
// inside another stage, or only seems to be because the component that built
// it moves there.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A component driven from outside through its state.
class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder);

  final void Function(_LiveState state) onState;
  final Component Function(int n) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  int n = 0;

  void set(int value) => setState(() => n = value);

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) => component.builder(n);
}

/// A stateless wrapper, to move its child one element down.
class _Wrapper extends StatelessComponent {
  const _Wrapper(this.child, {super.key});

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// A list of children with no render object of its own.
class _Group extends Component {
  const _Group(this.children, {super.key});

  final List<Component> children;

  @override
  Element createElement() => _GroupElement(this);
}

class _GroupElement extends Element {
  _GroupElement(_Group super.component);

  List<Element> _children = const [];

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    _children = updateChildren(_children, (component as _Group).children);
    super.performRebuild();
  }

  @override
  void visitChildren(void Function(Element child) visitor) =>
      _children.forEach(visitor);

  @override
  void forgetChild(Element child) {
    _children = [
      for (final held in _children)
        if (!identical(held, child)) held,
    ];
    super.forgetChild(child);
  }
}

/// A region the test holds: it shows [text] on its first row and takes [rows]
/// rows.
class _Region extends RenderRegion {
  _Region(this.text);

  final String text;
  int rows = 1;

  @override
  int get flowHeight => rows;

  @override
  void paint(CellGrid grid) {
    clearRect(grid);
    grid.putText(rect.left, rect.top, text);
  }
}

/// Puts [region] in the tree, with [child] beneath it. The region does not lay
/// its children out, so a child is never placed.
class _Shown extends RenderComponent {
  const _Shown(this.region, {this.child, super.key});

  final _Region region;
  final Component? child;

  @override
  RenderElement createElement() => _ShownElement(this);

  @override
  _Region createRenderObject(BuildContext context) => region;
}

class _ShownElement extends RenderElement {
  _ShownElement(_Shown super.component);

  Element? _child;

  void _reconcile() {
    final child = (component as _Shown).child;
    _child = updateChild(_child, child, null);
  }

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    _reconcile();
    super.performRebuild();
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }
}

/// Every stage beneath [root], in tree order.
List<StageElement> _stagesBeneath(Element root) {
  final stages = <StageElement>[];
  void visit(Element element) {
    if (element is StageElement) stages.add(element);
    element.visitChildren(visit);
  }

  visit(root);
  return stages;
}

/// The rows of the front buffer, right-trimmed and joined by `/`.
String _front(StageElement stage) => stage.grid
    .frontToString()
    .split('\n')
    .map((line) => line.trimRight())
    .join('/');

void main() {
  test('a region moved to a stage that registered earlier is cleared from '
      'the stage it left', () async {
    late _LiveState from;
    late _LiveState to;
    final moved = Text('moved', key: GlobalKey());
    final source = Stage(
      width: 12,
      height: 6,
      sink: RecordingSink(),
      children: [
        const Text('keep'),
        _Live((s) => from = s, (n) => n == 0 ? moved : const _Group([])),
      ],
    );
    final target = Stage(
      width: 3,
      height: 6,
      sink: RecordingSink(),
      children: [
        Box(
          title: 'b',
          children: [
            _Live((s) => to = s, (n) => n == 1 ? moved : const _Group([])),
          ],
        ),
      ],
    );
    // The target mounts first, so its render owner registers first.
    final binding = TreeBinding()..attachRoot(_Group([target, source]));
    addTearDown(binding.dispose);

    from.set(1);
    to.set(1);
    await pumpEventQueue();

    expect(_front(_stagesBeneath(binding.rootElement!)[1]), 'keep/////');
  });

  test('a Box taken back at the same place, unchanged, is not painted '
      'again', () async {
    final records = <FrameRecord>[];
    late _LiveState live;
    final box = Box(key: GlobalKey(), title: 'x', children: const [Text('a')]);
    final sink = RecordingSink();
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 12,
          height: 6,
          sink: sink,
          onFrame: records.add,
          children: [
            const Text('top'),
            _Live((s) => live = s, (n) => n == 0 ? box : _Wrapper(box)),
          ],
        ),
      );
    addTearDown(binding.dispose);
    final stage = binding.rootElement! as StageElement;
    final before = _front(stage);
    expect(sink.payloads, hasLength(1));

    live.set(1);
    await pumpEventQueue();

    expect([for (final f in records) f.repainted.length], [4, 0]);
    expect(stage.lastFrame!.repainted, isEmpty);
    expect(stage.lastFrame!.bytes, isEmpty);
    expect(sink.payloads, hasLength(1));
    expect(_front(stage), before);
    expect(before, startsWith('top/'));
  });

  test('a Stage taken back at the same place, unchanged, records a frame '
      'that paints nothing', () async {
    late _LiveState live;
    final frames = <FrameRecord>[];
    final sink = RecordingSink();
    final moved = Stage(
      key: GlobalKey(),
      width: 12,
      height: 6,
      sink: sink,
      onFrame: frames.add,
      children: const [
        Box(title: 'x', children: [Text('a')]),
      ],
    );
    final binding = TreeBinding()
      ..attachRoot(
        _Live((s) => live = s, (n) => n == 0 ? moved : _Wrapper(moved)),
      );
    addTearDown(binding.dispose);
    final before = _front(_stagesBeneath(binding.rootElement!).single);
    expect(sink.payloads, hasLength(1));

    live.set(1);
    await pumpEventQueue();

    expect(frames, hasLength(2));
    expect(frames.last.rebuilt, hasLength(1));
    expect(frames.last.repainted, isEmpty);
    expect(frames.last.bytes, isEmpty);
    expect(sink.payloads, hasLength(1));
    expect(_front(_stagesBeneath(binding.rootElement!).single), before);
    expect(before, contains('a'));
  });

  test('a relayout asked for while a keyed region is out of the tree is done '
      'when the region is taken back at its place', () {
    late _LiveState live;
    late _LiveState failing;
    final region = _Region('a');
    final kept = _Shown(region, key: GlobalKey());
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 8,
          height: 5,
          sink: RecordingSink(),
          children: [
            _Live(
              (s) => live = s,
              (n) => switch (n) {
                0 => kept,
                1 => const Text('gone'),
                _ => _Wrapper(kept),
              },
            ),
            _Live(
              (s) => failing = s,
              (n) => n == 1 ? throw StateError('build') : const Text('x'),
            ),
          ],
        ),
      );
    addTearDown(binding.dispose);
    // The failed build ends the frame with the region still out of the tree.
    live.set(1);
    failing.set(1);
    expect(binding.pump, throwsStateError);
    region
      ..rows = 3
      ..markNeedsLayout();

    live.set(2);
    failing.set(2);
    binding
      ..pump()
      ..pump();

    expect(_front(binding.rootElement! as StageElement), 'a///x/');
  });

  test('a child that its parent never placed leaves no cells behind when it '
      'goes', () {
    late _LiveState under;
    late _LiveState beside;
    final parent = _Region('p');
    final kept = _Shown(_Region('a'), key: GlobalKey());
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 4,
          height: 4,
          sink: RecordingSink(),
          children: [
            _Shown(
              parent,
              child: _Live(
                (s) => under = s,
                (n) => n == 1 ? kept : const Text(''),
              ),
            ),
            _Live((s) => beside = s, (n) => n == 0 ? kept : const Text('t')),
          ],
        ),
      );
    addTearDown(binding.dispose);
    under.set(1);
    beside.set(1);
    parent.rows = 3;
    binding.pump();

    under.set(2);
    binding
      ..pump()
      ..pump();

    expect(_front(binding.rootElement! as StageElement), 'p///t');
  });

  test('a region that joins a stage between its layout and its paint, and '
      'leaves again before the next frame, leaves no cells', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    const key = GlobalValueKey<String>('k');
    const groupA = ValueKey('ga');
    const groupB = ValueKey('gb');
    void Function()? onFrameA;
    binding.attachRoot(
      _Group([
        Stage(
          width: 6,
          height: 3,
          sink: RecordingSink(),
          onFrame: (_) => onFrameA?.call(),
          children: const [
            Text('a0'),
            _Group([Text('a1'), Text('KEY', key: key)], key: groupA),
          ],
        ),
        Stage(
          width: 6,
          height: 3,
          sink: RecordingSink(),
          children: const [
            Text('b0'),
            _Group([], key: groupB),
          ],
        ),
      ]),
    );
    final stages = <StageElement>[];
    late _GroupElement inA;
    late _GroupElement inB;
    void visit(Element element) {
      if (element is StageElement) stages.add(element);
      if (element.component.key == groupA) inA = element as _GroupElement;
      if (element.component.key == groupB) inB = element as _GroupElement;
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    final [a, b] = stages;
    // In the paint step, after the render step of both stages: move the keyed
    // region from A to B.
    onFrameA = () {
      onFrameA = null;
      inA.update(const _Group([Text('a1')], key: groupA));
      inB.update(const _Group([Text('KEY', key: key)], key: groupB));
    };
    a.region.markNeedsPaint();
    binding.pump();
    // Back to A, before another frame runs.
    inB.update(const _Group([], key: groupB));
    inA.update(const _Group([Text('a1'), Text('KEY', key: key)], key: groupA));
    for (var i = 0; i < 3; i++) {
      binding.pump();
    }

    expect(_front(a), 'a0/a1/KEY');
    expect(_front(b), 'b0//');
  });

  test('a keyed wrapper that moves into a stage, and no longer builds to a '
      'stage itself, is shown', () {
    const key = GlobalValueKey<String>('w');
    Component tree({required bool moved}) => _Group([
      Stage(
        width: 6,
        height: 2,
        sink: RecordingSink(),
        children: [
          const Text('top'),
          if (moved) const _Wrapper(Text('hi'), key: key),
        ],
      ),
      if (!moved)
        _Wrapper(Stage(width: 6, height: 2, sink: RecordingSink()), key: key),
    ]);

    late _LiveState live;
    final binding = TreeBinding()
      ..attachRoot(_Live((s) => live = s, (n) => tree(moved: n > 0)));
    addTearDown(binding.dispose);
    // The tree that is moved to mounts from nothing without an error.
    final fresh = TreeBinding();
    addTearDown(fresh.dispose);
    fresh.attachRoot(tree(moved: true));

    final errors = <Object>[];
    for (var i = 1; i <= 4; i++) {
      live.set(i);
      try {
        binding.pump();
      } on StateError catch (error) {
        errors.add(error);
      }
    }

    expect(errors, isEmpty);
    expect(_front(_stagesBeneath(binding.rootElement!).first), 'top/hi');
  });

  test('a keyed child directly beneath a stage moves to another stage', () {
    final key = GlobalKey();
    late _LiveState live;
    Stage stage(List<Component> children) =>
        Stage(width: 4, height: 1, sink: RecordingSink(), children: children);
    final binding = TreeBinding()
      ..attachRoot(
        _Live(
          (s) => live = s,
          (n) => _Group([
            stage([if (n == 1) Text('a', key: key)]),
            stage([if (n == 0) Text('a', key: key)]),
          ]),
        ),
      );
    addTearDown(binding.dispose);
    final [first, second] = _stagesBeneath(binding.rootElement!);
    final region = second.region.regions.single;

    live.set(1);
    binding.pump();

    expect(first.region.regions.single, same(region));
    expect(second.region.regions, isEmpty);
    expect(_front(first), 'a');
    expect(_front(second), '');
  });

  test('a stage moved inside another stage fails every frame and paints '
      'nothing until it is moved out, while the other stage goes on', () {
    late _LiveState root;
    late _LiveState text;
    final sinkA = RecordingSink();
    final sinkB = RecordingSink();
    final recordsB = <FrameRecord>[];
    final textA = _Live((s) => text = s, (n) => Text(n == 0 ? 'top' : 'new'));
    final stageB = Stage(
      key: GlobalKey(),
      width: 8,
      height: 3,
      sink: sinkB,
      onFrame: recordsB.add,
      children: const [Text('inner')],
    );
    // At 1, B stands inside A; otherwise the two are side by side.
    final binding = TreeBinding(owner: RecordingBuildOwner())
      ..attachRoot(
        _Live(
          (s) => root = s,
          (n) => _Group([
            Stage(
              width: 8,
              height: 3,
              sink: sinkA,
              children: [textA, if (n == 1) stageB],
            ),
            if (n != 1) stageB,
          ]),
        ),
      );
    addTearDown(binding.dispose);
    final [a, b] = _stagesBeneath(binding.rootElement!);
    final nested = [
      isA<StateError>().having(
        (error) => error.message,
        'message',
        contains('A Stage cannot stand inside another Stage'),
      ),
    ];
    expect(_front(a), 'top//');
    expect(_front(b), 'inner//');
    expect(sinkA.payloads, hasLength(1));
    expect(sinkB.payloads, hasLength(1));
    expect(recordsB, hasLength(1));

    root.set(1);
    expect(reportedBy(binding, binding.pump), nested);

    expect(_stagesBeneath(binding.rootElement!), [same(a), same(b)]);
    expect(sinkB.payloads, hasLength(1));
    expect(recordsB, hasLength(1));
    expect(_front(a), 'top//');
    expect(sinkA.payloads, hasLength(1));

    text.set(1);
    expect(reportedBy(binding, binding.pump), nested);

    expect(_front(a), 'new//');
    expect(sinkA.payloads, hasLength(2));
    expect(sinkB.payloads, hasLength(1));
    expect(recordsB, hasLength(1));

    // Nothing changed: the place of B is judged again all the same.
    expect(reportedBy(binding, binding.pump), nested);

    root.set(2);
    expect(reportedBy(binding, binding.pump), isEmpty);

    expect(_front(a), 'new//');
    expect(_front(b), 'inner//');
    // B's cells never changed, so it has nothing new to write.
    expect(sinkB.payloads, hasLength(1));
    expect(recordsB, hasLength(2));
    expect(b.lastFrame!.bytes, isEmpty);
    expect(reportedBy(binding, binding.pump), isEmpty);
  });
}
