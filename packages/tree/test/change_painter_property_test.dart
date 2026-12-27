// Proves with random histories that the copy a ChangePainter keeps is the
// document, and that the changes between two copies are all there is.
import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/document_scene.dart';

/// How a [Datum] is told from its siblings when the tree is built again.
enum Keyed { byGlobalKey, byValueKey, not }

/// One datum of the tree a test describes and changes.
class Datum {
  Datum(this.kind, this.name, this.value, this.keyed);

  /// 0 for a group, 1 for a list and 2 for a field.
  final int kind;
  String name;
  Object? value;
  final Keyed keyed;
  final List<Datum> children = [];

  late final Key? _key = switch (keyed) {
    Keyed.byGlobalKey => GlobalKey(),
    Keyed.byValueKey => ValueKey(this),
    Keyed.not => null,
  };

  bool get isGlobal => keyed == Keyed.byGlobalKey;
  bool get isField => kind == 2;

  /// This datum and all beneath it.
  Iterable<Datum> get all sync* {
    yield this;
    for (final child in children) {
      yield* child.all;
    }
  }

  /// The component that shows this datum. A build throws beneath [bomb].
  Component build(Datum? bomb) {
    final inner = [
      for (final child in children) child.build(bomb),
      if (identical(this, bomb)) const Bomb(),
    ];
    return switch (kind) {
      0 => Node(name, key: _key, children: inner),
      1 => Sequence(name, key: _key, children: inner),
      _ => Field(name, value, key: _key),
    };
  }

  /// What a document shows for this datum. A stand-in for the build that throws
  /// beneath [bomb] is the last child there.
  String describe(Datum? bomb) {
    final inner = [
      for (final child in children) child.describe(bomb),
      if (identical(this, bomb)) _standIn,
    ].join(',');
    return switch (kind) {
      0 => '"$name"{$inner}',
      1 => '"$name"[$inner]',
      _ => '"$name"=${written(value)}',
    };
  }
}

/// What is compared in place of an error node, whose number and whose element
/// the test does not know.
const _standIn = '<stand-in>';

final _errorNode = RegExp(
  r'"error-\d+"\{"message"="Bad state: build",'
  r'"context"="building Bomb#\d+"\}',
);

const _names = ['', 'a', 'b', 'a/b', '~', '~1', '0', '/'];
const _values = <Object?>[
  null, true, 0, 1, 1.0, 0.0, -0.0, 2.5, double.nan, 'x', '', '1', //
];

/// Thrown by a painter, on demand.
class PaintError extends Error {}

/// One document with its painter, and what the test knows of it.
class Canvas {
  Canvas(this.history, this.counts) {
    wrapper
      ..before = _before
      ..after = _after;
  }

  final History history;
  final Map<String, int> counts;

  final ChangePainter painter = ChangePainter();
  late final WrappingPainter wrapper = WrappingPainter(painter);

  /// The top datum, or null for a document that shows nothing.
  Datum? top;

  /// Every document the painter held, once each.
  final List<DataSnapshot?> held = [null];

  bool throwsBefore = false;
  bool throwsAfter = false;

  /// Whether a paint threw and none has returned since.
  bool isBehind = false;

  /// What the painter held before the paint that is running.
  DataSnapshot? _last;
  bool _isInPaint = false;

  final Map<RenderData, Object> _ids = Map.identity();
  final Set<Object> _given = {};

  void _before(DataPaintingContext context) {
    _last = painter.current;
    if (throwsBefore) {
      isBehind = true;
      throw PaintError();
    }
    _isInPaint = true;
  }

  void _after(DataPaintingContext context) {
    _isInPaint = false;
    isBehind = false;
    final reason = history.reason;
    expect(
      describe(painter.current),
      describeRendered(context.root),
      reason: reason,
    );
    if (context.root case final root?) _checkIds(root, painter.current!);
    if (!identical(held.last, painter.current)) held.add(painter.current);
    history.count(context.isWhole ? 'whole paint' : 'paint of what changed');
    if (context.root == null) history.count('paint of nothing');
    if (throwsAfter) {
      isBehind = true;
      throw PaintError();
    }
  }

  /// Expects what a paint that threw inside the painter left.
  void checkFailedPaint() {
    if (!_isInPaint) return;
    _isInPaint = false;
    isBehind = true;
    expect(painter.current, same(_last), reason: history.reason);
    history.count('throw inside the painter');
  }

  void _checkIds(RenderData datum, DataSnapshot copy) {
    final id = _ids[datum];
    if (id == null) {
      expect(_given.add(copy.id), isTrue, reason: history.reason);
      _ids[datum] = copy.id;
    } else {
      expect(copy.id, same(id), reason: history.reason);
    }
    final children = childrenOf(copy);
    for (final (i, child) in datum.children.indexed) {
      _checkIds(child as RenderData, children[i]);
    }
  }
}

/// A random history of two documents on one binding, and of what stands
/// outside both.
class History {
  History(this.seed, this.counts) : random = Random(seed) {
    for (final canvas in canvases) {
      canvas.top = _grown(0, kinds: 2);
    }
    _repairNames();
  }

  final int seed;
  final Random random;
  final Map<String, int> counts;
  int frame = 0;

  late final List<Canvas> canvases = [
    Canvas(this, counts),
    Canvas(this, counts),
  ];

  /// Subtrees under a global key that are in no document.
  final List<Datum> outside = [];

  /// The subtree outside that each datum was moved back in from, and the
  /// frame in which it was.
  final Map<Datum, (Datum, int)> lent = Map.identity();

  /// Where a build throws in this frame: a datum, or this history for a
  /// place beside the documents.
  Object? bomb;

  String get reason => 'seed $seed, frame $frame';

  void count(String what) => counts[what] = (counts[what] ?? 0) + 1;

  bool chance(int percent) => random.nextInt(100) < percent;

  T? pick<T>(Iterable<T> items) {
    final list = items.toList();
    return list.isEmpty ? null : list[random.nextInt(list.length)];
  }

  Object? _value() => _values[random.nextInt(_values.length)];

  Datum _grown(int depth, {int kinds = 3}) {
    final kind = depth >= 3 ? 2 : random.nextInt(kinds);
    final datum = Datum(
      kind,
      pick(_names)!,
      kind == 2 ? _value() : null,
      Keyed.values[random.nextInt(3)],
    );
    if (kind < 2) {
      for (var i = random.nextInt(4); i > 0; i--) {
        datum.children.add(_grown(depth + 1));
      }
    }
    return datum;
  }

  Iterable<Datum> get _shown => [
    for (final canvas in canvases) ...?canvas.top?.all,
  ];

  Iterable<Datum> get _containers => _shown.where((datum) => !datum.isField);

  Datum? _parentOf(Datum datum) {
    for (final top in [
      for (final canvas in canvases) ?canvas.top,
      ...outside,
    ]) {
      for (final parent in top.all) {
        if (parent.children.contains(datum)) return parent;
      }
    }
    return null;
  }

  Canvas _canvasOf(Datum datum) =>
      canvases.firstWhere((canvas) => canvas.top?.all.contains(datum) ?? false);

  void _insert(Datum parent, Datum datum) =>
      parent.children.insert(random.nextInt(parent.children.length + 1), datum);

  /// Makes the names in each group unique, except where [allowed].
  void _repairNames({Datum? allowed}) {
    for (final group in [..._shown, for (final top in outside) ...top.all]) {
      if (group.kind != 0 || identical(group, allowed)) continue;
      final taken = <String>{};
      for (final child in group.children) {
        while (!taken.add(child.name)) {
          child.name = '${child.name}+';
        }
      }
    }
  }

  /// Makes one random change, or none when there is nothing to make it to.
  void change() {
    switch (random.nextInt(15)) {
      case 0 || 1:
        final field = pick(_shown.where((datum) => datum.isField));
        if (field == null) return;
        field.value = _value();
        count('value');
      case 2:
        final datum = pick(_shown);
        if (datum == null) return;
        datum.name = pick(_names)!;
        count('name');
      case 3:
        // Two siblings exchange their names.
        final group = pick(_containers.where((d) => d.children.length > 1));
        if (group == null) return;
        final [first, ..., last] = group.children;
        final name = first.name;
        first.name = last.name;
        last.name = name;
        count('exchange of names');
      case 4:
        final parent = pick(_containers.where((d) => d.children.length > 1));
        if (parent == null) return;
        parent.children.shuffle(random);
        count('reorder');
      case 5 || 6:
        final parent = pick(_containers);
        if (parent == null) return;
        _insert(parent, _grown(2));
        count('insertion');
      case 7:
        final datum = pick(_shown.where((d) => _parentOf(d) != null));
        if (datum == null) return;
        _parentOf(datum)!.children.remove(datum);
        count('removal');
      case 8 || 9:
        final datum = pick(_shown.where((d) => d.isGlobal));
        final from = datum == null ? null : _parentOf(datum);
        if (datum == null || from == null) return;
        final within = datum.all.toSet();
        final to = pick(_containers.where((d) => !within.contains(d)));
        if (to == null) return;
        final isSameDocument = identical(_canvasOf(from), _canvasOf(to));
        from.children.remove(datum);
        _insert(to, datum);
        if (datum.isField && chance(50)) datum.value = _value();
        count(
          !isSameDocument
              ? 'move between documents'
              : identical(from, to)
              ? 'move within a parent'
              : 'move between parents',
        );
      case 10:
        // Leaves every document, with everything beneath it.
        final datum = pick(
          _shown.where(
            (d) => d.isGlobal && _parentOf(d) != null && d.children.isNotEmpty,
          ),
        );
        if (datum == null || outside.length > 2) return;
        _parentOf(datum)!.children.remove(datum);
        outside.add(datum);
        count('leave every document');
      case 11:
        // A part of what stands outside is moved back in, and changes.
        final subtree = pick(outside);
        final to = pick(_containers);
        final datum = subtree == null
            ? null
            : pick(subtree.all.skip(1).where((d) => d.isGlobal));
        if (datum == null || to == null) return;
        _parentOf(datum)!.children.remove(datum);
        _insert(to, datum);
        for (final part in datum.all) {
          if (part.isField) part.value = _value();
        }
        lent[datum] = (subtree!, frame);
        count('part moved back in and changed');
      case 12:
        // The subtree returns, often with what was moved out of it.
        final subtree = pick(outside);
        final to = pick(_containers);
        if (subtree == null || to == null) return;
        outside.remove(subtree);
        _insert(to, subtree);
        count('return');
        for (final MapEntry(key: datum, value: (from, since))
            in lent.entries.toList()) {
          if (!identical(from, subtree)) continue;
          lent.remove(datum);
          final parent = _parentOf(datum);
          if (parent == null || !_shown.contains(datum)) continue;
          if (datum.all.contains(subtree) || chance(20)) continue;
          parent.children.remove(datum);
          subtree.children.add(datum);
          if (since < frame) count('return with the part that had left');
        }
      case 13:
        final canvas = pick(canvases)!;
        final top = canvas.top;
        if (top == null) {
          canvas.top = _grown(0, kinds: 2);
        } else if (chance(25)) {
          canvas.top = null;
          count('emptied document');
        } else {
          final only = pick(top.children.where((d) => d.isGlobal));
          if (only != null && chance(50)) {
            canvas.top = only;
            count('unwrap');
          } else if (top.isGlobal) {
            canvas.top = Datum(0, pick(_names)!, null, Keyed.byGlobalKey)
              ..children.add(top);
            count('wrap');
          }
        }
      default:
        break;
    }
  }

  Component build() {
    final bomb = this.bomb;
    return Group([
      for (final (i, canvas) in canvases.indexed) ...[
        Document(
          painter: canvas.wrapper,
          key: ValueKey(i),
          child: Group([?canvas.top?.build(bomb is Datum ? bomb : null)]),
        ),
        if (i == 0 && identical(bomb, this)) const Bomb(key: ValueKey('bomb')),
      ],
      Group([
        for (final top in outside) top.build(null),
      ], key: const ValueKey('outside')),
    ]);
  }

  /// Runs the history. Every paint checks itself: see [Canvas].
  void run({required int frames}) {
    final scene = Scene(build);
    for (frame = 1; frame <= frames; frame++) {
      for (var i = random.nextInt(4); i >= 0; i--) {
        change();
      }
      // A group whose two children of one name have the painter throw part
      // way, with what comes before it copied.
      Datum? twice;
      if (chance(10)) {
        twice = pick(_shown.where((d) => d.kind == 0 && d.children.length > 1));
      }
      _repairNames(allowed: twice);
      if (twice != null) twice.children.last.name = twice.children.first.name;
      bomb = chance(10) ? (chance(50) ? this : pick(_containers)) : null;
      for (final canvas in canvases) {
        canvas
          ..throwsBefore = chance(5)
          ..throwsAfter = chance(5);
      }

      scene.pump();
      // Either painter may have thrown, and one build. Both documents are
      // painted all the same.
      for (final report in scene.owner.takeErrors()) {
        final error = report.exception;
        if (error is StateError && error.message == 'build') {
          count('throw in a build');
        } else if (error is PaintError) {
          count('throw around the painter');
        } else if (error is! StateError ||
            !error.message.contains('has two children named')) {
          fail('$reason: $report');
        }
      }
      for (final canvas in canvases) {
        canvas.checkFailedPaint();
        // What a paint was not made for is not in the copy either.
        if (canvas.isBehind) continue;
        final bomb = this.bomb;
        expect(
          describe(canvas.painter.current).replaceAll(_errorNode, _standIn),
          canvas.top?.describe(bomb is Datum ? bomb : null) ?? 'nothing',
          reason: reason,
        );
      }
    }
    scene.binding.dispose();
  }
}

/// A copy of a document that entries are applied to. The document itself is
/// the one with no id.
class Mutable {
  Mutable(this.id, this.kind, this.name, this.value, this.children);

  Mutable.of(DataSnapshot datum)
    : this(
        datum.id,
        datum.runtimeType,
        datum.name,
        datum is FieldSnapshot ? datum.value : null,
        [for (final child in childrenOf(datum)) Mutable.of(child)],
      );

  Mutable.document(DataSnapshot? top)
    : this(null, null, '', null, [if (top != null) Mutable.of(top)]);

  final Object? id;
  final Type? kind;
  String name;
  Object? value;
  final List<Mutable> children;

  Iterable<Mutable> get all sync* {
    yield this;
    for (final child in children) {
      yield* child.all;
    }
  }

  void apply(DataChange entry, String reason) {
    // Exactly one, though a datum can stand in two places part way.
    final siblings = all
        .singleWhere((datum) => datum.id == entry.parentId)
        .children;
    Mutable child() => siblings.singleWhere((datum) => datum.id == entry.id);
    void expectAt(int index) =>
        expect(siblings.indexOf(child()), index, reason: reason);
    switch (entry) {
      case DataInserted(:final index, :final datum):
        expect(datum.id, entry.id, reason: reason);
        siblings.insert(index, Mutable.of(datum));
      case DataRemoved(:final index, :final datum):
        expect(datum.id, entry.id, reason: reason);
        expectAt(index);
        siblings.remove(child());
      case DataMoved(:final from, :final to):
        expectAt(from);
        final datum = child();
        siblings
          ..remove(datum)
          ..insert(to, datum);
      case DataRenamed(:final previousName, :final name, :final datum):
        expect(datum.id, entry.id, reason: reason);
        expect(datum.name, previousName, reason: reason);
        expect(child().name, previousName, reason: reason);
        child().name = name;
      case DataValueChanged(:final previousValue, :final value):
        expect(written(child().value), written(previousValue), reason: reason);
        child().value = value;
    }
  }

  void expectSame(Mutable other, String reason) {
    expect(
      (id, kind, name, written(value), children.length),
      (
        other.id,
        other.kind,
        other.name,
        written(other.value),
        other.children.length,
      ),
      reason: reason,
    );
    for (final (i, child) in children.indexed) {
      child.expectSame(other.children[i], reason);
    }
  }
}

/// Applies what differs between [before] and [after] to a copy of [before],
/// and expects [after].
void replay(
  DataSnapshot? before,
  DataSnapshot? after,
  String reason,
  Map<Type, int> counts,
) {
  final changes = DocumentChanges.between(before, after);
  final document = Mutable.document(before);
  for (final entry in changes.entries) {
    counts[entry.runtimeType] = (counts[entry.runtimeType] ?? 0) + 1;
    expect(
      follow(after, entry.parentPointer)?.id,
      entry.parentId,
      reason: '$reason: ${entry.parentPointer}',
    );
    document.apply(entry, reason);
  }
  document.expectSame(Mutable.document(after), reason);
  if (changes.isEmpty) expect(describe(before), describe(after));
}

void main() {
  test('in random histories of two documents the copy is the render tree after '
      'every paint, and the entries between any two copies turn the one into '
      'the other', () {
    final counts = <String, int>{};
    final entries = <Type, int>{};
    for (var seed = 0; seed < 2000; seed++) {
      final history = History(seed, counts)..run(frames: 12);
      for (final canvas in history.canvases) {
        // What a reader that asks after every paint gets, and then pairs of
        // any two documents, in both directions.
        final held = canvas.held;
        for (var i = 1; i < held.length; i++) {
          replay(held[i - 1], held[i], 'seed $seed, step $i', entries);
        }
        for (var i = 0; i < 4; i++) {
          final a = history.random.nextInt(held.length);
          final b = history.random.nextInt(held.length);
          replay(held[a], held[b], 'seed $seed, $a to $b', entries);
          replay(held[b], held[a], 'seed $seed, $b to $a', entries);
        }
      }
    }
    for (final what in [
      'value',
      'name',
      'exchange of names',
      'reorder',
      'insertion',
      'removal',
      'move within a parent',
      'move between parents',
      'move between documents',
      'leave every document',
      'part moved back in and changed',
      'return',
      'return with the part that had left',
      'wrap',
      'unwrap',
      'emptied document',
      'throw in a build',
      'throw around the painter',
      'throw inside the painter',
      'whole paint',
      'paint of what changed',
      'paint of nothing',
    ]) {
      expect(counts[what] ?? 0, greaterThan(0), reason: what);
    }
    for (final type in [
      DataInserted,
      DataRemoved,
      DataMoved,
      DataRenamed,
      DataValueChanged,
    ]) {
      expect(entries[type] ?? 0, greaterThan(0), reason: '$type');
    }
  });

  test('a changed field that the painter of an earlier document moves to '
      'another parent is an earlier one for that paint, and right after the '
      'next', () {
    final key = GlobalKey();
    var value = 1;
    void Function()? between;
    var isMoved = false;
    Component top() {
      final field = Field('f', value, key: key);
      return Node(
        'top',
        children: [
          Node('from', children: [if (!isMoved) field]),
          Node('to', children: [if (isMoved) field]),
        ],
      );
    }

    final painter = ChangePainter();
    late RenderData root;
    final reader = WrappingPainter(
      painter,
      after: (context) => root = context.root!,
    );
    final first = WrappingPainter(
      ChangePainter(),
      before: (_) => between?.call(),
    );
    final scene = Scene(
      () => Group([
        Document(painter: first, child: Field('first', value)),
        Document(painter: reader, child: top()),
      ]),
    );
    painter.take();
    final element = scene.elementWhere((c) => c is Node && c.name == 'top');
    between = () {
      between = null;
      isMoved = true;
      element.update(top());
    };

    value = 2;
    scene.pump();
    expect(between, isNull);
    expect(describe(painter.current), '"top"{"from"{"f"=1},"to"{}}');
    expect(painter.take().isEmpty, isTrue);

    scene.binding.pump();
    expect(describeRendered(root), '"top"{"from"{},"to"{"f"=2}}');
    expect(describe(painter.current), describeRendered(root));
    final [removed, inserted] = painter.take().entries;
    expect(removed, isA<DataRemoved>());
    expect(removed.parentPointer, '/top/from');
    expect((inserted as DataInserted).parentPointer, '/top/to');
    expect(describe(inserted.datum), '"f"=2');
    expect(inserted.id, same(removed.id));
  });
}
