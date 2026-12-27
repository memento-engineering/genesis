import 'dart:convert';
import 'dart:io';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Shows what [builder] returns, and builds again when [Handle.rebuild] runs.
class Host extends StatefulComponent {
  const Host(this.handle, this.builder);

  final Handle handle;
  final Component Function(BuildContext context) builder;

  @override
  State<Host> createState() => HostState();
}

class Handle {
  late void Function() rebuild;
}

class HostState extends State<Host> {
  @override
  void initState() => component.handle.rebuild = () => setState(() {});

  @override
  Component build(BuildContext context) => component.builder(context);
}

class Group extends MultiChildComponent {
  const Group(List<Component> children) : super(children: children);
}

class App extends StatelessComponent {
  const App();

  @override
  Component build(BuildContext context) => const Group([]);
}

class StepView extends StatelessComponent {
  const StepView(this.step);

  final String step;

  @override
  Component build(BuildContext context) =>
      Node('step', children: [Field('id', step)]);
}

class StationView extends StatelessComponent {
  const StationView();

  @override
  Component build(BuildContext context) => const Field('name', 'alpha');
}

/// Counts the frames that run on it.
class CountingOwner extends BuildOwner {
  int flushes = 0;

  @override
  List<Element> flush() {
    flushes++;
    return super.flush();
  }
}

/// Hands every render object it creates to [onCreate], and shows [value].
class Tapped extends RenderComponent {
  const Tapped(this.onCreate, {this.child, this.read});

  final void Function(RenderObject object) onCreate;
  final Component? child;
  final Object? Function(BuildContext context)? read;

  @override
  RenderElement createElement() => TappedElement(this);

  @override
  RenderField createRenderObject(BuildContext context) {
    final object = RenderField('tapped', read?.call(context));
    onCreate(object);
    return object;
  }

  @override
  void updateRenderObject(BuildContext context, RenderField object) {
    object.value = read?.call(context);
  }
}

class TappedElement extends RenderElement {
  TappedElement(Tapped super.component);

  Element? _child;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    final child = (component as Tapped).child;
    if (child != null) _child = updateChild(null, child, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }
}

/// Mounts [component], and throws what a painter refuses it with.
TreeBinding mount(Component component) {
  final owner = RecordingBuildOwner();
  final binding = TreeBinding(owner: owner);
  addTearDown(binding.dispose);
  throwReported(owner, () => binding.attachRoot(component));
  return binding;
}

String write(
  DataPainter Function(StringSink sink) painterOn,
  Component component,
) {
  final out = StringBuffer();
  mount(Document(painter: painterOn(out), child: component));
  return out.toString();
}

String json(Component component) => write(JsonPainter.new, component);
String markdown(Component component) => write(MarkdownPainter.new, component);
String xml(Component component) => write(XmlPainter.new, component);

/// The cells of a table row as GitHub reads them: a backslash takes the
/// character after it along, and any other pipe ends a cell.
List<String> cellsOf(String row) {
  final cells = <String>[];
  final cell = StringBuffer();
  for (var i = 1; i < row.length; i++) {
    if (row[i] == r'\' && i + 1 < row.length) {
      cell.write(row[i]);
      i++;
      cell.write(row[i]);
    } else if (row[i] == '|') {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(row[i]);
    }
  }
  return cells;
}

void main() {
  group('markdown', () {
    test('a table row has one cell per column when a value holds a backslash '
        'before a pipe', () {
      final lines = markdown(
        const Sequence(
          's',
          children: [
            Node('r', children: [Field('a', r'x\|y'), Field('b', 1)]),
          ],
        ),
      ).split('\n');

      expect(cellsOf(lines[1]), hasLength(2));
      expect(cellsOf(lines[3]), hasLength(2));
    });

    test('a value that ends with a backslash stays in its cell', () {
      final lines = markdown(
        const Sequence(
          's',
          children: [
            Node('r', children: [Field('a', r'C:\'), Field('b', 1)]),
          ],
        ),
      ).split('\n');

      expect(cellsOf(lines[3]), hasLength(2));
    });

    test('a field after a group is not written as a field of that group', () {
      const beside = Node(
        'n',
        children: [
          Node('group', children: [Field('a', 1)]),
          Field('b', 2),
        ],
      );
      const inside = Node(
        'n',
        children: [
          Node('group', children: [Field('a', 1), Field('b', 2)]),
        ],
      );

      expect(json(beside), isNot(json(inside)));
      expect(markdown(beside), isNot(markdown(inside)));
    });

    test('a field whose name is in brackets is not a link definition', () {
      // A line of this shape defines a link and shows nothing.
      expect(
        markdown(const Field('[warning]', 'overheated')),
        isNot(matches(RegExp(r'^- \[[^\]\\]+\]: \S+\n$'))),
      );
    });
  });

  group('XML', () {
    test('a tree that is refused writes nothing', () {
      final out = StringBuffer();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);

      void attach() => binding.attachRoot(
        Document(
          painter: XmlPainter(out),
          child: const Node(
            'n',
            children: [Field('ok', 1), Field('not ok', 2)],
          ),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);
      expect(out.toString(), isEmpty);
    });

    test('names at the edges of the rule', () {
      for (final name in ['a\u00B7', 'a\u0300', '\u00C0', 'a-', 'xml', '_']) {
        expect(xml(Field(name, null)), '<$name></$name>');
      }
      for (final name in [
        '\u00B7a',
        '\u0300a',
        '\u00D7',
        '\u037E',
        'a\u00F7',
      ]) {
        expect(() => xml(Field(name, null)), throwsStateError, reason: name);
      }
    });

    test('the end of a character data section is escaped', () {
      expect(xml(const Field('f', ']]>')), '<f>]]&gt;</f>');
    });
  });

  group('JSON', () {
    test('a tree that is refused writes nothing', () {
      final out = StringBuffer();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);

      void attach() => binding.attachRoot(
        Document(
          painter: JsonPainter(out),
          child: const Node(
            'n',
            children: [Field('a', 1), Field('b', double.nan)],
          ),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);
      expect(out.toString(), isEmpty);
    });

    test('keys keep the order of the children, names that are numbers too', () {
      expect(
        json(
          const Node(
            'n',
            children: [Field('10', 1), Field('2', 2), Field('a', 3)],
          ),
        ),
        '{"n":{"10":1,"2":2,"a":3}}',
      );
    });

    test('half of a surrogate pair is written so that it reads back', () {
      const text = 'a\uD800b';
      expect(jsonDecode(json(const Field('f', text))), {'f': text});
    });
  });

  group('a field', () {
    test('that holds one NaN and is given another paints nothing', () {
      var paints = 0;
      var value = double.nan;
      final handle = Handle();
      final binding = mount(
        Document(
          painter: RecordingPainter((_) => paints++),
          child: Host(handle, (_) => Field('ratio', value)),
        ),
      );

      // Also a NaN, with its sign bit the other way round.
      value = -value;
      expect(value, isNaN);
      handle.rebuild();
      binding.pump();

      expect(paints, 1);
    });

    test('that is refused with a new name is named by the new name', () {
      var next = const Field('old', 1);
      final handle = Handle();
      final binding = mount(
        Document(
          painter: RecordingPainter((_) {}),
          child: Host(handle, (_) => next),
        ),
      );

      next = const Field('new', <int>[]);
      handle.rebuild();

      expect(reportedBy(binding, binding.pump), [
        isA<ArgumentError>().having(
          (error) => error.message,
          'message',
          contains('"new"'),
        ),
      ]);
    });

    test('goes through every kind of value and back', () {
      final written = <String>[];
      final out = StringBuffer();
      Object? value;
      final handle = Handle();
      final binding = mount(
        Document(
          painter: JsonPainter(out),
          child: Host(handle, (_) => Field('f', value)),
        ),
      );
      void keepWritten() {
        if (out.isNotEmpty) written.add('$out');
        out.clear();
      }

      keepWritten();
      for (final next in <Object?>[true, 1, 1.0, '1.0', FileMode.read, null]) {
        value = next;
        handle.rebuild();
        expect(reportedBy(binding, binding.pump), [
          if (next is FileMode) isArgumentError,
        ]);
        keepWritten();
      }
      expect(written, [
        '{"f":null}',
        '{"f":true}',
        '{"f":1}',
        '{"f":1.0}',
        '{"f":"1.0"}',
        // The host holds the refusal, and a stand-in is in place of its child.
        allOf(
          startsWith('{"error-1":{"message":"Invalid argument (value): '),
          matches(r'"context":"building Host#\d+"\}\}$'),
        ),
        '{"f":null}',
      ]);
    });

    test('takes no datum beneath its object', () {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      expect(
        () => binding.attachRoot(
          Document(
            painter: RecordingPainter((_) {}),
            child: Tapped((_) {}, child: const Field('a', 1)),
          ),
        ),
        throwsStateError,
      );
      expect(binding.rootElement, isNull);
    });
  });

  group('a document', () {
    test('whose painter throws paints again at the next change', () {
      var fail = true;
      var value = 1;
      final painted = <Object?>[];
      final handle = Handle();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      void attach() => binding.attachRoot(
        Document(
          painter: RecordingPainter((context) {
            if (fail) throw StateError('painter');
            painted.add((context.root! as RenderField).value);
          }),
          child: Host(handle, (_) => Field('a', value)),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);

      fail = false;
      value = 2;
      handle.rebuild();
      binding.pump();

      expect(painted, [2]);
    });

    test('given another painter calls it in the frame of the update when it '
        'says so, and else at the next change of the tree', () {
      for (final repaints in [true, false]) {
        final calls = <String>[];
        RecordingPainter named(String name) => RecordingPainter(
          (_) => calls.add(name),
          onShouldRepaint: (_) => repaints,
        );
        var painter = named('first');
        final second = named('second');
        var value = 1;
        final handle = Handle();
        final binding = mount(
          Host(
            handle,
            (_) => Document(painter: painter, child: Field('a', value)),
          ),
        );

        painter = second;
        handle.rebuild();
        binding.pump();
        expect(calls, ['first', if (repaints) 'second']);

        value = 2;
        handle.rebuild();
        binding.pump();
        expect(calls, ['first', if (repaints) 'second', 'second']);
      }
    });
  });

  group('the documented contract', () {
    test('the example of the binding runs', () {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(const App());
      expect(binding.rootElement!.component, isA<App>());
    });

    test('the examples of the document run, with a sink such as stdout', () {
      final StringSink sink = stdout;
      expect(sink, isNotNull);

      final out = StringBuffer();
      final steps = ['one', 'two'];
      mount(
        Document(
          painter: JsonPainter(out),
          child: Node(
            'station',
            children: [
              const Field('name', 'alpha'),
              Sequence('steps', children: [for (final s in steps) StepView(s)]),
            ],
          ),
        ),
      );
      expect(
        '$out',
        '{"station":{"name":"alpha","steps":[{"id":"one"},{"id":"two"}]}}',
      );
      expect(json(const StationView()), '{"name":"alpha"}');
    });

    test('a render object is updated when a value it read has changed', () {
      final handle = Handle();
      var provided = 1;
      final values = <Object?>[];
      // One instance, so only the value it depends on rebuilds it.
      final child = Tapped(
        (_) {},
        read: (context) => context.dependOnInheritedValueOfExactType<int>(),
      );
      final binding = mount(
        Document(
          painter: RecordingPainter(
            (context) => values.add((context.root! as RenderField).value),
          ),
          child: Host(
            handle,
            (_) => InheritedComponent<int>(value: provided, child: child),
          ),
        ),
      );

      provided = 2;
      handle.rebuild();
      binding.pump();

      expect(values, [1, 2]);
    });

    test('an object beneath one that is in no render tree has a parent and '
        'no owner', () {
      late RenderObject object;
      mount(Node('n', children: [Tapped((created) => object = created)]));

      expect(object.owner, isNull);
      expect(object.parent, isA<RenderNode>());
      expect(object.parent!.owner, isNull);
    });

    test(
      'scheduleFrame called from a build schedules the next frame',
      () async {
        final owner = CountingOwner();
        final binding = TreeBinding(owner: owner);
        addTearDown(binding.dispose);
        final handle = Handle();
        var ask = false;
        binding.attachRoot(
          Host(handle, (_) {
            if (ask) binding.scheduleFrame();
            ask = false;
            return const Group([]);
          }),
        );
        ask = true;
        handle.rebuild();
        final before = owner.flushes;
        binding.pump();
        await pumpEventQueue();

        expect(owner.flushes - before, 2);
      },
    );

    test('scheduleFrame called from a painter schedules the next '
        'frame', () async {
      final owner = CountingOwner();
      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      binding.attachRoot(
        Document(
          painter: RecordingPainter((_) => binding.scheduleFrame()),
          child: const Field('a', 1),
        ),
      );
      await pumpEventQueue();

      expect(owner.flushes, 2);
    });

    test('a state set by a build that comes before it builds in the same '
        'frame, not in the next', () {
      final outer = Handle();
      final inner = Handle();
      var innerBuilds = 0;
      var tell = false;
      final child = Host(inner, (_) {
        innerBuilds++;
        return const Group([]);
      });
      final binding = mount(
        Host(outer, (_) {
          if (tell) inner.rebuild();
          return child;
        }),
      );

      tell = true;
      outer.rebuild();
      binding.pump();

      expect(innerBuilds, 2);
      expect(binding.owner.needsFlush, isFalse);
    });

    test('XML writes the control characters above the ASCII range, which it '
        'can carry', () {
      expect(xml(const Field('f', 'a\u007F\u0085b')), '<f>a\u007F\u0085b</f>');
    });

    test('a markdown table writes several data on one line, and a sequence of '
        'fields is no table', () {
      expect(
        markdown(
          const Sequence(
            's',
            children: [
              Node('r', children: [Field('a', 1), Field('b', 2)]),
            ],
          ),
        ),
        '# s\n| a | b |\n|---|---|\n| 1 | 2 |\n',
      );
      expect(
        markdown(const Sequence('s', children: [Field('a', 1)])),
        '# s\n- a: 1\n',
      );
    });
  });
}
