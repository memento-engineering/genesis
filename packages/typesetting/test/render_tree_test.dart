/// Render-parent threading, flow layout v1, and keyed reorder — the
/// render-tree structure suite.
///
/// Threading is asserted as explicit render-tree adjacency: the regions of
/// render elements separated by Watch/Stateless wrappers (and a
/// container component) still attach to the right parent region, exactly as
/// RenderObjectWidgets compose across component widgets.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A Stateless layer wrapping another Stateless layer wrapping a [Box] —
/// two component elements between the stage and the box.
class _LayeredBox extends StatelessComponent {
  const _LayeredBox({required this.title});

  final String title;

  @override
  Component build(BuildContext context) => _InnerLayer(title: title);
}

class _InnerLayer extends StatelessComponent {
  const _InnerLayer({required this.title});

  final String title;

  @override
  Component build(BuildContext context) => Box(
    title: title,
    children: [_LayeredLine(content: '$title body')],
  );
}

/// A Stateless layer between a [Box] and its [Text] line.
class _LayeredLine extends StatelessComponent {
  const _LayeredLine({required this.content});

  final String content;

  @override
  Component build(BuildContext context) => Text(content);
}

/// The render elements directly beneath [root], in order, across the other
/// elements between.
List<RenderElement> _renderElementsBeneath(Element root) {
  final out = <RenderElement>[];
  void visit(Element element) {
    element.visitChildren((child) {
      if (child is RenderElement) {
        out.add(child);
      } else {
        visit(child);
      }
    });
  }

  visit(root);
  return out;
}

/// A component whose build throws while [fails].
class _Late extends StatelessComponent {
  const _Late();

  static bool fails = false;

  @override
  Component build(BuildContext context) =>
      fails ? throw StateError('late') : const Text('late');
}

/// Shows how often it was told to count.
class _Counter extends StatefulComponent {
  const _Counter(this.onState);

  final void Function(_CounterState state) onState;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;

  void count() => setState(() => n++);

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) => Text('n$n');
}

void main() {
  test('a stage mounts one element for each render component', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    binding.attachRoot(
      Stage(
        width: 30,
        height: 8,
        sink: RecordingSink(),
        children: const [
          Box(title: 'box', children: [Text('a'), Text('b')]),
        ],
      ),
    );

    var count = 0;
    void visit(Element element) {
      count++;
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    expect(count, 4, reason: 'the stage, the box and the two texts');
  });

  group('a reconcile in which a build throws', () {
    tearDown(() => _Late.fails = false);

    Stage stage(List<Component> children) =>
        Stage(width: 9, height: 4, sink: RecordingSink(), children: children);
    List<String> shown(RenderRegion region) => [
      for (final child in region.regions)
        if (child is RenderText) child.content else ...shown(child),
    ];

    final standIn = matches(r'^building _Late#\d+: Bad state: late$');

    for (final (name, wrap) in <(String, Component Function(List<Component>))>[
      ('stage', stage),
      ('box', (children) => stage([Box(title: 'b', children: children)])),
    ]) {
      // The failed child keeps its place, with a stand-in beneath it, so the
      // next reconcile matches the unkeyed sibling where it stands.
      test('beneath a $name, the unkeyed sibling of a failed child keeps its '
          'state', () {
        final states = <_CounterState>[];
        final counter = _Counter(states.add);
        final binding = TreeBinding(owner: RecordingBuildOwner())
          ..attachRoot(wrap([const Text('x'), counter]));
        addTearDown(binding.dispose);
        final root = binding.rootElement! as StageElement;
        final sibling = states.single.context;
        states.single.count();
        binding.pump();
        expect(shown(root.region), ['x', 'n1']);

        _Late.fails = true;
        root.update(wrap([const _Late(), counter]));
        expect(reportedBy(binding, binding.pump), [
          isA<StateError>().having((e) => e.message, 'message', 'late'),
        ]);
        expect(shown(root.region), [standIn, 'n1']);
        expect(states.single.context, same(sibling));

        // The identical instance would not be built again.
        _Late.fails = false;
        // ignore: prefer_const_constructors
        root.update(wrap([_Late(), counter]));
        binding.pump();
        expect(shown(root.region), ['late', 'n1']);
        expect(states.single.context, same(sibling));
      });
    }

    test('shows the children it made, and a line of text in the box where one '
        'failed', () {
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(stage(const [Box(title: 'x'), Text('y')]));
      addTearDown(binding.dispose);
      final root = binding.rootElement! as StageElement;
      Stage next() => stage([
        const Text('added'),
        // The identical instance would not be built again.
        // ignore: prefer_const_constructors
        Box(title: 'b', children: [_Late()]),
      ]);

      _Late.fails = true;
      root.update(next());
      expect(reportedBy(binding, binding.pump), [isA<StateError>()]);
      expect(root.region.regions, [isA<RenderText>(), isA<RenderBox>()]);
      expect(shown(root.region), ['added', standIn]);
      expect(root.grid.frontToString(), contains('b'));

      _Late.fails = false;
      root.update(next());
      binding.pump();
      expect(shown(root.region), ['added', 'late']);
    });
  });

  group('render-parent threading', () {
    test('render elements separated by Stateless wrappers attach to the '
        'right render parent (explicit adjacency)', () {
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 30,
          height: 8,
          sink: RecordingSink(),
          children: const [_LayeredBox(title: 'layered')],
        ),
      );
      final stage = binding.rootElement! as StageElement;

      // Downward adjacency: stage -> box -> text, across the wrappers.
      expect(stage.region.regions, hasLength(1));
      final box = stage.region.regions.single;
      expect(box, isA<RenderBox>());
      expect(box.regions, hasLength(1));
      final line = box.regions.single;
      expect(line, isA<RenderText>());

      // Upward adjacency (the RenderObject.parent analog).
      expect(identical(box.parent, stage.region), isTrue);
      expect(identical(line.parent, box), isTrue);
      expect(stage.region.parent, isNull, reason: 'the stage is the root');

      // The TREE adjacency is NOT direct: component elements intervene.
      final treeChildren = <Element>[];
      stage.visitChildren(treeChildren.add);
      expect(
        treeChildren.single,
        isNot(isA<RenderElement>()),
        reason:
            'the stage\'s direct tree child is the stateless layer, '
            'not the box — threading crossed intervening elements',
      );

      binding.dispose();
    });

    test('render elements under a container component attach across it', () {
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 30,
          height: 10,
          sink: RecordingSink(),
          children: const [
            Group(
              children: [
                Box(title: 'a', key: ValueKey('a')),
                Box(title: 'b', key: ValueKey('b')),
              ],
            ),
          ],
        ),
      );
      final stage = binding.rootElement! as StageElement;

      final found = stage.region.regions;
      expect(found, hasLength(2));
      for (final box in found) {
        expect(
          identical(box.parent, stage.region),
          isTrue,
          reason:
              'a container component must be transparent to the render tree',
        );
      }

      binding.dispose();
    });

    test('a component rebuild that swaps its render child re-attaches the '
        'replacement (the dynamic attachRenderObject case)', () async {
      final toggle = StreamController<bool>();
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 30,
          height: 8,
          sink: RecordingSink(),
          children: [
            Watch<bool>(
              toggle.stream,
              (boxed) => boxed ? const Box(title: 'boxed') : const Text('bare'),
              initialValue: true,
            ),
          ],
        ),
      );
      final stage = binding.rootElement! as StageElement;

      final before = stage.region.regions.single;
      final beforeElement = _renderElementsBeneath(stage).single;
      expect(before, isA<RenderBox>());
      expect(beforeElement, isA<BoxElement>());
      expect(identical(before.parent, stage.region), isTrue);

      toggle.add(false); // Box -> Text: unmount + fresh mount mid-flush
      await pumpEventQueue();

      final after = stage.region.regions.single;
      expect(after, isA<RenderText>());
      expect(_renderElementsBeneath(stage).single, isA<TextElement>());
      expect(
        identical(after.parent, stage.region),
        isTrue,
        reason:
            'the freshly mounted render element must find its render '
            'parent without the container\'s reconcile in the call stack',
      );
      expect(before.parent, isNull, reason: 'the dropped child is unlinked');
      expect(beforeElement.mounted, isFalse);

      binding.dispose();
      await toggle.close();
    });
  });

  group('flow layout v1', () {
    test('stage stacks boxes; boxes stack text lines (rects + render '
        'snapshot)', () {
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 20,
          height: 10,
          sink: RecordingSink(),
          children: const [
            Box(title: 'a', children: [Text('one'), Text('two')]),
            Box(title: 'b', children: [Text('three')]),
          ],
        ),
      );
      final stage = binding.rootElement! as StageElement;

      final boxA = stage.region.regions[0];
      final boxB = stage.region.regions[1];
      expect(boxA.rect, const Rect.fromLTWH(0, 0, 20, 4));
      expect(boxA.regions[0].rect, const Rect.fromLTWH(2, 1, 16, 1));
      expect(boxA.regions[1].rect, const Rect.fromLTWH(2, 2, 16, 1));
      expect(boxB.rect, const Rect.fromLTWH(0, 4, 20, 3));
      expect(boxB.regions[0].rect, const Rect.fromLTWH(2, 5, 16, 1));

      expect(stage.grid.frontToString().trimRight(), '''
┌─ a ──────────────┐
│ one              │
│ two              │
└──────────────────┘
┌─ b ──────────────┐
│ three            │
└──────────────────┘''');

      binding.dispose();
    });
  });

  group('keyed reorder', () {
    test('reordering keyed boxes moves the render tree and preserves '
        'element identity', () async {
      final order = StreamController<List<String>>();
      final binding = TreeBinding();
      binding.attachRoot(
        Stage(
          width: 20,
          height: 8,
          sink: RecordingSink(),
          children: [
            Watch<List<String>>(
              order.stream,
              (keys) => Group(
                children: [
                  for (final k in keys)
                    Box(
                      title: k,
                      key: ValueKey(k),
                      children: [Text('$k line', key: ValueKey('line'))],
                    ),
                ],
              ),
              initialValue: const ['alpha', 'beta'],
            ),
          ],
        ),
      );
      final stage = binding.rootElement! as StageElement;

      final alphaBefore = stage.region.regions[0];
      final betaBefore = stage.region.regions[1];
      final elementsBefore = _renderElementsBeneath(stage);
      final alphaElement = elementsBefore[0] as BoxElement;
      final betaElement = elementsBefore[1] as BoxElement;
      expect((alphaElement.component as Box).title, 'alpha');
      expect((betaElement.component as Box).title, 'beta');
      expect(identical(alphaElement.region, alphaBefore), isTrue);
      expect(identical(betaElement.region, betaBefore), isTrue);
      expect(alphaBefore.rect, const Rect.fromLTWH(0, 0, 20, 3));
      expect(betaBefore.rect, const Rect.fromLTWH(0, 3, 20, 3));

      order.add(const ['beta', 'alpha']);
      await pumpEventQueue();

      // The render tree follows the new order...
      final first = stage.region.regions[0];
      final second = stage.region.regions[1];
      final elementsAfter = _renderElementsBeneath(stage);
      final firstElement = elementsAfter[0] as BoxElement;
      final secondElement = elementsAfter[1] as BoxElement;
      expect((firstElement.component as Box).title, 'beta');
      expect((secondElement.component as Box).title, 'alpha');
      expect(identical(firstElement.region, first), isTrue);
      expect(identical(secondElement.region, second), isTrue);
      // ...with the identity of elements and regions preserved across the
      // move...
      expect(identical(firstElement, betaElement), isTrue);
      expect(identical(secondElement, alphaElement), isTrue);
      expect(identical(first, betaBefore), isTrue);
      expect(identical(second, alphaBefore), isTrue);
      expect(identical(first.parent, stage.region), isTrue);
      expect(identical(second.parent, stage.region), isTrue);
      // ...and the rects swapped by relayout.
      expect(first.rect, const Rect.fromLTWH(0, 0, 20, 3));
      expect(second.rect, const Rect.fromLTWH(0, 3, 20, 3));

      expect(stage.grid.frontToString().trimRight(), '''
┌─ beta ───────────┐
│ beta line        │
└──────────────────┘
┌─ alpha ──────────┐
│ alpha line       │
└──────────────────┘''');

      binding.dispose();
      await order.close();
    });
  });
}
