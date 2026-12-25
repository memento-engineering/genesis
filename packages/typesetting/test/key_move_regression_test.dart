// Guards what a stage shows and records when a GlobalKey moves a region, or
// the stage itself.
import 'package:genesis_tree/genesis_tree.dart';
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
}
