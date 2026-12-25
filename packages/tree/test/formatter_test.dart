import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

const _json =
    '{"station":{"name":"alpha","steps":['
    '{"id":"grid-123","state":"live","pid":4012},'
    '{"id":"grid-456","state":"wanted","waitingFor":"lease"}]}}';

const _markdown =
    '# station\n'
    '- name: alpha\n'
    '## steps\n'
    '| id | state | pid | waitingFor |\n'
    '|---|---|---|---|\n'
    '| grid-123 | live | 4012 | |\n'
    '| grid-456 | wanted | | lease |\n';

const _xml =
    '<station><name>alpha</name><steps>'
    '<step><id>grid-123</id><state>live</state><pid>4012</pid></step>'
    '<step><id>grid-456</id><state>wanted</state>'
    '<waitingFor>lease</waitingFor></step>'
    '</steps></station>';

const _reference = Node(
  'station',
  children: [
    Field('name', 'alpha'),
    Sequence(
      'steps',
      children: [
        Node(
          'step',
          children: [
            Field('id', 'grid-123'),
            Field('state', 'live'),
            Field('pid', 4012),
          ],
        ),
        Node(
          'step',
          children: [
            Field('id', 'grid-456'),
            Field('state', 'wanted'),
            Field('waitingFor', 'lease'),
          ],
        ),
      ],
    ),
  ],
);

/// Mounts [component] under a report and returns the data tree it painted.
RenderData _mount(Component component, {void Function()? onPaint}) {
  final binding = TreeBinding();
  addTearDown(binding.dispose);
  RenderData? painted;
  binding.attachRoot(
    Report(
      onPaint: (root) {
        painted = root;
        onPaint?.call();
      },
      child: component,
    ),
  );
  return painted!;
}

String _format(Formatter formatter, RenderData root) {
  final out = StringBuffer();
  formatter.format(root, out);
  return out.toString();
}

String _jsonOf(Component c) => _format(const JsonFormatter(), _mount(c));
String _markdownOf(Component c) =>
    _format(const MarkdownFormatter(), _mount(c));
String _xmlOf(Component c) => _format(const XmlFormatter(), _mount(c));

Matcher _stateErrorNaming(List<String> parts) => throwsA(
  isA<StateError>().having(
    (error) => error.message,
    'message',
    allOf([for (final part in parts) contains(part)]),
  ),
);

/// Counts its builds and shows [child].
class _Counted extends StatelessComponent {
  const _Counted(this.onBuild, this.child);

  final void Function() onBuild;
  final Component child;

  @override
  Component build(BuildContext context) {
    onBuild();
    return child;
  }
}

void main() {
  group('the reference tree', () {
    for (final (title, formatter, document) in const [
      ('JSON', JsonFormatter(), _json),
      ('markdown', MarkdownFormatter(), _markdown),
      ('XML', XmlFormatter(), _xml),
    ]) {
      test('formats to its $title document byte for byte, every time', () {
        final root = _mount(_reference);
        final first = _format(formatter, root);
        final second = _format(formatter, root);
        expect(utf8.encode(first), utf8.encode(document));
        expect(utf8.encode(second), utf8.encode(document));
      });
    }
  });

  group('JSON', () {
    test('refuses a node with two children of one name, naming both', () {
      final root = _mount(
        const Node('station', children: [Field('pid', 1), Field('pid', 2)]),
      );
      expect(
        () => _format(const JsonFormatter(), root),
        _stateErrorNaming(['"station"', '"pid"']),
      );
    });

    test('writes a sequence whose children share a name as an array', () {
      expect(
        _jsonOf(
          const Sequence('pids', children: [Field('pid', 1), Field('pid', 2)]),
        ),
        '{"pids":[1,2]}',
      );
    });

    test('refuses a field that is NaN or infinite', () {
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final root = _mount(Node('n', children: [Field('load', value)]));
        expect(
          () => _format(const JsonFormatter(), root),
          _stateErrorNaming(['"load"', '$value']),
        );
      }
    });

    test('writes null, bools, numbers and strings as JSON values', () {
      expect(
        _jsonOf(
          const Node(
            'n',
            children: [
              Field('none', null),
              Field('yes', true),
              Field('no', false),
              Field('int', -7),
              Field('double', 2.5),
              Field('string', 'x'),
              Field('empty', ''),
            ],
          ),
        ),
        '{"n":{"none":null,"yes":true,"no":false,"int":-7,"double":2.5,'
        '"string":"x","empty":""}}',
      );
    });

    test('escapes strings and names that need it', () {
      const text = 'a "quote" \\ slash\nline\ttab\u0001 é';
      final written = _jsonOf(
        const Node('a"b', children: [Field('c\nd', text)]),
      );
      expect(
        written,
        r'{"a\"b":{"c\nd":"a \"quote\" \\ slash\nline\ttab\u0001 é"}}',
      );
      expect(jsonDecode(written), {
        'a"b': {'c\nd': text},
      });
    });

    test('writes negative zero and large numbers so they read back', () {
      final written = _jsonOf(
        const Sequence(
          's',
          children: [
            Field('a', -0.0),
            Field('b', 9223372036854775807),
            Field('c', 1e300),
          ],
        ),
      );
      expect(written, '{"s":[-0.0,9223372036854775807,1e+300]}');
    });

    test('writes empty names, empty groups and a root field', () {
      expect(_jsonOf(const Node('')), '{"":{}}');
      expect(_jsonOf(const Sequence('s')), '{"s":[]}');
      expect(_jsonOf(const Field('f', 1)), '{"f":1}');
    });
  });

  group('XML', () {
    test('refuses a name that is not an XML name', () {
      for (final name in [
        '1st',
        'two words',
        '',
        '-a',
        '.a',
        'a\n',
        'a>b',
        'a&b',
      ]) {
        for (final component in <Component>[
          Node(name),
          Sequence(name),
          Node('ok', children: [Field(name, 1)]),
        ]) {
          final root = _mount(component);
          expect(
            () => _format(const XmlFormatter(), root),
            _stateErrorNaming(['"$name"']),
            reason: 'name "$name"',
          );
        }
      }
    });

    test('escapes ampersands and angle brackets in text', () {
      expect(
        _xmlOf(const Field('f', 'a < b && c > d &amp;')),
        '<f>a &lt; b &amp;&amp; c &gt; d &amp;amp;</f>',
      );
    });

    test('writes a null field as an empty element', () {
      expect(
        _xmlOf(const Node('n', children: [Field('f', null)])),
        '<n><f></f></n>',
      );
    });

    test('accepts hyphens, full stops, underscores, colons and non-ASCII '
        'letters in names', () {
      for (final name in [
        'a-b',
        'a.b',
        'a_b',
        '_a',
        'a:b',
        ':a',
        'a1',
        'étape',
        'Ωμέγα',
        '名前',
        '\u{10400}',
      ]) {
        expect(_xmlOf(Field(name, 1)), '<$name>1</$name>');
      }
    });

    test('refuses a value that holds a character XML cannot carry', () {
      for (final text in const [
        'a\u0000b',
        'a\u001Bc',
        'a\u000Bb',
        'a\uFFFFb',
        'a\uD800b',
      ]) {
        expect(
          () => _xmlOf(Field('f', text)),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('"f"'),
            ),
          ),
          reason: text.codeUnits.toString(),
        );
      }
      // A tab, a line feed and a character beyond the first plane are text.
      expect(_xmlOf(const Field('f', 'a\tb\nc\u{1F600}')), contains('a\tb\nc'));
    });

    test('keeps a carriage return apart from a line feed', () {
      // An XML reader turns a raw carriage return into a line feed.
      expect(
        _xmlOf(const Field('f', 'a\rb')),
        isNot(contains('\r')),
        reason: 'a carriage return must be written as a reference',
      );
    });
  });

  group('markdown', () {
    test('writes a sequence of nodes with differing fields as one table with '
        'columns in first-seen order', () {
      expect(
        _markdownOf(
          const Sequence(
            's',
            children: [
              Node('r', children: [Field('b', 1)]),
              Node('r', children: [Field('c', 2), Field('a', 3)]),
              Node('r'),
              Node('r', children: [Field('a', 4), Field('b', '')]),
            ],
          ),
        ),
        '# s\n'
        '| b | c | a |\n'
        '|---|---|---|\n'
        '| 1 | | |\n'
        '| | 2 | 3 |\n'
        '| | | |\n'
        '| | | 4 |\n',
      );
    });

    test('writes a sequence with a field child one level deeper', () {
      expect(
        _markdownOf(
          const Sequence(
            's',
            children: [
              Node('r', children: [Field('a', 1)]),
              Field('b', 2),
            ],
          ),
        ),
        '# s\n## r\n- a: 1\n- b: 2\n',
      );
    });

    test(
      'writes a sequence with a node that holds a node one level deeper',
      () {
        expect(
          _markdownOf(
            const Sequence(
              's',
              children: [
                Node('r', children: [Field('a', 1)]),
                Node(
                  'r',
                  children: [
                    Node('inner', children: [Field('b', 2)]),
                  ],
                ),
              ],
            ),
          ),
          '# s\n## r\n- a: 1\n## r\n### inner\n- b: 2\n',
        );
      },
    );

    test('writes an empty sequence as its heading alone', () {
      expect(_markdownOf(const Sequence('s')), '# s\n');
    });

    test('writes a sequence of nodes with no fields as headings', () {
      expect(
        _markdownOf(const Sequence('s', children: [Node('a'), Node('b')])),
        '# s\n## a\n## b\n',
      );
    });

    test('escapes a pipe or a newline in a table cell and column name', () {
      expect(
        _markdownOf(
          const Sequence(
            's',
            children: [
              Node(
                'r',
                children: [Field('a|b', 'c|d'), Field('e', 'f\ng\r\nh\ri')],
              ),
            ],
          ),
        ),
        '# s\n'
        '| a\\|b | e |\n'
        '|---|---|\n'
        '| c\\|d | f<br>g<br>h<br>i |\n',
      );
    });

    test('gives each nested group one more number sign', () {
      expect(
        _markdownOf(
          const Node(
            'a',
            children: [
              Node(
                'b',
                children: [
                  Sequence(
                    'c',
                    children: [
                      Sequence('d', children: [Field('e', 1)]),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        '# a\n## b\n### c\n#### d\n- e: 1\n',
      );
    });

    test('writes a root field as one list item', () {
      expect(_markdownOf(const Field('name', 'alpha')), '- name: alpha\n');
    });

    test('writes a field whose value has a newline on one line', () {
      final written = _markdownOf(
        const Node('n', children: [Field('note', 'a\n## forged')]),
      );
      expect('\n'.allMatches(written), hasLength(2));
    });

    test('keeps both fields of one name in a table row', () {
      final written = _markdownOf(
        const Sequence(
          's',
          children: [
            Node('r', children: [Field('pid', 1), Field('pid', 2)]),
          ],
        ),
      );
      expect(written, contains('1'));
      expect(written, contains('2'));
    });
  });

  test('every formatter writes a tree hundreds of levels deep', () {
    const depth = 300;
    Component tree = const Field('leaf', 1);
    for (var i = 0; i < depth; i++) {
      tree = Node('n', children: [tree]);
    }
    final root = _mount(tree);
    expect(
      _format(const JsonFormatter(), root),
      '${'{"n":' * depth}{"leaf":1}${'}' * depth}',
    );
    expect(
      _format(const XmlFormatter(), root),
      '${'<n>' * depth}<leaf>1</leaf>${'</n>' * depth}',
    );
    expect(
      _format(const MarkdownFormatter(), root),
      endsWith('${'#' * depth} n\n- leaf: 1\n'),
    );
  });

  test('formatting reads the tree and rebuilds and repaints nothing', () async {
    var builds = 0;
    var paints = 0;
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    late RenderData root;
    binding.attachRoot(
      Report(
        onPaint: (painted) {
          root = painted;
          paints++;
        },
        child: _Counted(() => builds++, _reference),
      ),
    );
    expect((builds, paints), (1, 1));

    _format(const JsonFormatter(), root);
    _format(const MarkdownFormatter(), root);
    _format(const XmlFormatter(), root);

    expect(binding.owner.needsFlush, isFalse);
    await pumpEventQueue();
    binding.pump();
    expect((builds, paints), (1, 1));
  });
}
