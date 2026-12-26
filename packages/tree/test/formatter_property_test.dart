import 'dart:convert';
import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';

enum Mode { idle, busy }

class Handle {
  late void Function(void Function() change) change;
}

/// Shows what [builder] returns, and builds again through [handle].
class Host extends StatefulComponent {
  const Host(this.handle, this.builder);

  final Handle handle;
  final Component Function() builder;

  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  @override
  void initState() => component.handle.change = setState;

  @override
  Component build(BuildContext context) => component.builder();
}

class Wrapped extends StatelessComponent {
  const Wrapped(this.child, {super.key});

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// A sink whose writes throw while [broken].
class BreakingSink implements StringSink {
  final StringBuffer held = StringBuffer();
  bool broken = true;

  void _check() {
    if (broken) throw const FormatException('the sink is closed');
  }

  @override
  void write(Object? object) {
    _check();
    held.write(object);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    _check();
    held.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _check();
    held.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    _check();
    held.writeln(object);
  }
}

String format(Formatter formatter, RenderData root) {
  final out = StringBuffer();
  formatter.format(root, out);
  return out.toString();
}

const formatters = <Formatter>[
  JsonFormatter(),
  MarkdownFormatter(),
  XmlFormatter(),
];

/// What each formatter makes of [root]: its document, or its refusal.
List<String> documentsOf(RenderData root) => [
  for (final formatter in formatters) _documentOf(formatter, root),
];

String _documentOf(Formatter formatter, RenderData root) {
  try {
    return format(formatter, root);
  } on StateError catch (error) {
    return 'refused: ${error.message}';
  }
}

RenderData treeOf(Component component) {
  final binding = TreeBinding();
  addTearDown(binding.dispose);
  late RenderData painted;
  binding.attachRoot(
    Report(onPaint: (root) => painted = root, child: component),
  );
  return painted;
}

String markdown(Component component) =>
    format(const MarkdownFormatter(), treeOf(component));

/// The data a random tree declares, kept apart from the package under test.
class Datum {
  Datum(this.name, this.value) : kind = 'field', children = const [];
  Datum.group(this.kind, this.name, this.children) : value = null;

  final String kind;
  final String name;
  final Object? value;
  final List<Datum> children;

  Object? key;
  bool wrapped = false;

  Component get component {
    final key = this.key == null ? null : ValueKey(this.key!);
    final parts = [for (final child in children) child.component];
    final inner = wrapped ? null : key;
    final shown = switch (kind) {
      'field' => Field(name, value, key: inner),
      'node' => Node(name, key: inner, children: parts),
      _ => Sequence(name, key: inner, children: parts),
    };
    return wrapped ? Wrapped(shown, key: key) : shown;
  }

  Iterable<Datum> get all sync* {
    yield this;
    for (final child in children) {
      yield* child.all;
    }
  }

  bool get isTable =>
      kind == 'sequence' &&
      children.any((row) => row.children.isNotEmpty) &&
      children.every(
        (row) =>
            row.kind == 'node' &&
            row.children.every((cell) => cell.kind == 'field') &&
            {for (final cell in row.children) cell.name}.length ==
                row.children.length,
      );
}

const _hostile = [
  '',
  ' ',
  'a',
  'b',
  'id',
  'x-1',
  '1st',
  '|',
  r'\',
  r'\|',
  r'\\',
  r'|\',
  '\n',
  '\r\n',
  '\r',
  '\t',
  '[',
  '[a]',
  ']',
  '<br>',
  '&',
  '&amp;',
  '<',
  '>',
  ']]>',
  '"',
  "'",
  '\u0000',
  '\u001F',
  '\u007F',
  '\u0085',
  '\u2028',
  '\uFFFE',
  '\uFFFF',
  '\uD800',
  '\uDC00',
  '\u{1F600}',
  '\u00E9',
  ':',
  '#',
  '-',
  '```',
  'null',
];

class Trees {
  Trees(int seed, {required this.nasty}) : random = Random(seed);

  final Random random;

  /// How many in a hundred names and texts are hostile.
  final int nasty;

  String text() {
    if (random.nextInt(100) >= nasty) {
      return const ['a', 'b', 'c', 'id', 'pid'][random.nextInt(5)];
    }
    return [
      for (var i = random.nextInt(4); i >= 0; i--)
        _hostile[random.nextInt(_hostile.length)],
    ].join();
  }

  Object? value() => switch (random.nextInt(9)) {
    0 => null,
    1 => random.nextBool(),
    2 => random.nextInt(5) - 2,
    3 => const [0.0, -0.0, 1.0, 1.5, 1e300, 5e-324][random.nextInt(6)],
    4 when random.nextInt(100) < nasty => const [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ][random.nextInt(3)],
    _ => text(),
  };

  /// A list of groups of fields, which markdown writes as a table unless a
  /// row repeats a name.
  Datum rows() => Datum.group('sequence', text(), [
    for (var i = random.nextInt(4); i >= 0; i--)
      Datum.group('node', text(), [
        for (var j = random.nextInt(4); j > 0; j--) Datum(text(), value()),
      ]),
  ]);

  Datum datum([int depth = 3]) {
    if (depth > 0 && random.nextInt(5) == 0) return rows();
    final kind = depth == 0 ? 0 : random.nextInt(5);
    final Datum made;
    if (kind < 2 && depth < 3) {
      made = Datum(text(), value());
    } else {
      final children = [
        for (var i = random.nextInt(4); i > 0; i--)
          datum(depth == 0 ? 0 : depth - 1),
      ];
      final keys = [0, 1, 2, 3, 4]..shuffle(random);
      for (final child in children) {
        if (random.nextBool()) child.key = keys.removeLast();
      }
      made = Datum.group(kind.isEven ? 'node' : 'sequence', text(), children);
    }
    return made..wrapped = random.nextInt(4) == 0;
  }
}

/// The cells of a table row: a backslash takes the character after it along,
/// and any other pipe ends a cell. Escapes are undone.
List<String> cellsOf(String row) {
  final cells = <String>[];
  final cell = StringBuffer();
  for (var i = 1; i < row.length; i++) {
    if (row[i] == r'\') {
      cell.write(row[++i]);
    } else if (row[i] == '|') {
      cells.add('$cell');
      cell.clear();
    } else {
      cell.write(row[i]);
    }
  }
  expect('$cell', '', reason: 'the row ends with a separator: $row');
  return cells;
}

String oneLine(Object? value) =>
    '$value'.replaceAll(RegExp('\r\n|\r|\n'), '<br>');

/// Checks [lines] against [datum], and returns the index after its lines.
int checkMarkdown(Datum datum, List<String> lines, int at, int level) {
  final name = oneLine(datum.name);
  if (datum.kind == 'field') {
    final escaped = name.replaceFirstMapped(
      RegExp(r'^([ \t]*)\['),
      (match) => '${match[1]}\\[',
    );
    expect(lines[at], '- $escaped: ${oneLine(datum.value)}');
    return at + 1;
  }
  expect(lines[at++], '${'#' * level} $name');
  if (datum.isTable) {
    final columns = {
      for (final row in datum.children)
        for (final cell in row.children) cell.name,
    }.toList();
    String shown(String text) => text.isEmpty ? ' ' : ' $text ';
    expect(cellsOf(lines[at++]), [
      for (final column in columns) shown(oneLine(column)),
    ]);
    expect(lines[at++], '|${'---|' * columns.length}');
    for (final row in datum.children) {
      final values = {
        for (final cell in row.children) cell.name: oneLine(cell.value),
      };
      expect(cellsOf(lines[at++]), [
        for (final column in columns) shown(values[column] ?? ''),
      ]);
    }
    return at;
  }
  final order = datum.kind == 'sequence'
      ? datum.children
      : [
          ...datum.children.where((child) => child.kind == 'field'),
          ...datum.children.where((child) => child.kind != 'field'),
        ];
  for (final child in order) {
    at = checkMarkdown(child, lines, at, level + 1);
  }
  return at;
}

Object? jsonValue(Datum datum) => switch (datum.kind) {
  'field' => datum.value,
  'node' => {for (final child in datum.children) child.name: jsonValue(child)},
  _ => [for (final child in datum.children) jsonValue(child)],
};

bool jsonHolds(Datum datum) => datum.all.every((each) {
  final value = each.value;
  if (value is double && !value.isFinite) return false;
  return each.kind != 'node' ||
      {for (final child in each.children) child.name}.length ==
          each.children.length;
});

bool _nameStart(int c) =>
    c == 0x3A ||
    c == 0x5F ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0xC0 && c <= 0x2FF && c != 0xD7 && c != 0xF7) ||
    (c >= 0x370 && c <= 0x1FFF && c != 0x37E) ||
    c == 0x200C ||
    c == 0x200D ||
    (c >= 0x2070 && c <= 0x218F) ||
    (c >= 0x2C00 && c <= 0x2FEF) ||
    (c >= 0x3001 && c <= 0xD7FF) ||
    (c >= 0xF900 && c <= 0xFDCF) ||
    (c >= 0xFDF0 && c <= 0xFFFD) ||
    (c >= 0x10000 && c <= 0xEFFFF);

bool _nameRest(int c) =>
    _nameStart(c) ||
    c == 0x2D ||
    c == 0x2E ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0xB7 ||
    (c >= 0x300 && c <= 0x36F) ||
    c == 0x203F ||
    c == 0x2040;

bool xmlName(String name) =>
    name.isNotEmpty &&
    _nameStart(name.runes.first) &&
    name.runes.skip(1).every(_nameRest);

bool xmlText(String text) => text.runes.every(
  (c) =>
      c == 9 ||
      c == 10 ||
      c == 13 ||
      (c >= 0x20 && c <= 0xD7FF) ||
      (c >= 0xE000 && c <= 0xFFFD) ||
      c >= 0x10000,
);

bool xmlHolds(Datum datum) => datum.all.every(
  (each) =>
      xmlName(each.name) && (each.value == null || xmlText('${each.value}')),
);

/// Reads the element of [datum] at [at] in [document], and returns the index
/// after it. Fails for anything that is not well formed.
int checkXml(Datum datum, String document, int at) {
  final open = '<${datum.name}>';
  expect(document.startsWith(open, at), isTrue, reason: '$open at $at');
  at += open.length;
  if (datum.kind == 'field') {
    final end = document.indexOf('<', at);
    final raw = document.substring(at, end);
    expect(raw, isNot(contains('>')));
    expect(raw, isNot(contains('\r')));
    final text = raw.replaceAllMapped(
      RegExp('&([^;]*);?'),
      (match) => switch (match[0]) {
        '&amp;' => '&',
        '&lt;' => '<',
        '&gt;' => '>',
        '&#13;' => '\r',
        final other => fail('$other is no entity'),
      },
    );
    expect(xmlText(text), isTrue);
    expect(text, datum.value == null ? '' : '${datum.value}');
    at = end;
  } else {
    for (final child in datum.children) {
      at = checkXml(child, document, at);
    }
  }
  final close = '</${datum.name}>';
  expect(document.startsWith(close, at), isTrue, reason: '$close at $at');
  return at + close.length;
}

void main() {
  group('random trees', () {
    for (final nasty in [0, 8, 60]) {
      test('$nasty in a hundred hostile strings: every document holds the '
          'data, or is refused whole', () {
        final trees = Trees(7000 + nasty, nasty: nasty);
        var wroteJson = 0;
        var wroteXml = 0;
        var tables = 0;
        for (var i = 0; i < 2500; i++) {
          final datum = trees.datum();
          final binding = TreeBinding();
          late RenderData root;
          binding.attachRoot(
            Report(onPaint: (data) => root = data, child: datum.component),
          );

          final out = StringBuffer();
          if (jsonHolds(datum)) {
            wroteJson++;
            const JsonFormatter().format(root, out);
            expect('$out', isNot(contains('\n')));
            final expected = jsonEncode({datum.name: jsonValue(datum)});
            expect('$out', expected);
            expect(jsonEncode(jsonDecode('$out')), expected);
          } else {
            expect(
              () => const JsonFormatter().format(root, out),
              throwsStateError,
            );
            expect('$out', isEmpty);
          }

          out.clear();
          if (xmlHolds(datum)) {
            wroteXml++;
            const XmlFormatter().format(root, out);
            expect(checkXml(datum, '$out', 0), out.length);
          } else {
            expect(
              () => const XmlFormatter().format(root, out),
              throwsStateError,
            );
            expect('$out', isEmpty);
          }

          tables += datum.all.where((each) => each.isTable).length;
          final lines = format(const MarkdownFormatter(), root).split('\n');
          expect(lines.removeLast(), '');
          expect(lines.where((line) => line.contains('\r')), isEmpty);
          expect(checkMarkdown(datum, lines, 0, 1), lines.length);
          binding.dispose();
        }
        // The walk reached what it is meant to test.
        expect(wroteJson, greaterThan(100));
        expect(wroteXml, greaterThan(100));
        expect(tables, greaterThan(100));
      });
    }

    test('a tree updated to other data paints the documents a new tree of '
        'that data gives', () {
      final trees = Trees(71, nasty: 20);
      for (var i = 0; i < 400; i++) {
        final handle = Handle();
        var shown = trees.datum();
        // The documents of the last paint: a lost paint leaves them old.
        late List<String> painted;
        final binding = TreeBinding();
        binding.attachRoot(
          Report(
            onPaint: (root) => painted = documentsOf(root),
            child: Host(handle, () => shown.component),
          ),
        );
        for (var step = 0; step < 6; step++) {
          handle.change(() => shown = trees.datum());
          binding.pump();
          final fresh = TreeBinding();
          late List<String> expected;
          fresh.attachRoot(
            Report(
              onPaint: (root) {
                expected = documentsOf(root);
                expect(documentsOf(root), expected);
              },
              child: shown.component,
            ),
          );
          expect(painted, expected, reason: 'tree $i, step $step');
          fresh.dispose();
        }
        binding.dispose();
      }
    });
  });

  group('a field', () {
    test('paints for every change of kind or spelling of its value, and not '
        'for a value written alike', () {
      const values = <(Object?, String)>[
        (null, 'null'),
        (true, 'true'),
        (false, 'false'),
        (0, '0'),
        (0.0, '0.0'),
        (-0.0, '-0.0'),
        (1, '1'),
        (1.0, '1.0'),
        (double.nan, 'NaN'),
        (double.infinity, 'Infinity'),
        ('', ''),
        ('1', '1'),
        ('true', 'true'),
        ('null', 'null'),
        ('idle', 'idle'),
        (Mode.idle, 'idle'),
        (Mode.busy, 'busy'),
      ];
      Object? shown(Object? value) => value is Mode ? value.name : value;
      for (final (from, _) in values) {
        for (final (to, written) in values) {
          for (final renamed in [false, true]) {
            final handle = Handle();
            var field = Field('a', from);
            final paints = <String>[];
            final binding = TreeBinding()
              ..attachRoot(
                Report(
                  onPaint: (root) =>
                      paints.add(format(const MarkdownFormatter(), root)),
                  child: Host(handle, () => field),
                ),
              );
            paints.clear();
            handle.change(() => field = Field(renamed ? 'b' : 'a', to));
            binding.pump();
            final a = shown(from);
            final b = shown(to);
            final alike = a.runtimeType == b.runtimeType && '$a' == '$b';
            expect(
              paints,
              alike && !renamed
                  ? isEmpty
                  : ['- ${renamed ? 'b' : 'a'}: $written\n'],
              reason: '$from to $to',
            );
            binding.dispose();
          }
        }
      }
    });

    test('refused with a new name keeps its old name and value, and shows '
        'the next good ones', () {
      final handle = Handle();
      var field = const Field('old', 1);
      late RenderField object;
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Report(
          onPaint: (root) => object = root as RenderField,
          child: Host(handle, () => field),
        ),
      );
      handle.change(() => field = const Field('new', [1]));
      expect(binding.pump, throwsArgumentError);
      expect((object.name, object.value), ('old', 1));

      handle.change(() => field = const Field('new', 2));
      binding.pump();
      expect((object.name, object.value), ('new', 2));
    });
  });

  group('XML', () {
    test('an error of the sink reaches the caller, and the formatter keeps '
        'nothing of the document it could not write', () {
      final root = treeOf(const Node('n', children: [Field('a', 1)]));
      final sink = BreakingSink();
      const formatter = XmlFormatter();

      expect(() => formatter.format(root, sink), throwsFormatException);
      sink.broken = false;
      formatter.format(root, sink);

      expect('${sink.held}', '<n><a>1</a></n>');
    });

    test('a list of twenty thousand items is written in full', () {
      final root = treeOf(
        Sequence(
          's',
          children: [for (var i = 0; i < 20000; i++) Field('i', i)],
        ),
      );
      expect(
        format(const XmlFormatter(), root),
        '<s>${[for (var i = 0; i < 20000; i++) '<i>$i</i>'].join()}</s>',
      );
    });
  });

  group('markdown', () {
    test('a pipe, a backslash and a line break in a column name stay in the '
        'header cell', () {
      expect(
        markdown(
          const Sequence(
            's',
            children: [
              Node('r', children: [Field('a\\|b\nc', 1), Field(r'\', 2)]),
            ],
          ),
        ),
        '# s\n'
        r'| a\\\|b<br>c | \\ |'
        '\n|---|---|\n| 1 | 2 |\n',
      );
    });

    test('a bracket that starts a column name is written as it is: a header '
        'cell defines no link', () {
      expect(
        markdown(
          const Sequence(
            's',
            children: [
              Node('r', children: [Field('[a]', '[b]: c')]),
            ],
          ),
        ),
        '# s\n| [a] |\n|---|\n| [b]: c |\n',
      );
    });

    test(
      'a field is not hidden when its name starts with a space and a bracket',
      () {
        // A reader drops up to three spaces after the mark of a list item, so
        // `-  [note]: v` defines a link and shows nothing.
        final hidden = RegExp(r'^- [ \t]*\[[^\]\\]+\]: \S+\n$');
        for (final name in [' [note]', '   [note]', '\t[note]']) {
          expect(
            markdown(Field(name, 'overheated')),
            isNot(matches(hidden)),
            reason: '"$name"',
          );
        }
      },
    );
  });

  test('a renderer of its own paints from rendering.dart alone, and a '
      'report beneath it paints its own tree', () {
    final painted = <String>[];
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    binding.attachRoot(
      Screen(
        onPaint: (root) => painted.add('screen ${root.children.length}'),
        child: Report(
          onPaint: (root) => painted.add('report ${root.name}'),
          child: const Field('a', 1),
        ),
      ),
    );
    expect(painted, ['screen 0', 'report a']);
  });

  test('an owner with a pass of its own runs it on lists that are up to date, '
      'and hears of each object that changed', () async {
    final owner = LayoutOwner();
    final handle = Handle();
    var children = const <Component>[Field('a', 1), Field('b', 2)];
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    binding.attachRoot(
      Screen(owner: owner, child: Host(handle, () => Items(children))),
    );
    expect(owner.log, ['layout 2', 'paint']);

    owner.log.clear();
    owner.asked.clear();
    handle.change(
      () => children = const [Field('a', 1), Field('b', 3), Field('c', 4)],
    );
    await Future<void>.delayed(Duration.zero);
    expect(owner.log, ['layout 3', 'paint']);
    expect(owner.asked, contains('b'));
    expect(owner.asked, contains('c'));
    expect(owner.asked, isNot(contains('a')));

    owner.log.clear();
    owner.markAllChildrenDirty();
    await Future<void>.delayed(Duration.zero);
    expect(owner.log, ['layout 3'], reason: 'one frame, and nothing changed');
  });
}

class Items extends MultiChildComponent {
  const Items(List<Component> children) : super(children: children);
}

class LayoutOwner extends RenderOwner {
  final List<String> log = [];
  final List<String> asked = [];

  @override
  void requestPaint(RenderObject object) {
    if (object is RenderData) asked.add(object.name);
    super.requestPaint(object);
  }

  @override
  void flush(List<Element> rebuilt) {
    super.flush(rebuilt);
    log.add('layout ${root!.children.length}');
  }

  @override
  void performPaint(RenderObject root) => log.add('paint');
}

class ScreenObject extends RenderObject {}

class Screen extends RenderComponent {
  const Screen({required this.child, this.owner, this.onPaint});

  final RenderOwner? owner;

  final void Function(RenderObject root)? onPaint;
  final Component child;

  @override
  RenderElement createElement() => ScreenElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => ScreenObject();
}

class ScreenElement extends RenderElement {
  ScreenElement(Screen super.component);

  Element? _child;

  Screen get _screen => component as Screen;

  @override
  RenderOwner createRenderOwner() =>
      _screen.owner ?? PaintingRenderOwner(_screen.onPaint!);

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _child = updateChild(null, renderScopeFor(_screen.child), 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }
}
