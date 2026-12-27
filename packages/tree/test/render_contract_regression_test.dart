import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Builds what a callback returns, and rebuilds when told to.
class _Live extends StatefulComponent {
  const _Live(this.builder);

  final Component Function(BuildContext context) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  @override
  Component build(BuildContext context) => component.builder(context);
}

/// Throws when it is disposed.
class _ThrowsOnDispose extends StatefulComponent {
  const _ThrowsOnDispose();

  @override
  State<_ThrowsOnDispose> createState() => _ThrowsOnDisposeState();
}

class _ThrowsOnDisposeState extends State<_ThrowsOnDispose> {
  @override
  Component build(BuildContext context) => const Field('value', 1);

  @override
  void dispose() => throw const FormatException('dispose failed');
}

/// A renderer of the test's own: a named box with children.
class _RenderBox extends RenderObject {
  _RenderBox(this.name, this.failures);

  final String name;

  /// The names whose next change of children throws.
  final Set<String> failures;

  @override
  void childrenChanged() {
    if (failures.remove(name)) throw FormatException('$name failed');
  }

  String describe() => children.isEmpty
      ? name
      : '$name(${children.map((c) => (c as _RenderBox).describe()).join(' ')})';
}

class _Box extends RenderComponent {
  const _Box(
    this.name,
    this.failures, {
    this.children = const [],
    this.onPaint,
  });

  final String name;
  final Set<String> failures;
  final List<Component> children;
  final void Function(RenderObject root)? onPaint;

  @override
  RenderElement createElement() => _BoxElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBox(name, failures);
}

class _BoxElement extends RenderElement {
  _BoxElement(_Box super.component);

  List<Element> _children = const [];

  @override
  RenderOwner? createRenderOwner() {
    final onPaint = (component as _Box).onPaint;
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
    _children = updateChildren(_children, (component as _Box).children);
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

/// The document the painter of [painterOn] writes for [child]. Throws what
/// the painter refuses it with.
String _format(
  DataPainter Function(StringSink sink) painterOn,
  Component child,
) {
  final out = StringBuffer();
  final owner = RecordingBuildOwner();
  final binding = TreeBinding(owner: owner);
  throwReported(
    owner,
    () => binding.attachRoot(Document(painter: painterOn(out), child: child)),
  );
  binding.dispose();
  return out.toString();
}

void main() {
  test('a field updated from 1 to 1.0 shows what a new field of 1.0 shows', () {
    final out = StringBuffer();
    late BuildContext live;
    Object value = 1;
    final binding = TreeBinding();
    binding.attachRoot(
      Document(
        painter: JsonPainter(out),
        child: _Live((context) {
          live = context;
          return Field('x', value);
        }),
      ),
    );
    expect('$out', '{"x":1}');
    out.clear();

    value = 1.0;
    live.markNeedsRebuild();
    binding.pump();
    binding.dispose();

    final fresh = _format(JsonPainter.new, const Field('x', 1.0));
    expect('$out', fresh);
  });

  test('dispose gives onNeedsFlush back when a state throws on disposal', () {
    final owner = RecordingBuildOwner();
    final binding = TreeBinding(owner: owner)
      ..attachRoot(const _ThrowsOnDispose());

    binding.dispose();

    expect(owner.errors.single.exception, isFormatException);
    expect(binding.rootElement, isNull);
    expect(owner.onNeedsFlush, isNull);
  });

  test('a mark held during the root mount that throws still leaves the '
      'renderers painted', () async {
    var paints = 0;
    final binding = TreeBinding(owner: RecordingBuildOwner());
    addTearDown(binding.dispose);

    void attach() => binding.attachRoot(
      Document(
        painter: RecordingPainter((_) => paints++),
        child: _Live((context) {
          binding.deferMark(() => throw const FormatException('mark failed'));
          return const Field('x', 1);
        }),
      ),
    );
    expect(reportedBy(binding, attach), [isFormatException]);
    await pumpEventQueue();

    expect(binding.rootElement, isNotNull);
    expect(paints, 1);
  });

  test('a render object that throws on a change of its children leaves the '
      'other objects up to date in the next frame', () {
    final failures = <String>{};
    late BuildContext first;
    late BuildContext second;
    var grown = false;
    var shown = '';
    final binding = TreeBinding(owner: RecordingBuildOwner());
    addTearDown(binding.dispose);
    List<Component> leaves(String name) => [
      _Box('$name-1', failures),
      if (grown) _Box('$name-2', failures),
    ];
    binding.attachRoot(
      _Box(
        'root',
        failures,
        onPaint: (root) => shown = (root as _RenderBox).describe(),
        children: [
          _Live((context) {
            first = context;
            return _Box('a', failures, children: leaves('a'));
          }),
          _Live((context) {
            second = context;
            return _Box('b', failures, children: leaves('b'));
          }),
        ],
      ),
    );
    expect(shown, 'root(a(a-1) b(b-1))');

    grown = true;
    failures.add('a');
    first.markNeedsRebuild();
    second.markNeedsRebuild();
    expect(reportedBy(binding, binding.pump), [isFormatException]);
    binding.pump();

    expect(shown, 'root(a(a-1 a-2) b(b-1 b-2))');
  });

  test('markdown writes a field whose value has a line break on one line', () {
    final document = _format(
      MarkdownPainter.new,
      const Field('note', 'first\n# second'),
    );

    expect('\n'.allMatches(document), hasLength(1));
  });

  test('a markdown table does not drop a field whose name a row repeats', () {
    String? document;
    try {
      document = _format(
        MarkdownPainter.new,
        const Sequence(
          'rows',
          children: [
            Node('row', children: [Field('a', 'one'), Field('a', 'two')]),
          ],
        ),
      );
    } on StateError {
      // Refusing it, as the JSON painter does, loses nothing silently.
      return;
    }

    expect(document, allOf(contains('one'), contains('two')));
  });

  test('XML refuses a character that no XML document can hold', () {
    expect(
      () => _format(XmlPainter.new, const Field('x', 'a\u0000b')),
      throwsStateError,
    );
  });

  test('XML escapes a carriage return, which a parser would change', () {
    expect(
      _format(XmlPainter.new, const Field('x', 'a\rb')),
      anyOf('<x>a&#13;b</x>', '<x>a&#xD;b</x>'),
    );
  });

  test('attachRoot refuses an owner that holds a root of its own', () {
    final owner = BuildOwner()
      ..mountRoot(
        const InheritedComponent<int>(value: 1, child: Field('x', 1)),
      );
    addTearDown(owner.dispose);
    final binding = TreeBinding(owner: owner);

    expect(
      () => binding.attachRoot(
        const InheritedComponent<int>(value: 2, child: Field('x', 1)),
      ),
      throwsStateError,
    );
  });
}
