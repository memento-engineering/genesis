import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';

/// Shows [initial] until its state is told to show something else.
class _Host extends StatefulComponent {
  const _Host(this.initial, this.onCreate);

  final Component initial;
  final void Function(_HostState state) onCreate;

  @override
  State<_Host> createState() {
    final state = _HostState();
    onCreate(state);
    return state;
  }
}

class _HostState extends State<_Host> {
  Component? _shown;

  void show(Component next) => setState(() => _shown = next);

  @override
  Component build(BuildContext context) => _shown ?? component.initial;
}

/// A container that is not part of any renderer.
class _Group extends MultiChildComponent {
  const _Group(List<Component> children) : super(children: children);
}

class _Bomb extends StatelessComponent {
  const _Bomb();

  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

String _json(RenderData root) {
  final out = StringBuffer();
  const JsonFormatter().format(root, out);
  return out.toString();
}

/// Mounts [initial] beneath a host and returns the binding and the state.
(TreeBinding, _HostState) _mount(Component initial) {
  final binding = TreeBinding();
  late _HostState host;
  binding.attachRoot(_Host(initial, (state) => host = state));
  addTearDown(binding.dispose);
  return (binding, host);
}

/// A renderer of its own: named boxes in boxes. The outermost has [onPaint].
class _Box extends RenderComponent {
  const _Box(
    this.name, {
    this.children = const [],
    this.onPaint,
    this.failDeactivate = false,
    this.onCreate,
  });

  final String name;
  final List<Component> children;
  final void Function(RenderObject root)? onPaint;
  final bool failDeactivate;
  final void Function(_RenderBox object)? onCreate;

  @override
  RenderElement createElement() => _BoxElement(this);

  @override
  _RenderBox createRenderObject(BuildContext context) {
    final object = _RenderBox(name);
    onCreate?.call(object);
    return object;
  }
}

class _RenderBox extends RenderObject {
  _RenderBox(this.name);

  final String name;
  bool failNextChange = false;

  @override
  void childrenChanged() {
    if (!failNextChange) return;
    failNextChange = false;
    throw StateError('$name refused its children');
  }

  @override
  String toString() => children.isEmpty ? name : '$name$children';
}

class _BoxElement extends RenderElement {
  _BoxElement(_Box super.component);

  List<Element> _children = const [];

  _Box get _box => component as _Box;

  @override
  RenderOwner? createRenderOwner() {
    final onPaint = _box.onPaint;
    return onPaint == null ? null : PaintingRenderOwner(onPaint);
  }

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
    _children = updateChildren(_children, [
      for (final child in _box.children) renderScopeFor(child),
    ]);
  }

  @override
  void deactivate() {
    if (_box.failDeactivate) throw StateError('deactivate failed');
    super.deactivate();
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

void main() {
  group('a node that is emptied while it is in no render tree', () {
    test('shows no children when it moves back into a report', () {
      final key = GlobalKey();
      final painted = <String>[];
      final full = Node('n', key: key, children: const [Field('x', 1)]);
      final emptied = Node('n', key: key);
      Component tree({Component? inside, Component? outside}) => _Group([
        Report(
          onPaint: (root) => painted.add(_json(root)),
          child: Node('root', children: [?inside]),
        ),
        _Group([?outside]),
      ]);

      final (binding, host) = _mount(tree(inside: full));
      expect(painted, ['{"root":{"n":{"x":1}}}']);

      host.show(tree(outside: emptied));
      binding.pump();
      expect(painted.last, '{"root":{}}');

      host.show(tree(inside: emptied));
      binding.pump();
      expect(painted.last, '{"root":{"n":{}}}');
    });

    test('shows no children when a repaired build takes it again, and the '
        'frame whose build threw paints nothing', () {
      final key = GlobalKey();
      final painted = <String>[];
      final full = Node('n', key: key, children: const [Field('x', 1)]);
      final emptied = Node('n', key: key);
      Component tree(List<Component> a, List<Component> b) => Report(
        onPaint: (root) => painted.add(_json(root)),
        child: Node(
          'root',
          children: [
            Node('a', children: a),
            Node('b', children: b),
          ],
        ),
      );

      final (binding, host) = _mount(tree([full], []));
      expect(painted.last, '{"root":{"a":{"n":{"x":1}},"b":{}}}');

      host.show(tree([], [emptied, const _Bomb()]));
      expect(binding.pump, throwsStateError);
      expect(painted, hasLength(1));
      // The node is in no render tree now.
      void visit(Element element) {
        expect(element.component.key, isNot(same(key)));
        element.visitChildren(visit);
      }

      visit(binding.rootElement!);
      binding.pump();
      expect(painted.last, '{"root":{"a":{},"b":{}}}');

      host.show(tree([], [emptied]));
      binding.pump();
      expect(painted.last, '{"root":{"a":{},"b":{"n":{}}}}');
    });
  });

  test('a report that a failed build let go is not painted', () {
    final key = GlobalKey();
    final painted = <String>[];
    Component report(int value) => Report(
      key: key,
      onPaint: (root) => painted.add(_json(root)),
      child: Field('v', value),
    );

    final (binding, host) = _mount(
      _Group([
        _Group([report(1)]),
        const _Group([]),
      ]),
    );
    expect(painted, ['{"v":1}']);

    host.show(
      _Group([
        const _Group([]),
        _Group([report(2), const _Bomb()]),
      ]),
    );
    expect(binding.pump, throwsStateError);
    // No active element shows a report after this frame.
    var reports = 0;
    void visit(Element element) {
      if (element.component is Report) reports++;
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    expect(reports, 0);
    expect(painted, ['{"v":1}']);
    // A failed build paints nothing in its own frame. The frame after it
    // brings every renderer up to date, and must not paint this one either.
    binding.pump();
    expect(painted, ['{"v":1}']);
  });

  test('an object whose childrenChanged throws does not keep the others out '
      'of date', () {
    late _RenderBox first;
    var shown = '';
    void onPaint(RenderObject root) => shown = '$root';
    Component tree(List<Component> inner) => _Box(
      'root',
      onPaint: onPaint,
      children: [
        _Box('a', onCreate: (object) => first = object, children: inner),
        _Box('b', children: inner),
      ],
    );

    final (binding, host) = _mount(tree(const []));
    expect(shown, 'root[a, b]');

    first.failNextChange = true;
    host.show(tree(const [_Box('x')]));
    expect(binding.pump, throwsStateError);

    first.markNeedsPaint();
    binding.pump();
    expect(shown, 'root[a[x], b[x]]');
  });

  test('an object leaves its render tree when the deactivate of its element '
      'throws', () {
    late _RenderBox dropped;
    var paints = 0;
    void onPaint(RenderObject root) => paints++;

    final (binding, host) = _mount(
      _Box(
        'root',
        onPaint: onPaint,
        children: [
          _Box(
            'x',
            failDeactivate: true,
            onCreate: (object) => dropped = object,
          ),
        ],
      ),
    );
    expect(dropped.owner, isNotNull);

    host.show(_Box('root', onPaint: onPaint));
    expect(binding.pump, throwsStateError);
    binding.pump();
    final before = paints;

    dropped.markNeedsPaint();
    binding.pump();
    expect(paints, before);
    expect(dropped.owner, isNull);
    expect(dropped.parent, isNull);
  });

  test('a field that changes from an int to an equal double is painted', () {
    final painted = <String>[];
    Component tree(num value) => Report(
      onPaint: (root) => painted.add(_json(root)),
      child: Field('v', value),
    );

    final (binding, host) = _mount(tree(1));
    host.show(tree(1.0));
    binding.pump();
    final fresh = <String>[];
    _mount(
      Report(
        onPaint: (root) => fresh.add(_json(root)),
        child: const Field('v', 1.0),
      ),
    );
    expect(painted.last, fresh.single);
  });

  test('a field that holds NaN and is updated with NaN paints nothing', () {
    var paints = 0;
    Component tree() => Report(
      onPaint: (root) => paints++,
      // Not const, so that the update reaches the field.
      // ignore: prefer_const_constructors
      child: Field('v', double.nan),
    );

    final (binding, host) = _mount(tree());
    expect(paints, 1);
    host.show(tree());
    binding.pump();
    expect(paints, 1);
  });
}
