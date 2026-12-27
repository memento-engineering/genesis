// Pins the copy a ChangePainter keeps, and what it says has changed.
import 'dart:convert';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/document_scene.dart';
import 'src/recording_build_owner.dart';

/// A scene of one document that shows what [child] returns, or nothing for
/// null, and is painted by [painter].
Scene show(DataPainter painter, Component? Function() child) =>
    Scene(() => Document(painter: painter, child: Group([?child()])));

/// The datum called [name] in [document].
DataSnapshot find(DataSnapshot? document, String name) {
  final found = <DataSnapshot>[];
  void visit(DataSnapshot datum) {
    if (datum.name == name) found.add(datum);
    childrenOf(datum).forEach(visit);
  }

  visit(document!);
  return found.single;
}

/// One line for each entry: its parent, and what it carries.
List<String> lines(DocumentChanges changes) => [
  for (final entry in changes.entries)
    '${entry.parentPointer}: ${switch (entry) {
      DataInserted(:final index, :final datum) => 'insert ${describe(datum)} at $index',
      DataRemoved(:final index, :final datum) => 'remove ${describe(datum)} at $index',
      DataMoved(:final from, :final to) => 'move $from to $to',
      DataRenamed(:final previousName, :final name, :final datum) => 'rename $previousName to $name, was ${describe(datum)}',
      DataValueChanged(:final previousValue, :final value) => '${written(previousValue)} to ${written(value)}',
    }}',
];

void main() {
  late ChangePainter painter;
  setUp(() => painter = ChangePainter());

  group('the copy', () {
    test('is null before the first paint, and is the document after it', () {
      expect(painter.current, isNull);
      expect(painter.take().isEmpty, isTrue);
      expect(painter.take().before, isNull);

      show(painter, () => const Node('n', children: [Field('a', 1)]));
      expect(describe(painter.current), '"n"{"a"=1}');

      final changes = painter.take();
      expect(changes.before, isNull);
      expect(changes.after, same(painter.current));
      final entry = changes.entries.single as DataInserted;
      expect(entry.datum, same(painter.current));
      expect(entry.id, painter.current!.id);
      expect(entry.index, 0);
      expect(entry.parentId, isNull);
      expect(entry.parentPointer, '');
      expect(changes.entries.clear, throwsUnsupportedError);

      expect(painter.take().isEmpty, isTrue);
    });

    test('gives as JSON what JsonPainter writes', () {
      const document = Node(
        'top',
        children: [
          Field('text', 'a "b"\n'),
          Field('none', null),
          Sequence(
            'list',
            children: [
              Field('same', 1),
              Field('same', 1.0),
              Node('inner', children: [Field('yes', true)]),
              Sequence('empty'),
            ],
          ),
          Node('empty'),
        ],
      );
      final sink = StringBuffer();
      show(JsonPainter(sink), () => document);
      show(painter, () => document);
      expect('{"top":${jsonEncode(painter.current)}}', '$sink');
      expect(
        jsonEncode(painter.current!.toJson()),
        jsonEncode(painter.current),
      );
    });

    test('holds NaN as it is, which jsonEncode refuses', () {
      show(painter, () => const Field('a', double.nan));
      expect(painter.current!.toJson(), isNaN);
      expect(
        () => jsonEncode(painter.current),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    });

    test('cannot be modified', () {
      show(painter, () => const Node('n', children: [Sequence('s')]));
      final node = painter.current! as NodeSnapshot;
      expect(node.children.clear, throwsUnsupportedError);
      final list = node.children.single as SequenceSnapshot;
      expect(() => list.children.add(node), throwsUnsupportedError);
    });

    test('is made again for a field that changed and what is above it, with '
        'the same ids, and is shared for the rest', () {
      var value = 1;
      final scene = show(
        painter,
        () => Node(
          'top',
          children: [
            Node('left', children: [Field('a', value), const Field('b', 0)]),
            const Node('right', children: [Field('c', 0)]),
          ],
        ),
      );
      final before = painter.current;
      value = 2;
      scene.pump();
      final after = painter.current;
      for (final name in ['top', 'left', 'a']) {
        expect(find(after, name), isNot(same(find(before, name))));
        expect(find(after, name).id, same(find(before, name).id));
      }
      for (final name in ['right', 'b']) {
        expect(find(after, name), same(find(before, name)));
      }
      expect(describe(before), contains('"a"=1'));
      expect(describe(after), contains('"a"=2'));
    });

    test('keeps the id of a datum across a reorder, a rename, a move to '
        'another parent, a whole paint and a time outside the document', () {
      final key = GlobalKey();
      final wholes = <bool>[];
      final wrapper = WrappingPainter(
        painter,
        after: (context) => wholes.add(context.isWhole),
      );
      var name = 'x';
      var place = 'left';
      var isLast = false;
      var other = 0;
      final scene = Scene(() {
        final datum = Node(name, key: key, children: const [Field('in', 0)]);
        return Group([
          Document(
            painter: wrapper,
            child: Node(
              'top',
              children: [
                Node(
                  'left',
                  children: [
                    if (place == 'left' && !isLast) datum,
                    Field('other', other, key: const ValueKey('other')),
                    if (place == 'left' && isLast) datum,
                  ],
                ),
                Sequence('right', children: [if (place == 'right') datum]),
              ],
            ),
          ),
          if (place == 'outside') datum,
        ]);
      });
      final id = find(painter.current, 'x').id;
      final inner = find(painter.current, 'in').id;
      expect(id, isNot(isA<RenderObject>()));
      void expectKept() {
        expect(find(painter.current, name).id, same(id));
        expect(find(painter.current, 'in').id, same(inner));
      }

      isLast = true;
      scene.pump();
      expectKept();

      name = 'y';
      scene.pump();
      expectKept();

      place = 'right';
      scene.pump();
      expectKept();

      wrapper.before = (_) => throw StateError('paint');
      other++;
      expect(reportedBy(scene.binding, scene.pump), [isStateError]);
      wrapper.before = null;
      other++;
      scene.pump();
      expect(wholes.last, isTrue);
      expectKept();

      place = 'outside';
      scene.pump();
      expect(describe(painter.current), isNot(contains('"y"')));
      other++;
      scene.pump();
      place = 'left';
      scene.pump();
      expect(wholes.last, isFalse);
      expectKept();
    });

    test('is not touched by a group with two children of one name, which '
        'is reported, and is right once the name is repaired', () {
      var second = 'b';
      var value = 1;
      final scene = show(
        painter,
        () => Node(
          'top',
          children: [
            Field('v', value),
            Node('n', children: [const Field('a', 1), Field(second, 2)]),
          ],
        ),
      );
      painter.take();
      final before = painter.current;

      second = 'a';
      value = 2;
      Matcher refusal(Object message) =>
          isA<StateError>().having((e) => e.message, 'message', message);
      final reports = reportedBy(scene.binding, scene.pump);
      expect(reports, [
        refusal(contains('The node "n" has two children named "a"')),
      ]);
      expect(painter.current, same(before));
      expect(painter.take().isEmpty, isTrue);
      // The words of the painter that refuses the same tree.
      final refused = show(
        JsonPainter(StringBuffer()),
        () => const Node('n', children: [Field('a', 1), Field('a', 2)]),
      );
      expect(
        refused.owner.takeErrors().single.exception,
        refusal((reports.single as StateError).message),
      );

      second = 'c';
      scene.pump();
      expect(describe(painter.current), '"top"{"v"=2,"n"{"a"=1,"c"=2}}');
      expect(lines(painter.take()), [
        '/top: 1 to 2',
        '/top/n: rename b to c, was "b"=2',
      ]);
    });

    test('is null when the document comes to show nothing, and stays when it '
        'unmounts', () {
      var isShown = true;
      final scene = show(
        painter,
        () => isShown ? const Node('n', children: [Field('a', 1)]) : null,
      );
      painter.take();
      isShown = false;
      scene.pump();
      expect(painter.current, isNull);
      final changes = painter.take();
      expect(changes.after, isNull);
      expect(lines(changes), [': remove "n"{"a"=1} at 0']);

      isShown = true;
      scene.pump();
      final last = painter.current;
      expect(last, isNotNull);
      scene.binding.detachRoot();
      expect(painter.current, same(last));
    });

    test('is whole in a painter that takes the place of another, though '
        'nothing in the tree changed', () {
      final second = ChangePainter();
      var shown = painter;
      final scene = Scene(
        () => Document(
          painter: shown,
          child: const Node('n', children: [Field('a', 1)]),
        ),
      );
      shown = second;
      scene.pump();
      expect(describe(second.current), '"n"{"a"=1}');
      expect(second.current!.id, isNot(painter.current!.id));
    });

    test('is of the document that painted last when two share a painter', () {
      var first = 1;
      var second = 1;
      final scene = Scene(
        () => Group([
          Document(
            painter: painter,
            child: Node(
              'one',
              children: [Field('a', first), const Field('b', 0)],
            ),
          ),
          Document(
            painter: painter,
            child: Node(
              'two',
              children: [Field('a', second), const Field('b', 0)],
            ),
          ),
        ]),
      );
      expect(describe(painter.current), '"two"{"a"=1,"b"=0}');
      first = 2;
      scene.pump();
      expect(describe(painter.current), '"one"{"a"=2,"b"=0}');
      second = 2;
      scene.pump();
      expect(describe(painter.current), '"two"{"a"=2,"b"=0}');
      first = second = 3;
      scene.pump();
      expect(describe(painter.current), '"two"{"a"=3,"b"=0}');
    });

    test('is made again in full when another document painted in between, '
        'and each paint names its document', () {
      final documents = <String, List<Object>>{};
      final wrapper = WrappingPainter(
        painter,
        after: (context) => documents
            .putIfAbsent(context.root!.name, () => [])
            .add(context.document),
      );
      var first = 1;
      var second = 1;
      final scene = Scene(
        () => Group([
          Document(
            painter: wrapper,
            child: Node(
              'one',
              children: [Field('a', first), const Field('b', 0)],
            ),
          ),
          Document(painter: wrapper, child: Field('two', second)),
        ]),
      );
      first = 2;
      scene.pump();
      final before = find(painter.current, 'b');
      first = 3;
      scene.pump();
      expect(find(painter.current, 'b'), same(before));
      second = 2;
      scene.pump();
      first = 4;
      scene.pump();
      expect(find(painter.current, 'b'), isNot(same(before)));
      expect(find(painter.current, 'b').id, same(before.id));

      final {'one': one, 'two': two} = documents;
      expect(one, hasLength(4));
      expect(one, everyElement(same(one.first)));
      expect(two, hasLength(2));
      expect(two, everyElement(same(two.first)));
      expect(one.first, isNot(two.first));
      expect(one.first, isNot(isA<RenderOwner>()));
    });

    test('is whole after a field that changed while the other of two '
        'documents with one painter held it', () {
      final key = GlobalKey();
      var value = 1;
      var inFirst = true;
      var other = 0;
      final scene = Scene(() {
        final datum = Node('x', key: key, children: [Field('v', value)]);
        return Group([
          Document(
            painter: painter,
            child: Node('one', children: [if (inFirst) datum]),
          ),
          Document(
            painter: painter,
            child: Node(
              'two',
              children: [Field('o', other), if (!inFirst) datum],
            ),
          ),
        ]);
      });
      inFirst = false;
      value = 2;
      scene.pump();
      expect(describe(painter.current), '"two"{"o"=0,"x"{"v"=2}}');
      inFirst = true;
      scene.pump();
      other = 1;
      scene.pump();
      expect(describe(painter.current), '"two"{"o"=1}');
    });

    test('shows the new value of a field that was moved back in and changed '
        'while its subtree stood outside every document, when both return', () {
      final outer = GlobalKey();
      final inner = GlobalKey();
      var isInside = true;
      var isFieldInside = false;
      var value = 1;
      final scene = Scene(() {
        final field = Field('f', value, key: inner);
        final subtree = Node(
          'outer',
          key: outer,
          children: [
            Node('mid', children: [if (!isFieldInside) field]),
          ],
        );
        return Group([
          Document(
            painter: painter,
            child: Node(
              'top',
              children: [if (isInside) subtree, if (isFieldInside) field],
            ),
          ),
          if (!isInside) subtree,
        ]);
      });
      final ids = [
        for (final name in ['outer', 'mid', 'f'])
          find(painter.current, name).id,
      ];

      isInside = false;
      scene.pump();
      expect(describe(painter.current), '"top"{}');
      isFieldInside = true;
      value = 2;
      scene.pump();
      expect(describe(painter.current), '"top"{"f"=2}');
      isInside = true;
      isFieldInside = false;
      scene.pump();
      expect(describe(painter.current), '"top"{"outer"{"mid"{"f"=2}}}');
      expect([
        for (final name in ['outer', 'mid', 'f'])
          find(painter.current, name).id,
      ], ids);
    });

    test('keeps no render object alive that was removed, nor the tree once its '
        'document is gone', () async {
      late WeakReference<RenderData> node;
      late WeakReference<RenderData> removed;
      var hasExtra = true;
      var hasDocument = true;
      final wrapper = WrappingPainter(
        painter,
        after: (context) {
          final root = context.root! as RenderNode;
          node = WeakReference(root);
          if (hasExtra) removed = WeakReference(root.children.last);
        },
      );
      final scene = Scene(
        () => Group([
          if (hasDocument)
            Document(
              painter: wrapper,
              child: Node(
                'n',
                children: [
                  const Field('a', 1),
                  if (hasExtra) const Field('x', 1),
                ],
              ),
            ),
        ]),
      );
      // Nothing asks for a collection, so allocate until there was one.
      Future<void> expectCollected(WeakReference<RenderData> datum) async {
        for (var i = 0; i < 1000 && datum.target != null; i++) {
          List.filled(200000, i);
          await Future<void>.delayed(Duration.zero);
        }
        expect(datum.target, isNull);
      }

      final before = painter.current;
      hasExtra = false;
      scene.pump();
      await expectCollected(removed);
      expect(node.target, isNotNull);
      expect(describe(before), '"n"{"a"=1,"x"=1}');

      hasDocument = false;
      scene.pump();
      await expectCollected(node);
      expect(describe(painter.current), '"n"{"a"=1}');
    });
  });

  group('when the painter of an earlier document moves a datum with a changed '
      'field after the render step', () {
    // The second document is top{A{g{x}},B{}}, where the first one's painter
    // moves g to B. [extra] is the value of a further field in A, if any.
    late int x;
    late bool isMoved;
    int? extra;
    late int paints;
    late RenderData root;
    late void Function()? between;

    Component top() {
      final moving = Node(
        'g',
        key: const GlobalObjectKey('g'),
        children: [Field('x', x)],
      );
      return Node(
        'top',
        children: [
          Node(
            'A',
            children: [
              if (!isMoved) moving,
              if (extra case final value?) Field('y', value),
            ],
          ),
          Node('B', children: [if (isMoved) moving]),
        ],
      );
    }

    Scene mount() {
      x = 1;
      isMoved = false;
      extra = null;
      paints = 0;
      between = null;
      final reader = WrappingPainter(
        painter,
        after: (context) {
          paints++;
          root = context.root!;
        },
      );
      final first = WrappingPainter(
        ChangePainter(),
        before: (_) => between?.call(),
      );
      return Scene(
        () => Group([
          Document(painter: first, child: Field('first', x)),
          Document(painter: reader, child: top()),
        ]),
      );
    }

    test('the copy is right after the next frame, though that frame moves it '
        'back and no list differs', () {
      final scene = mount();
      final element = scene.elementWhere((c) => c is Node && c.name == 'top');
      between = () {
        between = null;
        isMoved = true;
        element.update(top());
      };
      x = 2;
      scene.pump();
      expect(between, isNull);

      isMoved = false;
      scene.pump();
      expect(describeRendered(root), '"top"{"A"{"g"{"x"=2}},"B"{}}');
      expect(describe(painter.current), describeRendered(root));

      // It is delivered, so no further paint is owed.
      final last = paints;
      scene.binding.pump();
      expect(paints, last);
    });

    for (final stays in [true, false]) {
      test('and adds a field where the datum stood, the copy is right after '
          'the next frame, which moves the datum back and '
          '${stays ? 'keeps' : 'removes'} the field', () {
        final scene = mount();
        final element = scene.elementWhere((c) => c is Node && c.name == 'top');
        between = () {
          between = null;
          isMoved = true;
          extra = 1;
          element.update(top());
        };
        x = 2;
        scene.pump();
        expect(between, isNull);
        // The paint was told of the field, where the render step had it.
        expect(describe(painter.current), describeRendered(root));

        isMoved = false;
        if (!stays) extra = null;
        scene.pump();
        expect(
          describeRendered(root),
          '"top"{"A"{"g"{"x"=2}${stays ? ',"y"=1' : ''}},"B"{}}',
        );
        expect(describe(painter.current), describeRendered(root));
      });
    }
  });

  group('take', () {
    test('merges frames: what came and went is not in it, and a value is in it '
        'once with its first and its last', () {
      var value = 1;
      var hasExtra = false;
      final scene = show(
        painter,
        () => Node(
          'n',
          children: [Field('a', value), if (hasExtra) const Field('x', 0)],
        ),
      );
      painter.take();

      hasExtra = true;
      value = 2;
      scene.pump();
      hasExtra = false;
      value = 3;
      scene.pump();
      expect(lines(painter.take()), ['/n: 1 to 3']);

      value = 4;
      scene.pump();
      value = 3;
      scene.pump();
      final changes = painter.take();
      expect(changes.isEmpty, isTrue);
      expect(changes.entries, isEmpty);
    });

    test('has a value change for 1 replaced by 1.0, and none for one NaN '
        'replaced by another', () {
      Object value = 1;
      var hasExtra = false;
      final scene = show(
        painter,
        () => Node(
          'n',
          children: [
            Field('a', value),
            Field('nan', hasExtra ? -double.nan : double.nan),
            if (hasExtra) const Field('b', 0),
          ],
        ),
      );
      painter.take();
      value = 1.0;
      scene.pump();
      expect(lines(painter.take()), ['/n: 1 to 1.0']);
      hasExtra = true;
      scene.pump();
      expect(lines(painter.take()), ['/n: insert "b"=0 at 2']);
    });

    test('has no value change for a NaN that became another by way of a '
        'number', () {
      Object value = double.nan;
      final scene = show(painter, () => Field('a', value));
      painter.take();
      final before = painter.current;
      value = 1;
      scene.pump();
      value = -double.nan;
      scene.pump();
      expect(painter.current, isNot(same(before)));
      expect(painter.take().isEmpty, isTrue);
    });

    test('has no value change for a string that was replaced and came back as '
        'another object', () {
      String text() => String.fromCharCodes([120, 121]);
      var value = text();
      expect(value, isNot(same(text())));
      final scene = show(painter, () => Field('a', value));
      painter.take();
      final before = painter.current;
      value = 'other';
      scene.pump();
      value = text();
      scene.pump();
      expect(painter.current, isNot(same(before)));
      expect(painter.take().isEmpty, isTrue);
    });

    test('has a removal and an insertion with two ids for a field that is '
        'mounted again with the same content', () {
      var key = 1;
      final scene = show(
        painter,
        () => Node('n', children: [Field('a', 1, key: ValueKey(key))]),
      );
      painter.take();
      key = 2;
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), [
        '/n: remove "a"=1 at 0',
        '/n: insert "a"=1 at 0',
      ]);
      expect(changes.entries.first.id, isNot(changes.entries.last.id));
    });

    test('has the removals, moves and insertions of a list, then what changed '
        'in the items it kept', () {
      var steps = [
        ('fetch', 'done'),
        ('build', 'running'),
        ('test', 'waiting'),
      ];
      final scene = show(
        painter,
        () => Node(
          'station',
          children: [
            Sequence(
              'steps',
              children: [
                for (final (name, status) in steps)
                  Node(
                    'step',
                    key: ValueKey(name),
                    children: [Field('name', name), Field('status', status)],
                  ),
              ],
            ),
          ],
        ),
      );
      painter.take();
      final before = painter.current;
      steps = [('test', 'waiting'), ('build', 'done'), ('deploy', 'waiting')];
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), [
        '/station/steps: remove "step"{"name"="fetch","status"="done"} at 0',
        '/station/steps: move 1 to 0',
        '/station/steps: insert "step"{"name"="deploy","status"="waiting"} at 2',
        '/station/steps/1: "running" to "done"',
      ]);
      final list = find(before, 'steps') as SequenceSnapshot;
      final [_, build, test] = list.children;
      expect(changes.entries[1].id, test.id);
      expect(
        [for (final entry in changes.entries) entry.parentId],
        [list.id, list.id, list.id, build.id],
      );
    });

    test('has renames after an insertion, each with the datum as it was, and '
        'then the values, for unkeyed fields that shift', () {
      var fields = [('a', 1), ('b', 2)];
      final scene = show(
        painter,
        () => Node(
          'top',
          children: [for (final (name, value) in fields) Field(name, value)],
        ),
      );
      painter.take();
      fields = [('n', 0), ('a', 1), ('b', 2)];
      scene.pump();
      expect(lines(painter.take()), [
        '/top: insert "b"=2 at 2',
        '/top: rename a to n, was "a"=1',
        '/top: rename b to a, was "b"=2',
        '/top: 1 to 0',
        '/top: 2 to 1',
      ]);
    });

    test('has the renames, and then what changed in each child, in the order '
        'the children have now, a group before a field too', () {
      var isChanged = false;
      final scene = show(painter, () {
        final value = isChanged ? 1 : 0;
        final suffix = isChanged ? '1' : '';
        final field = Field('b$suffix', value, key: const ValueKey('b'));
        final group = Node(
          'a$suffix',
          key: const ValueKey('a'),
          children: [Field('in', value)],
        );
        return Node('n', children: isChanged ? [group, field] : [field, group]);
      });
      painter.take();
      isChanged = true;
      scene.pump();
      expect(lines(painter.take()), [
        '/n: move 1 to 0',
        '/n: rename a to a1, was "a"{"in"=0}',
        '/n: rename b to b1, was "b"=0',
        '/n/a1: 0 to 1',
        '/n: 0 to 1',
      ]);
    });

    test('has one rename for a top datum that is renamed', () {
      var name = 'a';
      final scene = show(
        painter,
        () => Node(name, children: const [Field('f', 0)]),
      );
      painter.take();
      name = 'b';
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), [': rename a to b, was "a"{"f"=0}']);
      expect(changes.entries.single.parentId, isNull);
      expect(changes.entries.single.id, painter.current!.id);
    });

    test('has a removal and an insertion for a top datum that is wrapped, '
        'which has one id in both', () {
      final key = GlobalKey();
      var isWrapped = false;
      final scene = show(painter, () {
        final datum = Node('d', key: key, children: const [Field('f', 0)]);
        return isWrapped ? Node('w', children: [datum]) : datum;
      });
      painter.take();
      isWrapped = true;
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), [
        ': remove "d"{"f"=0} at 0',
        ': insert "w"{"d"{"f"=0}} at 0',
      ]);
      final removed = changes.entries.first as DataRemoved;
      final inserted = changes.entries.last as DataInserted;
      expect(find(inserted.datum, 'd').id, same(removed.id));
    });

    test('has a datum that moves into a new parent inside the insertion of '
        'that parent, under its old id', () {
      final key = GlobalKey();
      var isMoved = false;
      final scene = show(painter, () {
        final datum = Field('d', 1, key: key);
        return Node(
          'top',
          children: [
            Node('old', children: [if (!isMoved) datum]),
            if (isMoved) Node('new', children: [datum]),
          ],
        );
      });
      painter.take();
      isMoved = true;
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), [
        '/top: insert "new"{"d"=1} at 1',
        '/top/old: remove "d"=1 at 0',
      ]);
      final inserted = changes.entries.first as DataInserted;
      expect(find(inserted.datum, 'd').id, same(changes.entries.last.id));
    });

    for (final (name, pointer) in [('a/b~c', '/a~1b~0c'), ('', '/')]) {
      test('has the parent pointer $pointer beneath a group named "$name"', () {
        var value = 1;
        final scene = show(
          painter,
          () => Node(name, children: [Field('f', value)]),
        );
        painter.take();
        value = 2;
        scene.pump();
        final changes = painter.take();
        expect(lines(changes), ['$pointer: 1 to 2']);
        expect(follow(changes.after, pointer), same(changes.after));
      });
    }

    test('has the pointer and the id of the list for a field in it, which is '
        'found there by its id', () {
      var value = 1;
      final scene = show(
        painter,
        () => Node(
          'n',
          children: [
            Sequence('s', children: [const Field('f', 0), Field('f', value)]),
          ],
        ),
      );
      painter.take();
      value = 2;
      scene.pump();
      final changes = painter.take();
      expect(lines(changes), ['/n/s: 1 to 2']);
      final entry = changes.entries.single;
      final list = find(changes.after, 's') as SequenceSnapshot;
      expect(entry.parentId, list.id);
      expect(list.children.indexWhere((field) => field.id == entry.id), 1);
    });

    test('is not affected by readers that keep a snapshot and compare it '
        'themselves', () {
      var value = 1;
      final scene = show(painter, () => Field('a', value));
      painter.take();
      final first = painter.current;
      value = 2;
      scene.pump();
      final second = painter.current;
      value = 3;
      scene.pump();
      expect(lines(DocumentChanges.between(first, painter.current)), [
        ': 1 to 3',
      ]);
      expect(lines(DocumentChanges.between(second, painter.current)), [
        ': 2 to 3',
      ]);
      expect(lines(painter.take()), [': 1 to 3']);
      expect(DocumentChanges.between(null, null).isEmpty, isTrue);
    });
  });
}
