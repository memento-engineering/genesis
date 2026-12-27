// Guards the order in which a stage paints its dirty regions: by depth in the
// render tree, parents first, then in the order the regions were created. It
// also guards what a throwing painter leaves behind under that order.
import 'dart:convert';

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

/// A stateless wrapper: one more element, no more render depth.
class _Wrapper extends StatelessComponent {
  const _Wrapper(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// A region that fills its rows with [text] and tells [onPaint] when it has.
///
/// It always takes [rows] rows itself and places each child at the child's
/// own height, so a child taller than its parent overflows onto what is
/// below.
class _Region extends RenderRegion {
  _Region(this.text, {this.rows = 1});

  String text;
  final int rows;
  void Function()? onPaint;

  @override
  int get flowHeight => rows;

  @override
  void performLayout() {
    for (final region in regions) {
      region.layout(
        Rect.fromLTWH(rect.left, rect.top, rect.width, region.flowHeight),
      );
    }
  }

  @override
  void paint(CellGrid grid) {
    clearRect(grid);
    for (var y = rect.top; y < rect.bottom; y++) {
      grid.putText(rect.left, y, text);
    }
    onPaint?.call();
  }
}

/// Puts [region] in the tree, over [children].
class _Painted extends RenderComponent {
  const _Painted(this.region, [this.children = const []]);

  final _Region region;
  final List<Component> children;

  @override
  RenderElement createElement() => _PaintedElement(this);

  @override
  _Region createRenderObject(BuildContext context) => region;

  @override
  void updateRenderObject(BuildContext context, _Region object) {
    object
      ..markNeedsLayout()
      ..markNeedsPaint();
  }
}

class _PaintedElement extends RenderElement {
  _PaintedElement(_Painted super.component);

  List<Element> _children = const [];

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _children = updateChildren(_children, (component as _Painted).children);
  }

  @override
  void visitChildren(void Function(Element child) visitor) =>
      _children.forEach(visitor);
}

/// The rows of the front buffer, right-trimmed and joined by `/`.
String _front(StageElement stage) => stage.grid
    .frontToString()
    .split('\n')
    .map((line) => line.trimRight())
    .join('/');

Rect _row(int y) => Rect.fromLTWH(0, y, 10, 1);

void main() {
  test('dirty regions paint parents first, then in creation order, whatever '
      'their place in the tree', () {
    // Created in this order, which is not the order they stand in.
    final first = _Region('first');
    final parent = _Region('parent');
    final child = _Region('child');
    final last = _Region('last');
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 10,
          height: 4,
          sink: RecordingSink(),
          children: [
            _Painted(last),
            _Painted(parent, [_Painted(child)]),
            _Wrapper(_Wrapper(_Painted(first))),
          ],
        ),
      );
    addTearDown(binding.dispose);
    final order = <String>[];
    for (final region in [first, parent, child, last]) {
      final name = region.text;
      region.onPaint = () => order.add(name);
    }

    child.markNeedsPaint();
    last.markNeedsPaint();
    first.markNeedsPaint();
    binding.pump();

    // The child is one level deeper than the others, so it comes after them.
    expect(order, ['first', 'last', 'child']);

    order.clear();
    child.markNeedsPaint();
    parent.markNeedsPaint();
    binding.pump();

    // The parent's subtree paint reaches the child: once, after the parent.
    expect(order, ['parent', 'child']);
  });

  test('render depth, not element depth, decides which of two overlapping '
      'regions is on top after a repaint', () {
    final child = _Region('c', rows: 2);
    final sibling = _Region('b');
    final sink = RecordingSink();
    final binding = TreeBinding()
      ..attachRoot(
        Stage(
          width: 12,
          height: 6,
          sink: sink,
          children: [
            _Painted(_Region(''), [_Painted(child)]),
            _Wrapper(_Wrapper(_Wrapper(_Wrapper(_Painted(sibling))))),
          ],
        ),
      );
    addTearDown(binding.dispose);
    final stage = binding.rootElement! as StageElement;
    // The mount paints the whole tree in tree order.
    expect(_front(stage), 'c/b////');
    final order = <String>[];
    child.onPaint = () => order.add('child');
    sibling.onPaint = () => order.add('sibling');

    child.markNeedsPaint();
    sibling.markNeedsPaint();
    binding.pump();

    // The sibling is shallower in the render tree, so the child paints over
    // the row they share.
    expect(order, ['sibling', 'child']);
    expect(_front(stage), 'c/c////');
    expect(stage.lastFrame!.changes, hasLength(1));
    expect(sink.payloads, hasLength(2));
    expect(sink.payloads.last, stage.lastFrame!.bytes);
    expect(utf8.decode(stage.lastFrame!.bytes), '\x1B[2;1H\x1B[0mc\x1B[0m');
  });

  test('regions a throwing painter left unreached are painted by the next '
      'frame, and the one that threw is not retried', () {
    final records = <FrameRecord>[];
    late _LiveState a;
    late _LiveState c;
    late _LiveState d;
    final regions = [_Region('a0'), _Region('c0'), _Region('d0')];
    Component painted(int i, String name, int n) {
      regions[i].text = '$name$n';
      return _Painted(regions[i]);
    }

    final binding = TreeBinding(owner: RecordingBuildOwner())
      ..attachRoot(
        Stage(
          width: 10,
          height: 3,
          sink: RecordingSink(),
          onFrame: records.add,
          children: [
            _Wrapper(_Wrapper(_Live((s) => a = s, (n) => painted(0, 'a', n)))),
            _Live((s) => c = s, (n) => painted(1, 'c', n)),
            _Live((s) => d = s, (n) => painted(2, 'd', n)),
          ],
        ),
      );
    addTearDown(binding.dispose);
    final stage = binding.rootElement! as StageElement;
    final order = <String>[];
    var armed = true;
    regions[0].onPaint = () {
      order.add('a');
      if (!armed) return;
      armed = false;
      throw StateError('paint');
    };
    regions[1].onPaint = () => order.add('c');
    regions[2].onPaint = () => order.add('d');

    a.set(1);
    c.set(1);
    expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
    expect(order, ['a']);
    expect(records, hasLength(1));

    order.clear();
    d.set(1);
    binding.pump();

    expect(order, ['c', 'd']);
    expect(stage.lastFrame!.repainted, {_row(1), _row(2)});
    expect(_front(stage), 'a1/c1/d1');
  });

  test('a region that threw and asks for paint again is painted before the '
      'regions created after it', () {
    final a = _Region('a');
    final b = _Region('b');
    final sink = RecordingSink();
    final binding = TreeBinding(owner: RecordingBuildOwner())
      ..attachRoot(
        Stage(
          width: 12,
          height: 6,
          sink: sink,
          children: [_Wrapper(_Wrapper(_Painted(a))), _Painted(b)],
        ),
      );
    addTearDown(binding.dispose);
    final stage = binding.rootElement! as StageElement;
    final order = <String>[];
    var armed = true;
    a.onPaint = () {
      order.add('a');
      if (!armed) return;
      armed = false;
      throw StateError('paint');
    };
    b.onPaint = () => order.add('b');
    a.markNeedsPaint();
    b.markNeedsPaint();
    expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
    expect(order, ['a']);

    order.clear();
    a.markNeedsPaint();
    binding.pump();

    expect(order, ['a', 'b']);
    expect(stage.lastFrame!.repainted, hasLength(2));
    expect(stage.lastFrame!.bytes, isEmpty);
    expect(sink.payloads, hasLength(1));
    expect(_front(stage), 'a/b////');
  });
}
