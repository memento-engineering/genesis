// Guards the work a stage still owes: what a throwing frame left, a relayout
// asked for too late for the running frame, a repaint the running paint step
// still serves, the record of the first build after a failed one, and a
// childrenChanged hook that threw before it could run to the end.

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

/// A region the test holds: it shows [text] on its first row, takes [rows]
/// rows, and runs a hook in its layout, before its paint and after it.
class _Region extends RenderRegion {
  _Region(this.text);

  String text;
  int rows = 1;
  void Function()? onLayout;
  void Function()? beforePaint;
  void Function()? onPaint;

  @override
  int get flowHeight => rows;

  @override
  void performLayout() => onLayout?.call();

  @override
  void paint(CellGrid grid) {
    beforePaint?.call();
    clearRect(grid);
    grid.putText(rect.left, rect.top, text);
    onPaint?.call();
  }
}

/// Puts [region] in the tree. A rebuild gives it [text], if there is one, and
/// has it laid out and painted again.
class _Painted extends RenderComponent {
  const _Painted(this.region, [this.text]);

  final _Region region;
  final String? text;

  @override
  RenderElement createElement() => _PaintedElement(this);

  @override
  _Region createRenderObject(BuildContext context) =>
      region..text = text ?? region.text;

  @override
  void updateRenderObject(BuildContext context, _Region object) {
    object
      ..text = text ?? object.text
      ..markNeedsLayout()
      ..markNeedsPaint();
  }
}

class _PaintedElement extends RenderElement {
  _PaintedElement(_Painted super.component);
}

/// A region that stacks its children, and whose [childrenChanged] can be made
/// to throw once before it reaches `super`.
class _HookedRegion extends RenderRegion {
  bool throwOnce = false;

  @override
  int get flowHeight =>
      regions.fold(0, (height, region) => height + region.flowHeight);

  @override
  void childrenChanged() {
    if (throwOnce) {
      throwOnce = false;
      throw StateError('childrenChanged');
    }
    super.childrenChanged();
  }

  @override
  void performLayout() {
    var y = rect.top;
    for (final region in regions) {
      region.layout(Rect.fromLTWH(rect.left, y, rect.width, region.flowHeight));
      y += region.flowHeight;
    }
  }

  @override
  void paint(CellGrid grid) => clearRect(grid);
}

/// Puts [region] in the tree, with [children] beneath it.
class _Hooked extends RenderComponent {
  const _Hooked(this.region, this.children);

  final _HookedRegion region;
  final List<Component> children;

  @override
  RenderElement createElement() => _HookedElement(this);

  @override
  _HookedRegion createRenderObject(BuildContext context) => region;
}

class _HookedElement extends RenderElement {
  _HookedElement(_Hooked super.component);

  List<Element> _children = const [];

  void _reconcile() {
    _children = updateChildren(_children, (component as _Hooked).children);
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
  void visitChildren(void Function(Element child) visitor) =>
      _children.forEach(visitor);
}

/// Several roots side by side, mounted in order.
class _Roots extends Component {
  const _Roots(this.children);

  final List<Component> children;

  @override
  Element createElement() => _RootsElement(this);
}

class _RootsElement extends Element {
  _RootsElement(_Roots super.component);

  List<Element> _children = const [];

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    _children = updateChildren(_children, (component as _Roots).children);
    super.performRebuild();
  }

  @override
  void visitChildren(void Function(Element child) visitor) =>
      _children.forEach(visitor);
}

/// A function that throws the first time it is called, and only then.
void Function() _throwOnce() {
  var armed = true;
  return () {
    if (!armed) return;
    armed = false;
    throw StateError('once');
  };
}

/// The rows of the front buffer, right-trimmed and joined by `/`.
String _front(StageElement stage) => stage.grid
    .frontToString()
    .split('\n')
    .map((line) => line.trimRight())
    .join('/');

void main() {
  group('what a throwing layout or paint left', () {
    test('a layout that threw while mounting is served by '
        'scheduleFrame', () async {
      final records = <FrameRecord>[];
      final a = _Region('a');
      final b = _Region('b')..onLayout = _throwOnce();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      expect(
        reportedBy(
          binding,
          () => binding.attachRoot(
            Stage(
              width: 3,
              height: 2,
              sink: RecordingSink(),
              onFrame: records.add,
              children: [_Painted(a), _Painted(b)],
            ),
          ),
        ),
        [isA<StateError>()],
      );
      final stage = binding.rootElement! as StageElement;

      for (var i = 0; i < 3; i++) {
        binding.scheduleFrame();
        await pumpEventQueue();
      }

      expect((_front(stage), records.length), ('a/b', 1));
    });

    test('a relayout that threw is served by scheduleFrame', () async {
      final a = _Region('a1');
      final b = _Region('b1');
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Stage(
            width: 12,
            height: 6,
            sink: RecordingSink(),
            children: [_Painted(a), _Painted(b)],
          ),
        );
      addTearDown(binding.dispose);
      b.onLayout = _throwOnce();
      a
        ..rows = 3
        ..text = 'a3'
        ..markNeedsPaint()
        ..markNeedsLayout();
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
      await pumpEventQueue();

      binding.scheduleFrame();
      await pumpEventQueue();

      expect(_front(binding.rootElement! as StageElement), 'a3///b1//');
    });

    test('regions a throwing paint did not reach are painted by '
        'scheduleFrame', () async {
      final records = <FrameRecord>[];
      final a = _Region('a');
      final b = _Region('b');
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Stage(
            width: 3,
            height: 2,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [_Painted(a), _Painted(b)],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;
      a
        ..onPaint = _throwOnce()
        ..markNeedsPaint();
      b
        ..text = 'B'
        ..markNeedsPaint();
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);

      for (var i = 0; i < 3; i++) {
        binding.scheduleFrame();
        await pumpEventQueue();
      }

      expect((_front(stage), records.length), ('a/B', 2));
    });

    for (final step in ['paint', 'layout']) {
      test('a sibling rebuilt in the frame whose $step threw is shown by '
          'scheduleFrame', () async {
        final records = <FrameRecord>[];
        late _LiveState a;
        late _LiveState c;
        final region = _Region('a0');
        final binding = TreeBinding(owner: RecordingBuildOwner())
          ..attachRoot(
            Stage(
              width: 10,
              height: 3,
              sink: RecordingSink(),
              onFrame: records.add,
              children: [
                _Live((s) => a = s, (n) => _Painted(region, 'a$n')),
                _Live((s) => c = s, (n) => Text('c$n')),
              ],
            ),
          );
        addTearDown(binding.dispose);
        final stage = binding.rootElement! as StageElement;
        if (step == 'paint') {
          region.onPaint = _throwOnce();
        } else {
          region.onLayout = _throwOnce();
        }
        a.set(1);
        c.set(1);
        expect(reportedBy(binding, binding.pump), [isA<StateError>()]);

        binding.scheduleFrame();
        await pumpEventQueue();

        expect(records, hasLength(2));
        expect(stage.grid.frontToString(), contains('c1'));
      });
    }

    test('a relayout that threw is served by a rebuild above the '
        'stage', () async {
      late _LiveState above;
      final a = _Region('a1');
      final b = _Region('b1');
      final sink = RecordingSink();
      final children = [_Painted(a), _Painted(b)];
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          _Live(
            (s) => above = s,
            (_) => Stage(width: 12, height: 6, sink: sink, children: children),
          ),
        );
      addTearDown(binding.dispose);
      b.onLayout = _throwOnce();
      a
        ..rows = 3
        ..text = 'a3'
        ..markNeedsPaint()
        ..markNeedsLayout();
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
      await pumpEventQueue();

      above.set(1);
      await pumpEventQueue();

      late StageElement stage;
      binding.rootElement!.visitChildren(
        (child) => stage = child as StageElement,
      );
      expect(_front(stage), 'a3///b1//');
    });
  });

  group('a relayout asked for too late for the running layout', () {
    test('one asked for by a region in its own layout gets a follow-up '
        'frame', () async {
      final records = <FrameRecord>[];
      late _LiveState a;
      final region = _Region('a0');
      region.onLayout = () {
        if (region.rows == a.n + 1) return;
        region.rows = a.n + 1;
        region.markNeedsLayout();
      };
      final binding = TreeBinding()
        ..attachRoot(
          Stage(
            width: 10,
            height: 3,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [
              _Live((s) => a = s, (n) => _Painted(region, 'a$n')),
              const Text('next'),
            ],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;

      a.set(1);
      await pumpEventQueue();

      expect(records, hasLength(3));
      expect(stage.grid.frontToString().split('\n')[2].trimRight(), 'next');
    });

    test('one asked for during the layout of a later sibling gets one '
        'follow-up frame', () async {
      final records = <FrameRecord>[];
      final c = _Region('c1');
      final d = _Region('d1');
      final binding = TreeBinding()
        ..attachRoot(
          Stage(
            width: 12,
            height: 6,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [_Painted(c), _Painted(d)],
          ),
        );
      addTearDown(binding.dispose);
      var once = true;
      d.onLayout = () {
        if (!once) return;
        once = false;
        c
          ..rows = 3
          ..text = 'c3'
          ..markNeedsLayout();
      };

      d.markNeedsLayout();
      await pumpEventQueue();

      final stage = binding.rootElement! as StageElement;
      expect(_front(stage), 'c3///d1//');
      expect([for (final f in records) f.bytes.length], [24, 0, 31]);
    });

    test('one asked for between a stage\'s layout and its paint, by the '
        'onFrame of an earlier stage, gets a follow-up frame', () async {
      final b = _Region('b1');
      final c = _Region('c1');
      var armed = false;
      final binding = TreeBinding()
        ..attachRoot(
          _Roots([
            Stage(
              width: 12,
              height: 6,
              sink: RecordingSink(),
              children: [_Painted(b)],
              onFrame: (_) {
                if (!armed) return;
                armed = false;
                c
                  ..rows = 3
                  ..text = 'c3'
                  ..markNeedsLayout();
              },
            ),
            Stage(
              width: 12,
              height: 6,
              sink: RecordingSink(),
              children: [_Painted(c), const Text('below')],
            ),
          ]),
        );
      addTearDown(binding.dispose);
      final stages = <StageElement>[];
      binding.rootElement!.visitChildren(
        (child) => stages.add(child as StageElement),
      );

      armed = true;
      b.markNeedsPaint();
      await pumpEventQueue();

      expect(_front(stages[1]), 'c3///below//');
    });
  });

  group('the first good build after a failed one', () {
    test('is recorded by the stage when it changes no region', () {
      final records = <FrameRecord>[];
      late _LiveState failing;
      late _LiveState sibling;
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      binding.attachRoot(
        Stage(
          width: 20,
          height: 4,
          sink: RecordingSink(),
          onFrame: records.add,
          children: [
            _Live(
              (s) => failing = s,
              (n) => n == 1 ? throw StateError('build') : const Text('a'),
            ),
            _Live((s) => sibling = s, (_) => const Text('b')),
          ],
        ),
      );
      final stage = binding.rootElement! as StageElement;
      failing.set(1);
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
      expect(
        _front(stage),
        matches(r'^building _Live#\d+: Ba/b//$'),
        reason: 'the stand-in, cut to 20 cells, then the sibling',
      );

      sibling.set(2);
      binding.pump();

      expect([for (final f in records) f.rebuilt.length], [0, 1, 1]);
      expect(stage.flushCount, 2);
      expect(stage.lastFrame!.repainted, isEmpty);
    });

    test('is recorded when the component that failed builds again in a '
        'scheduled frame', () async {
      final records = <FrameRecord>[];
      late _LiveState live;
      final owner = RecordingBuildOwner();
      final binding = TreeBinding(owner: owner)
        ..attachRoot(
          Stage(
            width: 10,
            height: 2,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [
              _Live(
                (s) => live = s,
                (n) => n == 1 ? throw StateError('build') : const Text('x'),
              ),
            ],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;
      await pumpEventQueue();
      live.set(1);
      await pumpEventQueue();
      expect(owner.errors.single.exception, isA<StateError>());
      expect(_front(stage), 'building _/');

      live.set(2);
      await pumpEventQueue();

      expect(stage.flushCount, 2);
      expect([for (final f in records) f.rebuilt.length], [0, 1, 1]);
      expect(_front(stage), 'x/');
    });
  });

  group('what a throwing paint or layout had already blanked', () {
    test('later siblings blanked by the paint of an ancestor, and not dirty '
        'themselves, are painted by the next frame asked for', () {
      final region = _Region('b');
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Stage(
            width: 4,
            height: 2,
            sink: RecordingSink(),
            children: [_Painted(region), const Text('c')],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;
      stage.region.markNeedsPaint();
      region.beforePaint = _throwOnce();
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);

      region.markNeedsPaint();
      binding
        ..pump()
        ..pump();

      expect(_front(stage), 'b/c');
    });

    test('cells vacated by a layout that then threw are cleared by the '
        'relayout that serves it', () {
      final a = _Region('a')..rows = 2;
      final b = _Region('b');
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Stage(
            width: 4,
            height: 3,
            sink: RecordingSink(),
            children: [_Painted(a), _Painted(b)],
          ),
        );
      addTearDown(binding.dispose);
      a
        ..rows = 1
        ..markNeedsLayout();
      b.onLayout = _throwOnce();
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);

      binding
        ..pump()
        ..pump();

      expect(_front(binding.rootElement! as StageElement), 'a/b/');
    });
  });

  group('a repaint the running paint step still serves', () {
    test('buys no extra frame', () async {
      final records = <FrameRecord>[];
      final first = _Region('first');
      final second = _Region('second');
      var armed = true;
      first.onPaint = () {
        if (!armed) return;
        armed = false;
        second.markNeedsPaint();
      };
      final binding = TreeBinding()
        ..attachRoot(
          Stage(
            width: 20,
            height: 4,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [_Painted(first), _Painted(second)],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;

      await pumpEventQueue();

      expect([for (final f in records) f.repainted.length], [3]);
      expect(stage.flushCount, 0);
    });
  });

  group('a childrenChanged hook that threw', () {
    test('is called again by the next frame asked for, so the new child is '
        'shown', () {
      final region = _HookedRegion();
      final sink = RecordingSink();
      Component tree(int count) => Stage(
        width: 4,
        height: 3,
        sink: sink,
        children: [
          _Hooked(region, [for (var i = 0; i < count; i++) Text('t$i')]),
        ],
      );
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(tree(1));
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;
      region.throwOnce = true;
      stage.update(tree(2));
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);

      for (var i = 0; i < 3; i++) {
        stage.update(tree(2)); // every region is rebuilt and marked
        binding.pump();
      }

      expect(region.children, hasLength(2));
      expect(region.regions, hasLength(2));
      expect(_front(stage), 't0/t1/');
    });
  });
}
