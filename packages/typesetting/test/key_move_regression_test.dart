// Guards what a stage shows and records when a GlobalKey moves a region, or
// the stage itself: including a relayout asked for while the region is out of
// the tree, and a region its parent never placed.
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
  const _Wrapper(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// A list of children with no render object of its own.
class _Group extends Component {
  const _Group(this.children);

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
    _child = updateChild(
      _child,
      child == null ? null : renderScopeFor(child),
      null,
    );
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
    late _LiveState live;
    final box = Box(key: GlobalKey(), title: 'x', children: const [Text('a')]);
    final sink = RecordingSink();
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 12,
          height: 6,
          sink: sink,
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

    expect([for (final f in stage.frames) f.repainted.length], [4, 0]);
    expect(stage.frames.last.repainted, isEmpty);
    expect(stage.frames.last.bytes, isEmpty);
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
}
