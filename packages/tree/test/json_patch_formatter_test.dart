// Proves that a JSON Patch turns the document before into the document after,
// and pins what each change is written as.
import 'dart:convert';
import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/document_scene.dart';

const _formatter = JsonPatchFormatter();

/// [value] as a reader in another process gets it.
Object? sent(Object? value) => jsonDecode(jsonEncode(value));

/// [value] as JSON text with the keys of every object sorted, which tells 1
/// from 1.0.
String canonical(Object? value) {
  Object? sorted(Object? value) => switch (value) {
    final Map<String, Object?> map => {
      for (final key in map.keys.toList()..sort()) key: sorted(map[key]),
    },
    final List<Object?> list => list.map(sorted).toList(),
    _ => value,
  };
  return jsonEncode(sorted(value));
}

/// Applies [patch] to [document], both as decoded, and fails the test for
/// whatever a strict reader would refuse.
void apply(Object? document, List<Object?> patch, String reason) {
  Never refuse(String why) => fail('$reason: $why\nin ${jsonEncode(patch)}');

  List<String> tokensOf(Object? path) {
    if (path is! String || !path.startsWith('/')) refuse('no path: $path');
    return [
      for (final token in path.split('/').skip(1))
        token.replaceAll('~1', '/').replaceAll('~0', '~'),
    ];
  }

  int indexOf(String token, int limit) {
    if (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(token)) {
      refuse('no index: $token');
    }
    final index = int.parse(token);
    if (index >= limit) refuse('index $index is past the end');
    return index;
  }

  Object? read(Object? parent, String token) => switch (parent) {
    final Map<String, Object?> map =>
      map.containsKey(token) ? map[token] : refuse('no member "$token"'),
    final List<Object?> list => list[indexOf(token, list.length)],
    _ => refuse('a scalar has no "$token"'),
  };

  (Object?, String) find(Object? path) {
    final tokens = tokensOf(path);
    var parent = document;
    for (final token in tokens.take(tokens.length - 1)) {
      parent = read(parent, token);
    }
    return (parent, tokens.last);
  }

  void add(Object? path, Object? value) {
    final (parent, token) = find(path);
    switch (parent) {
      case final Map<String, Object?> map:
        if (map.containsKey(token)) refuse('"$token" is there already');
        map[token] = value;
      case final List<Object?> list:
        list.insert(indexOf(token, list.length + 1), value);
      default:
        refuse('a scalar has no "$token"');
    }
  }

  Object? remove(Object? path) {
    final (parent, token) = find(path);
    final value = read(parent, token);
    if (parent is List<Object?>) {
      parent.removeAt(int.parse(token));
    } else {
      (parent! as Map<String, Object?>).remove(token);
    }
    return value;
  }

  void replace(Object? path, Object? value) {
    final (parent, token) = find(path);
    read(parent, token);
    if (parent is List<Object?>) {
      parent[int.parse(token)] = value;
    } else {
      (parent! as Map<String, Object?>)[token] = value;
    }
  }

  for (final operation in patch.cast<Map<String, Object?>>()) {
    void expectKeys(List<String> keys) =>
        expect(operation.keys, keys, reason: reason);
    final path = operation['path'];
    switch (operation['op']) {
      case 'add':
        expectKeys(['op', 'path', 'value']);
        add(path, operation['value']);
      case 'remove':
        expectKeys(['op', 'path']);
        remove(path);
      case 'replace':
        expectKeys(['op', 'path', 'value']);
        replace(path, operation['value']);
      case 'move':
        expectKeys(['op', 'from', 'path']);
        add(path, remove(operation['from']));
      case final op:
        refuse('no operation: $op');
    }
  }
}

/// Expects that the patch of [changes] turns the one document into the other,
/// and returns it.
List<Map<String, Object?>> prove(
  DocumentChanges changes, [
  String reason = 'the patch',
]) {
  final patch = _formatter.encode(changes);
  final document = sent(_formatter.document(changes.before));
  apply(document, sent(patch)! as List<Object?>, reason);
  expect(
    canonical(document),
    canonical(sent(_formatter.document(changes.after))),
    reason: '$reason: ${jsonEncode(patch)}',
  );
  return patch;
}

/// One document that a test changes.
class Fixture {
  Fixture(Component? Function() child) {
    scene = Scene(() => Document(painter: painter, child: Group([?child()])));
  }

  final ChangePainter painter = ChangePainter();
  late final Scene scene;

  /// Forgets what was painted so far, runs a frame and returns its changes.
  DocumentChanges next() {
    painter.take();
    scene.pump();
    return painter.take();
  }
}

/// The patch from the document [before] to the document [after], in one tree
/// that is updated. Proves it too.
List<Map<String, Object?>> patchOf(Component? before, Component? after) =>
    prove(changesOf(before, after));

DocumentChanges changesOf(Component? before, Component? after) {
  var shown = before;
  final fixture = Fixture(() => shown);
  shown = after;
  return fixture.next();
}

Map<String, Object?> adds(String path, Object? value) => {
  'op': 'add',
  'path': path,
  'value': value,
};
Map<String, Object?> removes(String path) => {'op': 'remove', 'path': path};
Map<String, Object?> replaces(String path, Object? value) => {
  'op': 'replace',
  'path': path,
  'value': value,
};
Map<String, Object?> moves(String from, String path) => {
  'op': 'move',
  'from': from,
  'path': path,
};

/// Expects [patch] to be [expected], as text: that tells 1 from 1.0 and holds
/// the order of the keys.
void expectPatch(
  List<Map<String, Object?>> patch,
  List<Map<String, Object?>> expected,
) => expect(patch.map(jsonEncode), expected.map(jsonEncode));

Component keyed(String id, String name, Object? value) =>
    Field(name, value, key: ValueKey(id));

/// One datum of a random tree.
class Datum {
  Datum(this.kind, this.name, this.value, {required this.isGlobal});

  /// 0 for a group, 1 for a list and 2 for a field.
  final int kind;
  String name;
  Object? value;
  final bool isGlobal;
  final List<Datum> children = [];
  late final Key _key = isGlobal ? GlobalKey() : ValueKey(this);

  Iterable<Datum> get all sync* {
    yield this;
    for (final child in children) {
      yield* child.all;
    }
  }

  Component build() {
    final inner = [for (final child in children) child.build()];
    return switch (kind) {
      0 => Node(name, key: _key, children: inner),
      1 => Sequence(name, key: _key, children: inner),
      _ => Field(name, value, key: _key),
    };
  }
}

const _names = [
  '', '/', '~', '~0', '~1', '0', '1', '10', 'a', 'a/b', 'm~n', '-', //
];
const _values = <Object?>[
  null, true, false, 0, 1, 1.0, 0.0, -0.0, 2.5, 'x', '', '1', //
];

/// A random tree and random changes to it.
class RandomTree {
  RandomTree(this.random, this.counts) {
    if (!chance(20)) top = _grown(0);
    _repairNames();
  }

  final Random random;
  final Map<String, int> counts;
  Datum? top;

  void count(String what) => counts[what] = (counts[what] ?? 0) + 1;
  bool chance(int percent) => random.nextInt(100) < percent;
  T? pick<T>(Iterable<T> items) {
    final list = items.toList();
    return list.isEmpty ? null : list[random.nextInt(list.length)];
  }

  Object? _value() => _values[random.nextInt(_values.length)];

  Datum _grown(int depth) {
    // Rarely a field at the top.
    final kind = depth >= 3
        ? 2
        : depth == 0 && !chance(10)
        ? random.nextInt(2)
        : random.nextInt(3);
    final datum = Datum(
      kind,
      pick(_names)!,
      kind == 2 ? _value() : null,
      isGlobal: chance(50),
    );
    if (kind < 2) {
      for (var i = random.nextInt(5); i > 0; i--) {
        datum.children.add(_grown(depth + 1));
      }
    }
    return datum;
  }

  Iterable<Datum> get _all => top?.all ?? const [];
  Iterable<Datum> get _containers => _all.where((datum) => datum.kind < 2);
  Datum? _parentOf(Datum datum) => _containers
      .where((parent) => parent.children.contains(datum))
      .firstOrNull;

  void _insert(Datum parent, Datum datum) =>
      parent.children.insert(random.nextInt(parent.children.length + 1), datum);

  void _repairNames() {
    for (final group in _all.where((datum) => datum.kind == 0)) {
      final taken = <String>{};
      for (final child in group.children) {
        while (!taken.add(child.name)) {
          child.name = '${child.name}+';
        }
      }
    }
  }

  void change() {
    _change();
    _repairNames();
  }

  void _change() {
    if (top == null) {
      top = _grown(0);
      count('filled');
      return;
    }
    final several = _containers.where((datum) => datum.children.length > 1);
    switch (random.nextInt(20)) {
      case <= 4:
        final field = pick(_all.where((datum) => datum.kind == 2));
        if (field == null) return;
        field.value = _value();
        count('value');
      case <= 7:
        pick(_all)!.name = pick(_names)!;
        count('name');
      case 8:
        final parent = pick(several);
        if (parent == null) return;
        final [first, ..., last] = parent.children;
        final name = first.name;
        first.name = last.name;
        last.name = name;
        count('exchange of names');
      case <= 10:
        final parent = pick(several);
        if (parent == null) return;
        parent.children.shuffle(random);
        count('reorder');
      case <= 13:
        final parent = pick(_containers);
        if (parent == null) return;
        _insert(parent, _grown(2));
        count('insertion');
      case <= 15:
        final datum = pick(_all.skip(1));
        if (datum == null) return;
        _parentOf(datum)!.children.remove(datum);
        count('removal');
      case <= 18:
        final datum = pick(_all.skip(1).where((datum) => datum.isGlobal));
        if (datum == null) return;
        final from = _parentOf(datum)!;
        final within = datum.all.toSet();
        final to = pick(
          _containers.where((d) => d != from && !within.contains(d)),
        );
        if (to == null) return;
        from.children.remove(datum);
        _insert(to, datum);
        count('move between parents');
      default:
        top = chance(50) ? null : _grown(0);
        count(top == null ? 'emptied' : 'another top');
    }
  }
}

void main() {
  test('between any two documents of a random history the patch turns the one '
      'into the other', () {
    final counts = <String, int>{};
    void count(String what) => counts[what] = (counts[what] ?? 0) + 1;
    final names = <String>{};

    void check(DocumentChanges changes, String reason) {
      for (final operation in prove(changes, reason)) {
        count('${operation['op']}');
      }
      if (changes.isEmpty) return;
      if (changes.before == null) count('empty before');
      if (changes.after == null) count('empty after');
    }

    for (var seed = 0; seed < 1500; seed++) {
      final random = Random(seed);
      final tree = RandomTree(random, counts);
      final fixture = Fixture(() => tree.top?.build());
      final held = [null, fixture.painter.current];
      check(fixture.painter.take(), 'seed $seed, first');
      var merged = 0;
      for (var frame = 1; frame <= 8; frame++) {
        for (var i = random.nextInt(4); i >= 0; i--) {
          tree.change();
        }
        names.addAll(tree._all.map((datum) => datum.name));
        fixture.scene.pump();
        held.add(fixture.painter.current);
        merged++;
        // A reader that does not ask after every frame.
        if (random.nextBool()) {
          check(fixture.painter.take(), 'seed $seed, frame $frame');
          if (merged > 1) count('frames merged');
          merged = 0;
        }
      }
      for (var i = 0; i < 4; i++) {
        final a = random.nextInt(held.length);
        final b = random.nextInt(held.length);
        check(
          DocumentChanges.between(held[a], held[b]),
          'seed $seed, document $a to $b',
        );
      }
      fixture.scene.binding.dispose();
    }

    for (final what in [
      'value', 'name', 'exchange of names', 'reorder', 'insertion', //
      'removal', 'move between parents', 'filled', 'emptied', 'another top',
      'empty before', 'empty after', 'frames merged',
      'add', 'remove', 'replace', 'move',
    ]) {
      expect(counts[what] ?? 0, greaterThan(100), reason: what);
    }
    expect(names, containsAll(_names));
  });

  group('in a group', () {
    test('a child that joins under the name its sibling gives up is in the '
        'result, and every remove stands before every add', () {
      final patch = patchOf(
        Node('n', children: [keyed('1', 'a', 1), keyed('2', 'gone', 2)]),
        Node('n', children: [keyed('3', 'a', 3), keyed('1', 'b', 1)]),
      );
      // Those that left, the old names, the new names, those that joined.
      expectPatch(patch, [
        removes('/n/gone'),
        removes('/n/a'),
        adds('/n/b', 1),
        adds('/n/a', 3),
      ]);
    });

    test('two children that exchange names are two removes, then two adds', () {
      final patch = patchOf(
        Node('n', children: [keyed('1', 'a', 1), keyed('2', 'b', 2)]),
        Node('n', children: [keyed('1', 'b', 1), keyed('2', 'a', 2)]),
      );
      expectPatch(patch, [
        removes('/n/a'),
        removes('/n/b'),
        adds('/n/b', 1),
        adds('/n/a', 2),
      ]);
    });

    test('a renamed group is added as it was, and what changed inside it '
        'follows under the new name', () {
      Component tree(String name, int value) => Node(
        'n',
        children: [
          Node(
            name,
            key: const ValueKey('kept'),
            children: [Field('x', value), const Field('y', 0)],
          ),
        ],
      );
      expectPatch(patchOf(tree('a', 1), tree('b', 2)), [
        removes('/n/a'),
        adds('/n/b', {'x': 1, 'y': 0}),
        replaces('/n/b/x', 2),
      ]);
    });

    test('a renamed field with a new value is added with the old one, which '
        'is then replaced', () {
      final patch = patchOf(
        Node('n', children: [keyed('1', 'a', 1)]),
        Node('n', children: [keyed('1', 'b', 2)]),
      );
      expectPatch(patch, [
        removes('/n/a'),
        adds('/n/b', 1),
        replaces('/n/b', 2),
      ]);
    });

    test('a new order alone is an empty patch', () {
      final changes = changesOf(
        Node('n', children: [keyed('1', 'a', 1), keyed('2', 'b', 2)]),
        Node('n', children: [keyed('2', 'b', 2), keyed('1', 'a', 1)]),
      );
      expect(changes.isEmpty, isFalse);
      expect(prove(changes), isEmpty);
      final out = StringBuffer();
      _formatter.format(changes, out);
      expect('$out', '[]');
    });

    test('of 10,000 children, all changed, each is found', () {
      Component tree(int value) => Node(
        'n',
        children: [for (var i = 0; i < 10000; i++) Field('$i', value)],
      );
      final patch = patchOf(tree(1), tree(2));
      expect(patch, hasLength(10000));
      expectPatch([patch.last], [replaces('/n/9999', 2)]);
    });
  });

  group('in a list', () {
    Component letters(String ids) => Sequence(
      'l',
      children: [for (final id in ids.split('')) keyed(id, 'item', id)],
    );

    test('a move towards the end is counted after the item is taken out', () {
      expectPatch(patchOf(letters('abc'), letters('bca')), [
        moves('/l/0', '/l/2'),
      ]);
    });

    Component step(String name, String status) => Node(
      'step',
      key: ValueKey(name),
      children: [Field('name', name), Field('status', status)],
    );
    Component station(List<Component> steps) =>
        Node('station', children: [Sequence('steps', children: steps)]);

    test('the operations stand in the order of the entries', () {
      final patch = patchOf(
        station([
          step('fetch', 'done'),
          step('build', 'running'),
          step('lint', 'waiting'),
          step('test', 'waiting'),
        ]),
        station([
          step('test', 'waiting'),
          step('build', 'done'),
          step('lint', 'waiting'),
          step('deploy', 'waiting'),
        ]),
      );
      expectPatch(patch, [
        removes('/station/steps/0'),
        moves('/station/steps/2', '/station/steps/0'),
        adds('/station/steps/3', {'name': 'deploy', 'status': 'waiting'}),
        replaces('/station/steps/1/status', 'done'),
      ]);
    });

    test('the example of the README is what is written', () {
      final patch = patchOf(
        station([
          step('fetch', 'done'),
          step('build', 'running'),
          step('test', 'waiting'),
        ]),
        station([step('test', 'waiting'), step('build', 'done')]),
      );
      expectPatch(patch, [
        removes('/station/steps/0'),
        moves('/station/steps/1', '/station/steps/0'),
        replaces('/station/steps/1/status', 'done'),
      ]);
    });

    test('a new name alone is an empty patch', () {
      final changes = changesOf(
        Sequence('l', children: [keyed('1', 'a', 1)]),
        Sequence('l', children: [keyed('1', 'b', 1)]),
      );
      expect(changes.isEmpty, isFalse);
      expect(prove(changes), isEmpty);
      final out = StringBuffer();
      _formatter.format(changes, out);
      expect('$out', '[]');
    });

    test('a changed field is replaced at the index it has afterwards', () {
      final patch = patchOf(
        Sequence('l', children: [keyed('1', 'i', 1), keyed('2', 'i', 2)]),
        Sequence('l', children: [keyed('3', 'i', 3), keyed('2', 'i', 4)]),
      );
      expectPatch(patch, [
        removes('/l/0'),
        adds('/l/0', 3),
        replaces('/l/1', 4),
      ]);
    });
  });

  test('a path escapes ~ and / in the last token and in those above it', () {
    Component tree(int value) => Node(
      'a/b',
      children: [
        Node(
          'm~n',
          children: [
            Node(
              '~1',
              children: [
                for (final name in ['a/b', 'm~n', '~1']) Field(name, value),
              ],
            ),
          ],
        ),
      ],
    );
    expectPatch(patchOf(tree(1), tree(2)), [
      replaces('/a~1b/m~0n/~01/a~1b', 2),
      replaces('/a~1b/m~0n/~01/m~0n', 2),
      replaces('/a~1b/m~0n/~01/~01', 2),
    ]);
  });

  group('the document', () {
    test('is filled by the first patch, which applies to {}', () {
      final fixture = Fixture(() => const Node('n', children: [Field('a', 1)]));
      final changes = fixture.painter.take();
      expect(_formatter.document(changes.before), isEmpty);
      expectPatch(prove(changes), [
        adds('/n', {'a': 1}),
      ]);
    });

    test('that comes to show nothing is one remove, and is {}', () {
      final patch = patchOf(
        const Node('n', children: [Field('a', 1), Field('b', 2)]),
        null,
      );
      expectPatch(patch, [removes('/n')]);
      expect(jsonEncode(_formatter.document(null)), '{}');
    });

    test('with a renamed top is a remove and an add', () {
      expectPatch(patchOf(const Field('a', 1), const Field('b', 1)), [
        removes('/a'),
        adds('/b', 1),
      ]);
    });

    test('with another top of the same name is a remove, then an add, at one '
        'path', () {
      expectPatch(patchOf(keyed('1', 'a', 1), keyed('2', 'a', 2)), [
        removes('/a'),
        adds('/a', 2),
      ]);
    });

    test('is as JSON what JsonPainter writes', () {
      const tree = Node(
        'top',
        children: [
          Field('z', 'a "b"\n'),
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
          Node('a/~'),
        ],
      );
      final sink = StringBuffer();
      Scene(() => Document(painter: JsonPainter(sink), child: tree));
      final fixture = Fixture(() => tree);
      expect(jsonEncode(_formatter.document(fixture.painter.current)), '$sink');
    });
  });

  test('a field that goes from 1 to 1.0 or to null is a replace with the '
      'value', () {
    expect(
      jsonEncode(patchOf(const Field('a', 1), const Field('a', 1.0))),
      '[{"op":"replace","path":"/a","value":1.0}]',
    );
    expect(
      jsonEncode(patchOf(const Field('a', 1), const Field('a', null))),
      '[{"op":"replace","path":"/a","value":null}]',
    );
  });

  group('refuses', () {
    void expectRefused(DocumentChanges changes, double value) {
      final throwsNamed = throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('"load"'), contains('$value')),
        ),
      );
      expect(() => _formatter.document(changes.after), throwsNamed);
      expect(() => _formatter.encode(changes), throwsNamed);
      final out = StringBuffer();
      expect(() => _formatter.format(changes, out), throwsNamed);
      expect('$out', isEmpty);
    }

    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      Component tree(List<Component> fields) => Node(
        'n',
        children: [
          const Field('first', 0),
          Sequence('l', children: [Node('item', children: fields)]),
        ],
      );
      test('$value in a datum that joined', () {
        expectRefused(changesOf(null, tree([Field('load', value)])), value);
        expectRefused(
          changesOf(tree(const []), tree([Field('load', value)])),
          value,
        );
      });

      test('$value as a new value', () {
        expectRefused(
          changesOf(
            tree(const [Field('load', 1.0)]),
            tree([Field('load', value)]),
          ),
          value,
        );
      });
    }

    test('nothing for a NaN that it does not write', () {
      Component tree(int value) => Node(
        'n',
        children: [const Field('load', double.nan), Field('a', value)],
      );
      final changes = changesOf(tree(1), tree(2));
      expectPatch(_formatter.encode(changes), [replaces('/n/a', 2)]);
      expect(() => _formatter.document(changes.after), throwsStateError);
    });
  });

  test('format writes the operations on one line with no newline at its '
      'end', () {
    final changes = changesOf(
      Node('n', children: [keyed('1', 'a', 'x\ny'), keyed('2', 'b', 1)]),
      Node('n', children: [keyed('1', 'c', 'x\nz'), keyed('3', 'd', 1)]),
    );
    final out = StringBuffer();
    _formatter.format(changes, out);
    expect('$out', jsonEncode(_formatter.encode(changes)));
    expect('$out', isNot(contains('\n')));
    expect('$out', startsWith('[{"op":"remove","path":"/n/b"},'));
  });

  test('encode works after the binding that painted is disposed', () {
    var value = 1;
    final fixture = Fixture(() => Node('n', children: [Field('a', value)]));
    value = 2;
    final changes = fixture.next();
    fixture.scene.binding.dispose();
    expectPatch(prove(changes), [replaces('/n/a', 2)]);
  });
}
