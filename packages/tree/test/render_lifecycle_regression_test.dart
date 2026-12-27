import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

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

/// Throws from `initState`, so no element between it and the one above holds
/// the error, and what stands beside it goes with it.
class _InitBomb extends StatefulComponent {
  const _InitBomb();

  @override
  State<_InitBomb> createState() => _InitBombState();
}

class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');

  @override
  Component build(BuildContext context) => const _Group([]);
}

/// A sink that keeps each document written on it apart. A stock painter
/// writes a JSON document in one write.
class _Documents implements StringSink {
  final List<String> written = [];

  @override
  void write(Object? object) => written.add('$object');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('a JSON painter does not call ${invocation.memberName}');
}

/// Mounts [initial] beneath a host and returns the binding and the state.
(TreeBinding, _HostState) _mount(Component initial, {BuildOwner? owner}) {
  final binding = TreeBinding(owner: owner);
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
    _children = updateChildren(_children, _box.children);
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
    test('shows no children when it moves back into a document', () {
      final key = GlobalKey();
      final documents = _Documents();
      final painted = documents.written;
      final painter = JsonPainter(documents);
      final full = Node('n', key: key, children: const [Field('x', 1)]);
      final emptied = Node('n', key: key);
      Component tree({Component? inside, Component? outside}) => _Group([
        Document(
          painter: painter,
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

    test('shows no children when it moved beside a build that fails, in that '
        'frame and later', () {
      final key = GlobalKey();
      final documents = _Documents();
      final painted = documents.written;
      final painter = JsonPainter(documents);
      final full = Node('n', key: key, children: const [Field('x', 1)]);
      final emptied = Node('n', key: key);
      Component tree(List<Component> a, List<Component> b) => Document(
        painter: painter,
        child: Node(
          'root',
          children: [
            Node('a', children: a),
            Node('b', children: b),
          ],
        ),
      );

      final (binding, host) = _mount(
        tree([full], []),
        owner: RecordingBuildOwner(),
      );
      expect(painted.last, '{"root":{"a":{"n":{"x":1}},"b":{}}}');

      host.show(tree([], [emptied, const _Bomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(painted, hasLength(2));
      expect(
        painted.last,
        matches(
          r'^\{"root":\{"a":\{\},"b":\{"n":\{\},"error-1":'
          r'\{"message":"Bad state: bomb","context":"building _Bomb#\d+"\}'
          r'\}\}\}$',
        ),
      );

      // This one costs the whole document, and the node with it.
      host.show(tree([], [emptied, const _InitBomb()]));
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(painted, hasLength(2));
      void visit(Element element) {
        expect(element.component.key, isNot(same(key)));
        element.visitChildren(visit);
      }

      visit(binding.rootElement!);

      host.show(tree([], [emptied]));
      binding.pump();
      expect(painted, hasLength(3));
      expect(painted.last, '{"root":{"a":{},"b":{"n":{}}}}');
    });
  });

  test('a document that a failed build let go is not painted', () {
    final key = GlobalKey();
    final documents = _Documents();
    final painted = documents.written;
    final painter = JsonPainter(documents);
    Component document(int value) =>
        Document(key: key, painter: painter, child: Field('v', value));

    final (binding, host) = _mount(
      _Group([
        _Group([document(1)]),
        const _Group([]),
      ]),
      owner: RecordingBuildOwner(),
    );
    expect(painted, ['{"v":1}']);

    host.show(
      _Group([
        const _Group([]),
        _Group([document(2), const _InitBomb()]),
      ]),
    );
    expect(reportedBy(binding, binding.pump), [isStateError]);
    // No active element shows a document after this frame.
    var shown = 0;
    void visit(Element element) {
      if (element.component is Document) shown++;
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    expect(shown, 0);
    expect(painted, ['{"v":1}']);
    // The frame after it must not paint this one either.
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

    final (binding, host) = _mount(
      tree(const []),
      owner: RecordingBuildOwner(),
    );
    expect(shown, 'root[a, b]');

    first.failNextChange = true;
    host.show(tree(const [_Box('x')]));
    expect(reportedBy(binding, binding.pump), [isStateError]);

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
      owner: RecordingBuildOwner(),
    );
    expect(dropped.owner, isNotNull);

    host.show(_Box('root', onPaint: onPaint));
    expect(reportedBy(binding, binding.pump), [isStateError]);
    binding.pump();
    final before = paints;

    dropped.markNeedsPaint();
    binding.pump();
    expect(paints, before);
    expect(dropped.owner, isNull);
    expect(dropped.parent, isNull);
  });

  test('a field that changes from an int to an equal double is painted', () {
    final documents = _Documents();
    final painted = documents.written;
    final painter = JsonPainter(documents);
    Component tree(num value) =>
        Document(painter: painter, child: Field('v', value));

    final (binding, host) = _mount(tree(1));
    host.show(tree(1.0));
    binding.pump();
    final fresh = _Documents();
    _mount(Document(painter: JsonPainter(fresh), child: const Field('v', 1.0)));
    expect(painted.last, fresh.written.single);
  });

  test('a field that holds NaN and is updated with NaN paints nothing', () {
    var paints = 0;
    final painter = RecordingPainter((_) => paints++);
    Component tree() => Document(
      painter: painter,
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
