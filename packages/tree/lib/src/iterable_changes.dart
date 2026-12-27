/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:collection';

/// What differs between two lists, by the identity of their items.
///
/// [added], [removed] and [moved] say what happened to each item.
/// [operations] says the same as steps that turn the one list into the other:
///
/// ```dart
/// final changes = IterableChanges.between(['a', 'b', 'c'], ['b', 'c', 'd']);
/// final list = ['a', 'b', 'c'];
/// for (final operation in changes.operations) {
///   switch (operation) {
///     case ListRemoval(:final index):
///       list.removeAt(index);
///     case ListMove(:final from, :final to):
///       list.insert(to, list.removeAt(from));
///     case ListInsertion(:final item, :final index):
///       list.insert(index, item);
///   }
/// }
/// // list is now [b, c, d].
/// ```
///
/// No list it gives can be modified. It does not follow the two lists it
/// compared when they change later.
final class IterableChanges<T extends Object> {
  IterableChanges._({
    required List<ItemChange<T>> added,
    required List<ItemChange<T>> removed,
    required List<ItemChange<T>> moved,
    required List<ListOperation<T>> operations,
  }) : added = List.unmodifiable(added),
       removed = List.unmodifiable(removed),
       moved = List.unmodifiable(moved),
       operations = List.unmodifiable(operations);

  /// Compares [previous] with [current].
  ///
  /// Two items are the same when [idOf] gives ids for them that are equal by
  /// `==`. Without [idOf] they are the same when they are identical.
  ///
  /// Throws [ArgumentError] when two items of one list are the same.
  factory IterableChanges.between(
    List<T> previous,
    List<T> current, {
    Object Function(T item)? idOf,
  }) {
    final previousIds = [for (final item in previous) idOf?.call(item) ?? item];
    final currentIds = [for (final item in current) idOf?.call(item) ?? item];
    Map<Object, int> indexes(List<Object> ids, String name) {
      final byId = idOf == null
          ? HashMap<Object, int>.identity()
          : HashMap<Object, int>();
      for (var i = 0; i < ids.length; i++) {
        final first = byId[ids[i]];
        if (first != null) {
          throw ArgumentError(
            'The items at $first and $i are the same item. Every item of a '
            'list that is compared needs an id of its own.',
            name,
          );
        }
        byId[ids[i]] = i;
      }
      return byId;
    }

    final previousIndexes = indexes(previousIds, 'previous');
    final currentIndexes = indexes(currentIds, 'current');

    final removed = [
      for (var i = 0; i < previous.length; i++)
        if (!currentIndexes.containsKey(previousIds[i]))
          ItemChange._(previous[i], previousIndex: i, currentIndex: null),
    ];
    final added = <ItemChange<T>>[];
    final kept = <ItemChange<T>>[];
    for (var i = 0; i < current.length; i++) {
      final from = previousIndexes[currentIds[i]];
      (from == null ? added : kept).add(
        ItemChange._(current[i], previousIndex: from, currentIndex: i),
      );
    }

    final stays = _longestRun([for (final item in kept) item.previousIndex!]);
    return IterableChanges._(
      added: added,
      removed: removed,
      moved: [
        for (var i = 0; i < kept.length; i++)
          if (!stays[i]) kept[i],
      ],
      operations: [
        for (final ItemChange(:item, :previousIndex) in removed.reversed)
          ListRemoval._(item, previousIndex!),
        if (stays.contains(false)) ..._moves(kept, stays, previous.length),
        for (final ItemChange(:item, :currentIndex) in added)
          ListInsertion._(item, currentIndex!),
      ],
    );
  }

  /// Whether the two lists hold the same items in the same order.
  bool get isEmpty => added.isEmpty && removed.isEmpty && moved.isEmpty;

  /// The items that only the current list holds, in its order. Each has the
  /// index it has there and no [ItemChange.previousIndex].
  final List<ItemChange<T>> added;

  /// The items that only the previous list held, in its order. Each has the
  /// index it had there and no [ItemChange.currentIndex].
  final List<ItemChange<T>> removed;

  /// The items that both lists hold and that changed their order, in the
  /// order of the current list. Each has the index it has in either list, and
  /// is the item of the current one.
  ///
  /// It holds as few items as it can: an item that only an insertion or a
  /// removal shifted is not in it. Often more than one choice is as small, as
  /// when two items changed places. Which one is made is not promised.
  final List<ItemChange<T>> moved;

  /// The steps that turn the previous list into the current one when they are
  /// applied in order: all removals, then all moves, then all insertions.
  ///
  /// Removals run from the highest index to the lowest. Moves and insertions
  /// run in the order of the current list. The moves are of the items in
  /// [moved], one for each.
  final List<ListOperation<T>> operations;

  // One move for each of [kept] that does not stay, in the order of the
  // current list: to directly after the kept item before it, or to the front.
  //
  // An item that has not been moved stands at the place it had among the
  // [length] previous items. One that has been moved stands in a run directly
  // after the last item before it that stays, so it is counted at the place
  // of that item, or at a place before all others. A position is then the
  // number of items counted before it, which a tree of partial sums gives
  // without a look at each item.
  static Iterable<ListMove<T>> _moves<T extends Object>(
    List<ItemChange<T>> kept,
    List<bool> stays,
    int length,
  ) sync* {
    // Place 0 is the front, and place i + 1 is that of the previous index i.
    final counts = _PartialSums(length + 1);
    for (final item in kept) {
      counts.add(item.previousIndex! + 1, 1);
    }
    var anchor = 0;
    for (var i = 0; i < kept.length; i++) {
      final ItemChange(:item, :previousIndex) = kept[i];
      final place = previousIndex! + 1;
      if (stays[i]) {
        anchor = place;
        continue;
      }
      final from = counts.before(place);
      counts.add(place, -1);
      final to = counts.before(anchor + 1);
      counts.add(anchor, 1);
      yield ListMove._(item, from: from, to: to);
    }
  }

  // Which of [indexes], no two of which are equal, are in a longest run that
  // rises from the first to the last.
  static List<bool> _longestRun(List<int> indexes) {
    // At i the position that ends the run of i + 1 with the smallest index.
    final ends = <int>[];
    final before = List.filled(indexes.length, -1);
    for (var i = 0; i < indexes.length; i++) {
      var low = 0;
      var high = ends.length;
      while (low < high) {
        final middle = (low + high) >> 1;
        if (indexes[ends[middle]] < indexes[i]) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      if (low > 0) before[i] = ends[low - 1];
      if (low == ends.length) {
        ends.add(i);
      } else {
        ends[low] = i;
      }
    }
    final isInRun = List.filled(indexes.length, false);
    for (var i = ends.lastOrNull ?? -1; i >= 0; i = before[i]) {
      isInRun[i] = true;
    }
    return isInRun;
  }
}

/// One item that was added, removed or moved between two lists.
final class ItemChange<T extends Object> {
  const ItemChange._(
    this.item, {
    required this.previousIndex,
    required this.currentIndex,
  });

  /// The item: the one the current list holds, unless only the previous list
  /// held it.
  final T item;

  /// Where the item stood in the previous list, or null when it was added.
  final int? previousIndex;

  /// Where the item stands in the current list, or null when it was removed.
  final int? currentIndex;
}

/// One step of [IterableChanges.operations].
///
/// Every index is one of the list as the steps before left it.
sealed class ListOperation<T extends Object> {
  const ListOperation._(this.item);

  /// The item that is removed, moved or inserted.
  final T item;
}

/// Takes [item] out of the list.
final class ListRemoval<T extends Object> extends ListOperation<T> {
  const ListRemoval._(super.item, this.index) : super._();

  /// Where the item stands before it is taken out.
  final int index;
}

/// Takes [item] out of the list and puts it back at another place.
final class ListMove<T extends Object> extends ListOperation<T> {
  const ListMove._(super.item, {required this.from, required this.to})
    : super._();

  /// Where the item stands before it is taken out.
  final int from;

  /// Where the item stands once it is put back.
  final int to;
}

/// Puts [item] into the list.
final class ListInsertion<T extends Object> extends ListOperation<T> {
  const ListInsertion._(super.item, this.index) : super._();

  /// Where the item stands once it is put in.
  final int index;
}

// Counts at places, and the sum of all counts before a place, each in the
// logarithm of the number of places (a Fenwick tree).
final class _PartialSums {
  _PartialSums(int length) : _sums = List.filled(length + 1, 0);

  final List<int> _sums;

  void add(int place, int count) {
    for (var i = place + 1; i < _sums.length; i += i & -i) {
      _sums[i] += count;
    }
  }

  int before(int place) {
    var sum = 0;
    for (var i = place; i > 0; i -= i & -i) {
      sum += _sums[i];
    }
    return sum;
  }
}
