import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:test/test.dart';

/// Applies [operations] in order to a copy of [list], and expects that they
/// come in their order of kinds and that each index holds the item it names.
List<T> replay<T extends Object>(
  List<T> list,
  List<ListOperation<T>> operations, {
  String? reason,
}) {
  final copy = List.of(list);
  var kind = 0;
  for (final operation in operations) {
    final next = switch (operation) {
      ListRemoval<T>() => 0,
      ListMove<T>() => 1,
      ListInsertion<T>() => 2,
    };
    expect(next, greaterThanOrEqualTo(kind), reason: '$reason: order');
    kind = next;
    switch (operation) {
      case ListRemoval(:final item, :final index):
        expect(copy.removeAt(index), item, reason: '$reason: removal');
      case ListMove(:final item, :final from, :final to):
        expect(copy.removeAt(from), item, reason: '$reason: move');
        copy.insert(to, item);
      case ListInsertion(:final item, :final index):
        copy.insert(index, item);
    }
  }
  return copy;
}

/// The length of the longest run of [items] that rises, found by trying every
/// choice of items.
int longestRun(List<int> items) {
  var longest = 0;
  for (var choice = 0; choice < 1 << items.length; choice++) {
    var last = -1;
    var length = 0;
    for (var i = 0; i < items.length && length >= 0; i++) {
      if (choice & (1 << i) == 0) continue;
      length = items[i] > last ? length + 1 : -1;
      last = items[i];
    }
    longest = max(longest, length);
  }
  return longest;
}

String text(ListOperation<Object> operation) => switch (operation) {
  ListRemoval(:final item, :final index) => 'remove $item at $index',
  ListMove(:final item, :final from, :final to) => 'move $item $from to $to',
  ListInsertion(:final item, :final index) => 'insert $item at $index',
};

List<(Object, int?, int?)> rows(List<ItemChange<Object>> items) => [
  for (final change in items)
    (change.item, change.previousIndex, change.currentIndex),
];

void main() {
  test('for random pairs of lists the operations turn the one into the other, '
      'and move as few items as can be', () {
    final random = Random(1);
    var removals = 0;
    var moves = 0;
    var insertions = 0;
    for (var pair = 0; pair < 20000; pair++) {
      // Every tenth pair is of longer lists, whose moves are not counted.
      final isShort = pair % 10 > 0;
      final pool = List.generate(isShort ? 9 : 40, (i) => i);
      List<int> pick() =>
          (List.of(pool)..shuffle(random)).sublist(random.nextInt(pool.length));
      final previous = pick();
      final List<int> current;
      if (random.nextBool()) {
        current = pick();
      } else {
        // A few edits, so that runs that stay are long too.
        current = List.of(previous);
        for (var i = random.nextInt(4); i > 0; i--) {
          if (current.isNotEmpty) {
            final item = current.removeAt(random.nextInt(current.length));
            if (random.nextInt(3) > 0) {
              current.insert(random.nextInt(current.length + 1), item);
            }
          }
          final other = pool[random.nextInt(pool.length)];
          if (!current.contains(other)) {
            current.insert(random.nextInt(current.length + 1), other);
          }
        }
      }
      final reason = 'pair $pair: $previous to $current';

      final changes = IterableChanges.between(previous, current);
      expect(
        replay(previous, changes.operations, reason: reason),
        current,
        reason: reason,
      );

      expect(rows(changes.added), [
        for (final (i, item) in current.indexed)
          if (!previous.contains(item)) (item, null, i),
      ], reason: reason);
      expect(rows(changes.removed), [
        for (final (i, item) in previous.indexed)
          if (!current.contains(item)) (item, i, null),
      ], reason: reason);
      final moved = [for (final change in changes.moved) change.item];
      expect(rows(changes.moved), [
        for (final (i, item) in current.indexed)
          if (moved.contains(item)) (item, previous.indexOf(item), i),
      ], reason: reason);
      expect(
        [
          for (final operation in changes.operations)
            if (operation is ListMove<int>) operation.item,
        ],
        moved,
        reason: reason,
      );
      expect(
        changes.isEmpty,
        changes.operations.isEmpty,
        reason: '$reason: isEmpty',
      );
      if (isShort) {
        final kept = [
          for (final item in current)
            if (previous.contains(item)) previous.indexOf(item),
        ];
        expect(
          moved,
          hasLength(kept.length - longestRun(kept)),
          reason: reason,
        );
      }

      removals += changes.removed.length;
      moves += changes.moved.length;
      insertions += changes.added.length;
    }
    expect(removals, greaterThan(1000));
    expect(moves, greaterThan(1000));
    expect(insertions, greaterThan(1000));
  });

  test('an item that goes to the end is one move, and of two that change '
      'places the second moves to the front', () {
    List<String> operations(List<String> previous, List<String> current) => [
      ...IterableChanges.between(previous, current).operations.map(text),
    ];
    expect(operations(['a', 'b', 'c'], ['b', 'c', 'a']), ['move a 0 to 2']);
    expect(operations(['a', 'b'], ['b', 'a']), ['move b 1 to 0']);
  });

  test('an insertion or a removal at the front moves nothing, and each has '
      'the index in its own list', () {
    final inserted = IterableChanges.between(['a', 'b'], ['x', 'a', 'b', 'y']);
    expect(rows(inserted.added), [('x', null, 0), ('y', null, 3)]);
    expect(inserted.removed, isEmpty);
    expect(inserted.moved, isEmpty);
    expect(inserted.isEmpty, isFalse);

    final removed = IterableChanges.between(['x', 'a', 'y', 'b'], ['a', 'b']);
    expect(rows(removed.removed), [('x', 0, null), ('y', 2, null)]);
    expect(removed.added, isEmpty);
    expect(removed.moved, isEmpty);
    expect(removed.operations.map(text), ['remove y at 2', 'remove x at 0']);
  });

  test('two items of one id are refused in either list', () {
    Matcher refuses(String list) =>
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', list));
    Object idOf(String item) => item.toLowerCase();
    expect(
      () => IterableChanges.between(['a', 'b', 'A'], ['a'], idOf: idOf),
      refuses('previous'),
    );
    expect(
      () => IterableChanges.between(['a'], ['a', 'b', 'A'], idOf: idOf),
      refuses('current'),
    );
    final item = Object();
    expect(
      () => IterableChanges.between([item, item], const <Object>[]),
      refuses('previous'),
    );
  });

  test('without idOf, equal items that are not identical are different; with '
      'it, the item of a move is the one the current list holds', () {
    // Equal each time, and never the same object.
    Duration make(int days) => Duration(days: days);
    final a = make(1);
    final b = make(2);
    final a2 = make(1);
    expect(a2, a);
    final changes = IterableChanges.between([a, b], [a2, b]);
    expect(changes.removed.single.item, same(a));
    expect(changes.added.single.item, same(a2));
    expect(changes.moved, isEmpty);

    final b2 = make(2);
    final byId = IterableChanges.between(
      [a, b],
      [b2, a2],
      idOf: (duration) => duration.inDays,
    );
    expect(byId.moved.single.item, same(b2));
    expect((byId.operations.single as ListMove<Duration>).item, same(b2));
  });

  test('two equal lists give an empty result, and no list of a result can be '
      'modified', () {
    final same = IterableChanges.between(['a', 'b'], ['a', 'b']);
    expect(same.isEmpty, isTrue);
    expect(same.operations, isEmpty);
    expect(IterableChanges.between(<int>[], <int>[]).isEmpty, isTrue);

    final changes = IterableChanges.between(['a', 'b', 'c'], ['d', 'c', 'b']);
    for (final list in [
      changes.added,
      changes.removed,
      changes.moved,
      changes.operations,
      same.operations,
    ]) {
      expect(list.clear, throwsUnsupportedError);
    }
  });
}
