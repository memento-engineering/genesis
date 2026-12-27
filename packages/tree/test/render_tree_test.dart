// Drives a small renderer through mounts, moves, reorders and failed builds,
// and compares its render tree with the element tree after each frame.
import 'dart:math';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';

// --- The test renderer ---

/// A labelled render object.
class Shape extends RenderObject {
  Shape(this._label);

  String _label;
  String get label => _label;
  set label(String value) {
    if (value == _label) return;
    _label = value;
    markNeedsPaint();
  }

  /// Runs when the list of children was replaced.
  void Function()? onChildrenChanged;

  @override
  bool acceptsChild(RenderObject child) => child is Shape;

  @override
  void childrenChanged() => onChildrenChanged?.call();

  /// This object and what is beneath it, as `label(child child)`.
  String describe() {
    if (children.isEmpty) return label;
    return '$label(${children.cast<Shape>().map((c) => c.describe()).join(' ')})';
  }
}

/// A component that shows a [Shape].
abstract class ShapeComponent extends RenderComponent {
  const ShapeComponent(this.label, {super.key});
  final String label;

  @override
  Shape createRenderObject(BuildContext context) => Shape(label);

  @override
  void updateRenderObject(BuildContext context, Shape object) {
    object.label = label;
  }
}

/// A leaf.
class Tile extends ShapeComponent {
  const Tile(super.label, {super.key});
  @override
  RenderElement createElement() => TileElement(this);
}

/// A shape with children.
class Box extends ShapeComponent {
  const Box(super.label, {this.children = const [], super.key});
  final List<Component> children;
  @override
  RenderElement createElement() => BoxElement(this);
}

/// The root of a render tree.
class Surface extends Box {
  const Surface(super.label, this.log, {super.children, super.key});
  final SurfaceLog log;
  @override
  RenderElement createElement() => SurfaceElement(this);
}

/// What a test keeps of one [Surface].
class SurfaceLog {
  RenderOwner? owner;

  /// The tree as each paint saw it.
  final List<String> paints = [];

  Shape get root => owner!.root! as Shape;
  String get tree => root.describe();

  /// The object labelled [label], reached from the root.
  Shape find(String label) {
    final found = <Shape>[];
    void visit(RenderObject object) {
      if (object is Shape && object.label == label) found.add(object);
      object.visitChildren(visit);
    }

    visit(root);
    return found.single;
  }
}

/// Lets a test compare an element with the object it shows.
mixin ShapeElement on RenderElement {
  Shape get shape => renderObject as Shape;
}

class TileElement extends RenderElement with ShapeElement {
  TileElement(Tile super.component);
}

class BoxElement extends RenderElement with ShapeElement {
  BoxElement(Box super.component);

  List<Element> _children = const [];

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _reconcile();
  }

  void _reconcile() {
    _children = updateChildren(_children, (component as Box).children);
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

class SurfaceElement extends BoxElement {
  SurfaceElement(Surface super.component);

  @override
  RenderOwner createRenderOwner() {
    final log = (component as Surface).log;
    return log.owner = PaintingRenderOwner(
      (root) => log.paints.add((root as Shape).describe()),
    );
  }
}

/// An object of another renderer, which takes its own kind only.
class Foreign extends RenderObject {
  @override
  bool acceptsChild(RenderObject child) => child is Foreign;
}

class ForeignTile extends RenderComponent {
  const ForeignTile();
  @override
  RenderElement createElement() => ForeignElement(this);
  @override
  RenderObject createRenderObject(BuildContext context) => Foreign();
}

class ForeignElement extends RenderElement {
  ForeignElement(ForeignTile super.component);
}

/// Asks what encloses it once it is out of the tree.
class LateAsker extends Tile {
  const LateAsker(super.label);
  @override
  RenderElement createElement() => LateAskerElement(this);
}

class LateAskerElement extends TileElement {
  LateAskerElement(LateAsker super.component);
  @override
  void deactivate() {
    super.deactivate();
    enclosingRenderObject();
  }
}

// --- Components that show nothing themselves ---

class Group extends MultiChildComponent {
  const Group(List<Component> children, {super.key})
    : super(children: children);
}

class Pass extends StatelessComponent {
  const Pass(this.child, {super.key});
  final Component child;
  @override
  Component build(BuildContext context) => child;
}

class Probe extends StatelessComponent {
  const Probe(this.onBuild);
  final void Function(BuildContext context) onBuild;
  @override
  Component build(BuildContext context) {
    onBuild(context);
    return const Tile('probe');
  }
}

class Bomb extends StatelessComponent {
  const Bomb();
  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

/// Throws from `initState`, so no element between it and the one above holds
/// the error, and what stands beside it goes with it.
class InitBomb extends StatefulComponent {
  const InitBomb();
  @override
  State<InitBomb> createState() => InitBombState();
}

class InitBombState extends State<InitBomb> {
  @override
  void initState() => throw StateError('bomb');
  @override
  Component build(BuildContext context) => const Tile('never');
}

/// Shows what its handle says.
class Host extends StatefulComponent {
  const Host(this.handle, {super.key});
  final Handle handle;
  @override
  State<Host> createState() => HostState();
}

class Handle {
  Handle(this._shown);
  Component _shown;
  HostState? _state;

  void show(Component next) {
    final state = _state;
    if (state == null) {
      _shown = next;
    } else {
      state.setState(() => _shown = next);
    }
  }
}

class HostState extends State<Host> {
  @override
  void initState() => component.handle._state = this;
  @override
  Component build(BuildContext context) => component.handle._shown;
}

// --- Helpers ---

TreeBinding attach(Component root, {BuildOwner? owner}) {
  final binding = TreeBinding(owner: owner);
  addTearDown(binding.dispose);
  binding.attachRoot(root);
  return binding;
}

Key k(String value) => ValueKey<String>(value);

Tile tile(String label) => Tile(label, key: k(label));

List<Element> elementsIn(TreeBinding binding) {
  final found = <Element>[];
  void walk(Element element) {
    found.add(element);
    element.visitChildren(walk);
  }

  final root = binding.rootElement;
  if (root != null) walk(root);
  return found;
}

/// Checks every render object against the element tree: parent, owner, depth
/// and children, and that each surface was last painted as it stands.
void expectTreesAgree(TreeBinding binding, {String? reason}) {
  final surfaces = <SurfaceElement>[];

  void check(Element from, ShapeElement? above, List<Shape> shown) {
    from.visitChildren((child) {
      if (child is! ShapeElement) {
        check(child, above, shown);
        return;
      }
      final shape = child.shape;
      final beneath = <Shape>[];
      if (child is SurfaceElement) {
        surfaces.add(child);
        final log = (child.component as Surface).log;
        expect(shape.parent, isNull, reason: reason);
        expect(shape.owner, same(log.owner), reason: reason);
        expect(log.owner!.root, same(shape), reason: reason);
        expect(shape.depth, 0, reason: reason);
      } else {
        shown.add(shape);
        expect(shape.parent, same(above?.shape), reason: reason);
        expect(shape.owner, same(above?.shape.owner), reason: reason);
        expect(
          shape.depth,
          above == null ? 0 : above.shape.depth + 1,
          reason: reason,
        );
      }
      check(child, child, beneath);
      if (shape.owner != null) {
        expect(
          [for (final c in shape.children) (c as Shape).label],
          [for (final c in beneath) c.label],
          reason: reason,
        );
        for (var i = 0; i < beneath.length; i++) {
          expect(shape.children[i], same(beneath[i]), reason: reason);
        }
      }
    });
  }

  // The root element is visited through a wrapper of its own.
  final root = binding.rootElement!;
  check(_Above(root), null, []);
  for (final surface in surfaces) {
    expect(
      (surface.component as Surface).log.paints.last,
      surface.shape.describe(),
      reason: reason,
    );
  }
}

class _Above extends Element {
  _Above(this.child) : super(child.component);
  final Element child;
  @override
  void visitChildren(void Function(Element child) visitor) => visitor(child);
}

Matcher stateErrorNaming(List<String> parts) => isA<StateError>().having(
  (e) => e.message,
  'message',
  allOf([for (final part in parts) contains(part)]),
);

Matcher throwsStateErrorNaming(List<String> parts) =>
    throwsA(stateErrorNaming(parts));

void main() {
  group('attaching', () {
    test('a render component attaches under the nearest render object, '
        'through stateless, stateful and inherited components', () {
      final log = SurfaceLog();
      final binding = attach(
        Surface(
          'root',
          log,
          children: [
            Pass(
              Box(
                'box',
                children: [
                  Pass(
                    Host(
                      Handle(
                        const InheritedComponent<String>(
                          value: 'ambient',
                          child: Pass(Tile('tile')),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

      final box = log.find('box');
      final leaf = log.find('tile');
      expect(log.root.parent, isNull);
      expect(log.root.depth, 0);
      expect(box.parent, same(log.root));
      expect(box.depth, 1);
      expect(leaf.parent, same(box));
      expect(leaf.owner, same(log.owner));
      expect(leaf.depth, 2);
      expectTreesAgree(binding);
    });

    test('the children of a render element are the elements of its '
        'children', () {
      const a = Tile('a');
      const b = Tile('b');
      final log = SurfaceLog();
      final binding = attach(
        Surface(
          'root',
          log,
          children: const [
            Box('box', children: [a, b]),
          ],
        ),
      );

      final box = elementsIn(
        binding,
      ).singleWhere((e) => e.component is Box && e is! SurfaceElement);
      final children = <Element>[];
      box.visitChildren(children.add);
      expect(children, hasLength(2));
      expect(children[0].component, same(a));
      expect(children[1].component, same(b));
    });

    test('a render element beneath other elements attaches under the nearest '
        'render element above', () {
      final log = SurfaceLog();
      final binding = attach(
        Surface(
          'root',
          log,
          children: const [
            Box('box', children: [Pass(Pass(Tile('leaf')))]),
          ],
        ),
      );

      expect(log.find('leaf').parent, same(log.find('box')));
      expect(log.find('box').children, [same(log.find('leaf'))]);
      expectTreesAgree(binding);
    });

    test('an inactive element has no enclosing render object to ask for', () {
      final log = SurfaceLog();
      final handle = Handle(const LateAsker('late'));
      final binding = attach(
        Surface('root', log, children: [Host(handle)]),
        owner: RecordingBuildOwner(),
      );

      handle.show(const Box('other'));
      expect(reportedBy(binding, binding.pump), [
        stateErrorNaming(['enclosingRenderObject()', 'inactive']),
      ]);
      expect(log.tree, 'root');
      expectTreesAgree(binding);
    });

    test('a render element under an object of another protocol throws an '
        'error that names both types', () {
      final log = SurfaceLog();
      final binding = TreeBinding();
      addTearDown(binding.dispose);

      expect(
        () => binding.attachRoot(
          Surface('root', log, children: const [ForeignTile()]),
        ),
        throwsStateErrorNaming(['Foreign ', 'Shape']),
      );
      expect(binding.rootElement, isNull);
    });

    test('a render root on a bare owner throws', () {
      final owner = BuildOwner();
      expect(
        () => owner.mountRoot(Surface('root', SurfaceLog())),
        throwsStateErrorNaming(['SurfaceElement', 'TreeBinding']),
      );
    });

    test('a render element with no render element above it shows nothing and '
        'does not throw', () {
      final log = SurfaceLog();
      final binding = attach(
        Group([
          const Box('loose', children: [Tile('beneath')]),
          Surface('root', log, children: const [Tile('a')]),
        ]),
      );

      final loose = elementsIn(binding).whereType<BoxElement>().first.shape;
      expect(loose.label, 'loose');
      expect(loose.parent, isNull);
      expect(loose.owner, isNull);
      expect(loose.depth, 0);
      expect(log.tree, 'root(a)');
      loose.markNeedsPaint();
      binding.pump();
      expect(log.paints, ['root(a)']);
      expectTreesAgree(binding);
    });

    test('a render root beneath another renderer is not its child, and '
        'neither is what is beneath it', () {
      final outer = SurfaceLog();
      final inner = SurfaceLog();
      final binding = attach(
        Surface(
          'outer',
          outer,
          children: [
            const Tile('a'),
            Pass(Surface('inner', inner, children: const [Tile('b')])),
            const Tile('c'),
          ],
        ),
      );

      expect(outer.tree, 'outer(a c)');
      expect(inner.tree, 'inner(b)');
      expect(inner.root.parent, isNull);
      expect(inner.root.depth, 0);
      expect(inner.find('b').owner, same(inner.owner));
      expectTreesAgree(binding);
    });
  });

  group('children', () {
    test('are in element order after a mount and after an unmount', () {
      final log = SurfaceLog();
      final handle = Handle(Group([tile('a'), tile('c')]));
      final binding = attach(
        Surface(
          'root',
          log,
          children: [const Tile('first'), Host(handle), const Tile('last')],
        ),
      );
      expect(log.tree, 'root(first a c last)');

      handle.show(Group([tile('a'), tile('b'), tile('c')]));
      binding.pump();
      expect(log.tree, 'root(first a b c last)');

      final dropped = log.find('a');
      handle.show(Group([tile('b'), tile('c')]));
      binding.pump();
      expect(log.tree, 'root(first b c last)');
      expect(dropped.parent, isNull);
      expect(dropped.owner, isNull);
      expect(dropped.depth, 0);
      expectTreesAgree(binding);
    });

    test('follow a keyed reorder in a container that is no render component, '
        'which mounts nothing', () {
      final log = SurfaceLog();
      final handle = Handle(Group([tile('a'), tile('b'), tile('c')]));
      final binding = attach(Surface('root', log, children: [Host(handle)]));
      final before = List.of(log.root.children);

      handle.show(Group([tile('c'), tile('a'), tile('b')]));
      binding.pump();

      expect(log.tree, 'root(c a b)');
      expect(log.root.children, [before[2], before[0], before[1]]);
      expect(log.paints, ['root(a b c)', 'root(c a b)']);
      expectTreesAgree(binding);
    });

    test('follow a reorder that an update cascade makes several levels below '
        'the element that was marked', () {
      Component content(List<String> order) => Pass(
        InheritedComponent<int>(
          value: 1,
          child: Box(
            'box',
            children: [
              Pass(Pass(Group([for (final label in order) tile(label)]))),
            ],
          ),
        ),
      );
      final log = SurfaceLog();
      final above = Handle(content(['a', 'b', 'c']));
      final binding = attach(
        Host(Handle(Surface('root', log, children: [Host(above)]))),
      );
      final before = List.of(log.find('box').children);

      above.show(content(['b', 'c', 'a']));
      binding.pump();

      expect(log.tree, 'root(box(b c a))');
      expect(log.find('box').children, [before[1], before[2], before[0]]);
      expectTreesAgree(binding);
    });

    test('cannot be modified', () {
      final log = SurfaceLog();
      attach(Surface('root', log, children: const [Tile('a'), Tile('b')]));
      expect(() => log.root.children.clear(), throwsUnsupportedError);
      expect(
        () => log.root.children.add(Shape('intruder')),
        throwsUnsupportedError,
      );
      expect(
        () => log.find('a').children.add(Shape('intruder')),
        throwsUnsupportedError,
      );
    });

    test('are visited in order', () {
      final log = SurfaceLog();
      attach(
        Surface('root', log, children: const [Tile('a'), Tile('b'), Tile('c')]),
      );
      final visited = <RenderObject>[];
      log.root.visitChildren(visited.add);
      expect(visited, log.root.children);
      expect([for (final o in visited) (o as Shape).label], ['a', 'b', 'c']);
    });

    test('of one object are brought up to date although the hook of another '
        'object threw in the same step', () {
      final log = SurfaceLog();
      final handle = Handle(
        const Group([
          Box('one', children: [Tile('a')]),
          Box('two', children: [Tile('b')]),
        ]),
      );
      final binding = attach(
        Surface('root', log, children: [Host(handle)]),
        owner: RecordingBuildOwner(),
      );
      log.find('one').onChildrenChanged = () => throw StateError('hook');

      handle.show(const Group([Box('one'), Box('two')]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      log.find('one').onChildrenChanged = null;
      log.root.markNeedsPaint();
      binding.pump();

      expect(log.tree, 'root(one two)');
    });
  });

  group('a GlobalKey move', () {
    test('takes the same object, with what is beneath it, to its new render '
        'parent', () {
      final moving = GlobalKey();
      Component moved() => Box(
        'moved',
        key: moving,
        children: const [
          Pass(Box('inner', children: [Tile('leaf')])),
        ],
      );
      final log = SurfaceLog();
      final left = Handle(moved());
      final right = Handle(const Tile('empty'));
      final binding = attach(
        Surface(
          'root',
          log,
          children: [
            Box('left', children: [Host(left)]),
            Box(
              'right',
              children: [
                Box('deep', children: [Host(right)]),
              ],
            ),
          ],
        ),
      );
      final object = log.find('moved');
      final inner = log.find('inner');
      final leaf = log.find('leaf');
      expect([object.depth, inner.depth, leaf.depth], [2, 3, 4]);

      left.show(const Tile('gone'));
      right.show(moved());
      binding.pump();

      expect(log.tree, 'root(left(gone) right(deep(moved(inner(leaf)))))');
      expect(log.find('moved'), same(object));
      expect(log.find('inner'), same(inner));
      expect(log.find('leaf'), same(leaf));
      expect(object.parent, same(log.find('deep')));
      expect(object.owner, same(log.owner));
      expect([object.depth, inner.depth, leaf.depth], [3, 4, 5]);
      expectTreesAgree(binding);
    });

    test('between two render roots changes the owner of the whole subtree and '
        'paints both', () {
      final moving = GlobalKey();
      Component moved() =>
          Box('moved', key: moving, children: const [Tile('leaf')]);
      final one = SurfaceLog();
      final two = SurfaceLog();
      final from = Handle(moved());
      final to = Handle(const Group([]));
      final binding = attach(
        Group([
          Surface('one', one, children: [Host(from)]),
          Surface('two', two, children: [Host(to)]),
        ]),
      );
      final object = one.find('moved');
      final leaf = one.find('leaf');

      from.show(const Group([]));
      to.show(moved());
      binding.pump();

      expect(one.paints, ['one(moved(leaf))', 'one']);
      expect(two.paints, ['two', 'two(moved(leaf))']);
      expect(two.find('moved'), same(object));
      expect(two.find('leaf'), same(leaf));
      expect(object.owner, same(two.owner));
      expect(leaf.owner, same(two.owner));
      expectTreesAgree(binding);

      leaf.markNeedsPaint();
      expect(one.owner!.needsPaint, isFalse);
      expect(two.owner!.needsPaint, isTrue);
    });

    test('of a render root keeps its owner, its tree and its place in the '
        'frame', () {
      final moving = GlobalKey();
      final outer = SurfaceLog();
      final inner = SurfaceLog();
      final content = Handle(const Tile('a'));
      Component moved() =>
          Surface('inner', inner, key: moving, children: [Host(content)]);
      final from = Handle(moved());
      final to = Handle(const Group([]));
      final binding = attach(
        Group([
          Host(from),
          Surface('outer', outer, children: [Host(to)]),
        ]),
      );
      final owner = inner.owner;
      final root = inner.root;

      from.show(const Group([]));
      to.show(moved());
      binding.pump();
      expect(inner.owner, same(owner));
      expect(inner.root, same(root));
      expect(outer.tree, 'outer');
      expectTreesAgree(binding);

      content.show(const Tile('b'));
      binding.pump();
      expect(inner.paints.last, 'inner(b)');
      expectTreesAgree(binding);
    });

    test('out of every render tree and back leaves and rejoins it', () {
      final moving = GlobalKey();
      Component moved() =>
          Box('moved', key: moving, children: const [Tile('leaf')]);
      final log = SurfaceLog();
      final inside = Handle(moved());
      final outside = Handle(const Group([]));
      final binding = attach(
        Group([
          Surface('root', log, children: [Host(inside)]),
          Host(outside),
        ]),
      );
      final object = log.find('moved');
      final leaf = log.find('leaf');

      inside.show(const Group([]));
      outside.show(moved());
      binding.pump();
      expect(log.tree, 'root');
      expect(object.owner, isNull);
      expect(leaf.owner, isNull);
      expect([object.depth, leaf.depth], [0, 1]);

      outside.show(const Group([]));
      inside.show(moved());
      binding.pump();
      expect(log.find('moved'), same(object));
      expect(log.find('leaf'), same(leaf));
      expectTreesAgree(binding);
    });

    test('back into a render tree brings a list up to date that became empty '
        'while the element was in none', () {
      final moving = GlobalKey();
      final full = Box('moved', key: moving, children: const [Tile('leaf')]);
      final empty = Box('moved', key: moving);
      final log = SurfaceLog();
      final inside = Handle(full);
      final outside = Handle(const Group([]));
      final binding = attach(
        Group([
          Surface('root', log, children: [Host(inside)]),
          Host(outside),
        ]),
      );
      inside.show(const Group([]));
      outside.show(empty);
      binding.pump();
      outside.show(const Group([]));
      inside.show(empty);
      binding.pump();

      expect(log.tree, 'root(moved)');
    });

    test('beside a build that fails brings a list up to date that the move '
        'emptied', () {
      final moving = GlobalKey();
      final full = Box('moved', key: moving, children: const [Tile('leaf')]);
      final empty = Box('moved', key: moving);
      final log = SurfaceLog();
      final from = Handle(full);
      final to = Handle(const Group([]));
      final binding = attach(
        Surface('root', log, children: [Host(from), Host(to)]),
        owner: RecordingBuildOwner(),
      );
      from.show(const Group([]));
      to.show(Group([empty, const Bomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.tree, 'root(moved)');
      expectTreesAgree(binding);

      to.show(Group([empty]));
      binding.pump();
      expect(log.tree, 'root(moved)');
      expectTreesAgree(binding);
    });

    test('that a failure takes back in the same frame brings a list up to '
        'date that the failed place emptied', () {
      final moving = GlobalKey();
      final full = Box('moved', key: moving, children: const [Tile('leaf')]);
      final empty = Box('moved', key: moving);
      final log = SurfaceLog();
      final to = Handle(const Group([]));
      final binding = attach(
        Surface('root', log, children: [Host(Handle(full)), Host(to)]),
        owner: RecordingBuildOwner(),
      );
      final moved = log.find('moved');
      to.show(Group([empty, const InitBomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);

      expect(log.tree, 'root(moved(leaf))');
      expect(log.find('moved'), same(moved));
      expectTreesAgree(binding);
    });
  });

  group('painting', () {
    test('of two render roots under one binding is separate', () {
      final one = SurfaceLog();
      final two = SurfaceLog();
      final first = Handle(const Tile('a'));
      final second = Handle(const Tile('b'));
      final binding = attach(
        Group([
          Surface('one', one, children: [Host(first)]),
          Surface('two', two, children: [Host(second)]),
        ]),
      );
      expect(one.owner, isNot(same(two.owner)));
      expect([one.paints.length, two.paints.length], [1, 1]);

      first.show(const Tile('changed'));
      binding.pump();
      expect(one.paints, ['one(a)', 'one(changed)']);
      expect(two.paints, ['two(b)']);

      second.show(const Group([Tile('b'), Tile('c')]));
      binding.pump();
      expect(one.paints.length, 2);
      expect(two.paints, ['two(b)', 'two(b c)']);
      expectTreesAgree(binding);
    });

    test('follows markNeedsPaint in the next frame, once, and not '
        'otherwise', () {
      final log = SurfaceLog();
      final binding = attach(Surface('root', log, children: const [Tile('a')]));
      expect(log.paints.length, 1);
      binding.pump();
      expect(log.paints.length, 1);

      log.find('a').markNeedsPaint();
      expect(log.owner!.needsPaint, isTrue);
      expect(log.paints.length, 1);
      binding.pump();
      expect(log.paints.length, 2);
      expect(log.owner!.needsPaint, isFalse);
      binding.pump();
      expect(log.paints.length, 2);
    });

    test('does not follow a rebuild that changes nothing shown', () {
      final log = SurfaceLog();
      final handle = Handle(Group([tile('a'), tile('b')]));
      final binding = attach(Surface('root', log, children: [Host(handle)]));
      final children = log.root.children;

      handle.show(Group([tile('a'), tile('b')]));
      binding.pump();
      expect(log.paints.length, 1);
      expect(log.root.children, same(children));
    });

    test('does not follow a mark on an object that has left the tree', () {
      final log = SurfaceLog();
      final handle = Handle(const Box('box', children: [Tile('leaf')]));
      final binding = attach(Surface('root', log, children: [Host(handle)]));
      final box = log.find('box');
      final leaf = log.find('leaf');
      handle.show(const Group([]));
      binding.pump();
      expect(log.paints.length, 2);

      box.markNeedsPaint();
      leaf.markNeedsPaint();
      binding.pump();
      expect([box.owner, leaf.owner], [null, null]);
      expect(log.paints.length, 2);
    });

    test('stops when the root has left, and its owner lets the tree go', () {
      final log = SurfaceLog();
      final handle = Handle(Surface('root', log, children: const [Tile('a')]));
      final binding = attach(Host(handle));
      final root = log.root;
      final leaf = log.find('a');

      root.markNeedsPaint();
      handle.show(const Group([]));
      binding.pump();
      expect(log.owner!.root, isNull);
      expect(log.owner!.needsPaint, isFalse);
      expect([root.owner, leaf.owner, leaf.parent], [null, null, null]);
      expect(log.paints.length, 1);
    });
  });

  test('a component beneath a render element reaches the binding and '
      'inherited values, and no render object', () {
    final log = SurfaceLog();
    late BuildContext context;
    final binding = attach(
      InheritedComponent<String>(
        value: 'ambient',
        child: Surface('root', log, children: [Probe((c) => context = c)]),
      ),
    );

    expect(TreeBinding.of(context), same(binding));
    expect(context.getInheritedValueOfExactType<String>(), 'ambient');
    expect(context, isNot(anyOf(isA<Element>(), isA<RenderObject>())));
    expect(context.getInheritedValueOfExactType<RenderObject>(), isNull);
    expect(context.getInheritedValueOfExactType<RenderElement>(), isNull);
    expect(context.getInheritedValueOfExactType<RenderOwner>(), isNull);
  });

  group('after a build that throws', () {
    test('the lists match the element tree in that frame, and once it is '
        'repaired', () async {
      final log = SurfaceLog();
      final reordered = Handle(Group([tile('a'), tile('b')]));
      final failing = Handle(const Tile('c'));
      final binding = attach(
        Surface(
          'root',
          log,
          children: [
            Host(reordered),
            Box('box', children: [Host(failing)]),
          ],
        ),
        owner: RecordingBuildOwner(),
      );

      reordered.show(Group([tile('b'), tile('a')]));
      failing.show(const Group([Tile('d'), Bomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.tree, 'root(b a box(d))');
      expectTreesAgree(binding);
      await pumpEventQueue();
      expect(log.paints, ['root(a b box(c))', 'root(b a box(d))']);

      failing.show(const Group([Tile('d'), InitBomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.tree, 'root(b a box)');
      expectTreesAgree(binding);

      failing.show(const Group([Tile('d'), Tile('e')]));
      binding.pump();
      expect(log.tree, 'root(b a box(d e))');
      expectTreesAgree(binding);

      reordered.show(Group([tile('a'), tile('b')]));
      binding.pump();
      expect(log.tree, 'root(a b box(d e))');
      expectTreesAgree(binding);
    });

    test('a box whose own mount failed leaves nothing attached', () {
      final log = SurfaceLog();
      final handle = Handle(const Group([]));
      final binding = attach(
        Surface('root', log, children: [Host(handle)]),
        owner: RecordingBuildOwner(),
      );

      handle.show(const Box('box', children: [Tile('a'), InitBomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.tree, 'root');
      expectTreesAgree(binding);

      handle.show(const Box('box', children: [Tile('a')]));
      binding.pump();
      expect(log.tree, 'root(box(a))');
      expectTreesAgree(binding);
    });

    test('an element refused by an object of another protocol leaves nothing '
        'attached', () async {
      final log = SurfaceLog();
      final handle = Handle(const Tile('a'));
      final binding = attach(
        Surface('root', log, children: [Host(handle)]),
        owner: RecordingBuildOwner(),
      );

      handle.show(const Group([Tile('b'), ForeignTile()]));
      expect(reportedBy(binding, binding.pump), [
        stateErrorNaming(['Foreign ', 'Shape']),
      ]);
      expect(log.tree, 'root');
      expectTreesAgree(binding);
      await pumpEventQueue();
      expect(log.paints, ['root(a)', 'root']);

      handle.show(const Tile('c'));
      binding.pump();
      expect(log.tree, 'root(c)');
      expectTreesAgree(binding);
    });

    test('a render root whose mount failed is not painted', () {
      final log = SurfaceLog();
      final handle = Handle(const Group([]));
      final binding = attach(Host(handle), owner: RecordingBuildOwner());

      handle.show(
        Surface('root', log, children: const [Tile('a'), InitBomb()]),
      );
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.paints, isEmpty);
      handle.show(const Group([]));
      binding.pump();

      expect(log.owner!.root, isNull);
      expect(log.paints, isEmpty);
    });
  });

  // Four keyed boxes and two render roots move between five hosts at random:
  // two hosts beneath each fixed root, one in no render tree.
  void runSeed(int seed, {required bool reuse, required bool faults}) {
    final random = Random(seed);
    final keys = [for (var i = 0; i < 4; i++) GlobalKey(debugLabel: 'g$i')];
    final rootKeys = [for (var i = 0; i < 2; i++) GlobalKey()];
    final movingLogs = [SurfaceLog(), SurfaceLog()];
    final cache = <String, Component>{};

    // A forest for each host that uses every key at most once.
    List<Component> arrange({Component? bomb}) {
      final slots = [for (var i = 0; i < 5; i++) <Component>[]];
      final free = [0, 1, 2, 3, 10, 11]..shuffle(random);
      free.removeRange(random.nextInt(free.length + 1), free.length);

      Component build(int id, int depth) {
        final parts = <Component>[];
        for (var n = random.nextInt(3); n > 0; n--) {
          if (depth < 3 && free.isNotEmpty && random.nextBool()) {
            parts.add(build(free.removeLast(), depth + 1));
          } else {
            final label = 't${random.nextInt(4)}';
            if (parts.every((p) => p.key != k(label))) parts.add(tile(label));
          }
        }
        final wrapped = random.nextBool() ? [Pass(Group(parts))] : parts;
        if (id >= 10) {
          return Surface(
            'm$id',
            movingLogs[id - 10],
            key: rootKeys[id - 10],
            children: wrapped,
          );
        }
        final label = 'g$id';
        if (parts.isEmpty && reuse) {
          return cache[label] ??= Box(label, key: keys[id]);
        }
        return Box(label, key: keys[id], children: wrapped);
      }

      while (free.isNotEmpty) {
        final id = free.removeLast();
        slots[random.nextInt(5)].add(build(id, 0));
      }
      if (bomb != null) slots[random.nextInt(5)].add(bomb);
      return [for (final slot in slots) Group(slot)];
    }

    final hosts = [for (final shown in arrange()) Handle(shown)];
    final binding = TreeBinding(owner: RecordingBuildOwner());
    try {
      binding.attachRoot(
        Group([
          Surface(
            'one',
            SurfaceLog(),
            children: [
              Host(hosts[0]),
              Box('x', children: [Host(hosts[1])]),
            ],
          ),
          Surface(
            'two',
            SurfaceLog(),
            children: [
              Pass(Host(hosts[2])),
              Box('y', children: [Host(hosts[3])]),
            ],
          ),
          Host(hosts[4]),
        ]),
      );
      expectTreesAgree(binding, reason: 'seed $seed, mount');
      for (var step = 0; step < 8; step++) {
        final fails = faults && random.nextInt(3) == 0;
        // One is held where it stands, and one costs all that its host shows.
        // Another instance each time: the identical one is not built again.
        // ignore: prefer_const_constructors
        final bomb = random.nextBool() ? Bomb() : InitBomb();
        final next = arrange(bomb: fails ? bomb : null);
        for (var i = 0; i < 5; i++) {
          hosts[i].show(next[i]);
        }
        final reason = 'seed $seed, step $step';
        expect(reportedBy(binding, binding.pump), [
          if (fails) isStateError,
        ], reason: reason);
        expectTreesAgree(binding, reason: reason);
      }
    } finally {
      binding.dispose();
    }
  }

  group('random moves, mounts and reorders keep the trees in agreement', () {
    test('when every component is new', () {
      for (var seed = 0; seed < 500; seed++) {
        runSeed(seed, reuse: false, faults: false);
      }
    });

    test('when some builds throw', () {
      for (var seed = 0; seed < 500; seed++) {
        runSeed(seed, reuse: false, faults: true);
      }
    });

    test('when a childless component is reused as the same instance', () {
      for (var seed = 0; seed < 500; seed++) {
        runSeed(seed, reuse: true, faults: seed.isOdd);
      }
    });
  });
}
