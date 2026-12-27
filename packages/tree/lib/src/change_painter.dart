/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'package:meta/meta.dart';

import 'data_renderer.dart';
import 'iterable_changes.dart';
import 'json_pointer.dart';
import 'render_tree.dart';
import 'written_alike.dart';

/// Keeps a document as plain values, and says what changed in it since a
/// reader last asked.
///
/// Make one, keep it, and give it to a [Document]:
///
/// ```dart
/// final changes = ChangePainter();
/// binding.attachRoot(
///   Document(painter: changes, child: const StationView()),
/// );
///
/// // Now and then:
/// for (final entry in changes.take().entries) {
///   switch (entry) {
///     case DataInserted(:final parentPointer, :final datum):
///       print('$parentPointer has ${datum.name}');
///     case DataRemoved(:final parentPointer, :final datum):
///       print('$parentPointer lost ${datum.name}');
///     case DataMoved() || DataRenamed() || DataValueChanged():
///       // ...
///   }
/// }
/// ```
///
/// It holds a copy of the whole document, a [DataSnapshot], beside the render
/// tree. Each paint copies again what changed and what stands above it, and
/// shares the rest with the copy before. [take] compares two such copies and
/// skips what they share.
///
/// Frames merge. A datum that joined and left between two calls of [take]
/// does not appear, and a value that changed twice is one entry, with the
/// first old value and the last new one.
///
/// Give a painter to one document. One that two mounted documents share is
/// overwritten by each in turn: it holds the document that painted last.
///
/// A group with two children of one name throws [StateError] in the paint,
/// as it does for a [JsonPainter]: no JSON Pointer names either child. The
/// painter then holds what it held before.
final class ChangePainter extends DataPainter {
  /// Creates a painter that holds no document yet.
  ChangePainter();

  // The last copy of each object this painter was shown. The object is held
  // by nothing here: an entry lasts as long as its object does.
  final Expando<DataSnapshot> _copies = Expando();

  DataSnapshot? _current;
  DataSnapshot? _taken;

  // Names the document that [_current] is of.
  Object? _document;

  /// The document as the last paint that returned was told of it, or null
  /// before the first paint and after one of a document that had come to show
  /// nothing.
  ///
  /// It can trail the tree by one paint. When something changes the tree
  /// between the render step and the paint step of one frame, such as a
  /// painter of another document that updates an element directly, a datum it
  /// moved or removed may stand here with an earlier value. The document is
  /// painted again in the next frame, and that paint puts it right.
  ///
  /// It stays as it was when a paint throws and when the document unmounts.
  /// A document that has shown no datum yet is not painted, so a painter that
  /// held another document before still holds that one.
  DataSnapshot? get current => _current;

  /// What changed since the last call, or since this painter was made. The
  /// next call starts from here.
  ///
  /// It is for one reader. Where there are several, or where a reply can be
  /// lost, let each reader keep the [current] it was last sent and compare
  /// with [DocumentChanges.between], which leaves this method alone. A reader
  /// whose reply was lost does not advance the snapshot it keeps.
  DocumentChanges take() {
    final changes = DocumentChanges.between(_taken, _current);
    _taken = _current;
    return changes;
  }

  @override
  @protected
  void paint(DataPaintingContext context) {
    final isWhole = context.isWhole || !identical(context.document, _document);
    final root = context.root;
    // Written to the table only when the whole copy is made, so that a paint
    // that throws leaves nothing behind.
    final made = Map<RenderData, DataSnapshot>.identity();
    var next = root == null
        ? null
        : _copy(root, isWhole ? null : _outdated(context.dirty), made);
    // The way up by the parents and the way down by the children lists differ
    // when a datum was moved after the render step. The walk can then miss a
    // datum the paint was told of, which no later paint need name again.
    if (root != null && !isWhole && !context.dirty.every(made.containsKey)) {
      made.clear();
      next = _copy(root, null, made);
    }
    made.forEach((datum, copy) => _copies[datum] = copy);
    _current = next;
    _document = context.document;
  }

  /// Always true: another painter has seen nothing of the document.
  @override
  @protected
  bool shouldRepaint(ChangePainter previous) => true;

  // The objects in [dirty] and all that stand above one.
  static Set<RenderObject> _outdated(List<RenderData> dirty) {
    final outdated = Set<RenderObject>.identity();
    for (final datum in dirty) {
      RenderObject? object = datum;
      while (object != null && outdated.add(object)) {
        object = object.parent;
      }
    }
    return outdated;
  }

  // The copy of [datum], which is the one in the table unless the datum is in
  // [outdated]. A null [outdated] copies everything, and so does a datum that
  // has no copy. What is new goes in [made].
  DataSnapshot _copy(
    RenderData datum,
    Set<RenderObject>? outdated,
    Map<RenderData, DataSnapshot> made,
  ) {
    final held = _copies[datum];
    if (held != null && outdated != null && !outdated.contains(datum)) {
      return held;
    }
    final below = held == null ? null : outdated;
    final id = held?.id ?? Object();
    List<DataSnapshot> copyAll(List<RenderData> children) => [
      for (final child in children) _copy(child, below, made),
    ];
    if (datum is RenderNode) _checkNames(datum);
    return made[datum] = switch (datum) {
      RenderNode(:final name, :final children) => NodeSnapshot._(
        id,
        name,
        copyAll(children),
      ),
      RenderSequence(:final name, :final children) => SequenceSnapshot._(
        id,
        name,
        copyAll(children),
      ),
      RenderField(:final name, :final value) => FieldSnapshot._(
        id,
        name,
        value,
      ),
    };
  }

  static void _checkNames(RenderNode node) {
    final names = <String>{};
    for (final child in node.children) {
      if (names.add(child.name)) continue;
      throw StateError(
        'The node "${node.name}" has two children named "${child.name}". '
        'A JSON object holds one value per name: use a Sequence for a '
        'list.',
      );
    }
  }
}

/// An immutable plain copy of one datum: a group, a list or a scalar.
///
/// Only a [ChangePainter] makes one. It holds no render object, so it can be
/// kept for as long as it is of use.
///
/// Two snapshots are equal only when they are the same object. Compare two
/// documents with [DocumentChanges.between].
@immutable
sealed class DataSnapshot {
  const DataSnapshot._(this.id, this.name);

  /// Says which datum this is a copy of.
  ///
  /// All copies that one painter makes of one datum have the same id: when
  /// the datum is renamed, reordered or moved to another parent with a
  /// `GlobalKey`, and when it left the document and came back. A datum that
  /// is unmounted and mounted again is another one. Ids of two painters are
  /// never equal.
  ///
  /// It is a token to compare and look up by, and says nothing else.
  final Object id;

  /// The name of the datum within its parent.
  final String name;

  List<DataSnapshot> get _children;

  /// The value of the datum, without its name, as `jsonEncode` takes it: a
  /// map from name to value in child order, a list, or the scalar.
  ///
  /// NaN and the infinities are given as they are, and `jsonEncode` refuses
  /// them.
  Object? toJson();
}

/// A copy of a named group of data, a [RenderNode].
final class NodeSnapshot extends DataSnapshot {
  NodeSnapshot._(super.id, super.name, List<DataSnapshot> children)
    : children = List.unmodifiable(children),
      super._();

  /// The data in the group, in order. No two have the same name.
  final List<DataSnapshot> children;

  @override
  List<DataSnapshot> get _children => children;

  @override
  Map<String, Object?> toJson() => {
    for (final child in children) child.name: child.toJson(),
  };
}

/// A copy of a named, ordered list of data, a [RenderSequence].
final class SequenceSnapshot extends DataSnapshot {
  SequenceSnapshot._(super.id, super.name, List<DataSnapshot> children)
    : children = List.unmodifiable(children),
      super._();

  /// The items of the list, in order.
  final List<DataSnapshot> children;

  @override
  List<DataSnapshot> get _children => children;

  @override
  List<Object?> toJson() => [for (final child in children) child.toJson()];
}

/// A copy of a named scalar, a [RenderField].
final class FieldSnapshot extends DataSnapshot {
  const FieldSnapshot._(super.id, super.name, this.value) : super._();

  /// What the field holds: null, a [bool], a [num] or a [String].
  final Object? value;

  @override
  List<DataSnapshot> get _children => const [];

  @override
  Object? toJson() => value;
}

/// What differs between two documents that one [ChangePainter] held.
final class DocumentChanges {
  DocumentChanges._(this.before, this.after, List<DataChange> entries)
    : entries = List.unmodifiable(entries);

  /// Compares [before] with [after], either of which is null for a document
  /// that shows nothing.
  ///
  /// Both have to come from the same painter. The ids of two painters are
  /// never equal, so two documents of two painters have nothing in common:
  /// the one is removed and the other is inserted.
  factory DocumentChanges.between(DataSnapshot? before, DataSnapshot? after) {
    final entries = <DataChange>[];
    if (!identical(before, after)) {
      _compare(
        [?before],
        [?after],
        null,
        '',
        (datum, _) => datum.name,
        entries,
      );
    }
    return DocumentChanges._(before, after, entries);
  }

  /// The document as it was, or null when it showed nothing.
  final DataSnapshot? before;

  /// The document as it is, or null when it shows nothing.
  final DataSnapshot? after;

  /// Whether nothing differs.
  bool get isEmpty => entries.isEmpty;

  /// What turns [before] into [after], in an order that can be applied.
  ///
  /// The document itself is treated as a group with no name that holds no
  /// datum or one. So the first datum of a document is inserted at 0, and a
  /// document that empties has a removal.
  ///
  /// Parents come before what is beneath them. For each parent there are its
  /// removals, its moves and its insertions, as [IterableChanges.operations]
  /// gives them, then the renames of the children it kept. Then follows each
  /// child it kept, in order: a value change for a field, and the same again
  /// for a group or a list.
  ///
  /// Only a child that the same parent kept is gone into. A datum that joins
  /// or leaves is one entry, with everything beneath it. A datum that moves
  /// from one parent to another is a removal and an insertion with one
  /// [DataChange.id], and either can lie inside a larger entry.
  ///
  /// Apply an entry by its ids, and not by its pointer: to the datum with
  /// this [DataChange.id] under the parent with that [DataChange.parentId].
  /// Part way through, two children of a group can have one name, and one
  /// datum can stand under two parents.
  final List<DataChange> entries;

  // Adds what differs between the children a parent had and those it has.
  // [tokenOf] gives what names a child in a pointer, from it and its index.
  static void _compare(
    List<DataSnapshot> before,
    List<DataSnapshot> after,
    Object? parentId,
    String pointer,
    String Function(DataSnapshot datum, int index) tokenOf,
    List<DataChange> entries,
  ) {
    final children = IterableChanges.between(
      before,
      after,
      idOf: (datum) => datum.id,
    );
    for (final operation in children.operations) {
      entries.add(switch (operation) {
        ListRemoval(:final item, :final index) => DataRemoved._(
          item.id,
          parentId,
          pointer,
          index: index,
          datum: item,
        ),
        ListMove(:final item, :final from, :final to) => DataMoved._(
          item.id,
          parentId,
          pointer,
          from: from,
          to: to,
        ),
        ListInsertion(:final item, :final index) => DataInserted._(
          item.id,
          parentId,
          pointer,
          index: index,
          datum: item,
        ),
      });
    }

    final previous = {for (final datum in before) datum.id: datum};
    // A child whose copy is shared did not change, nor did what is beneath.
    final changed = [
      for (final (index, datum) in after.indexed)
        if (previous[datum.id] case final was? when !identical(was, datum))
          (index, was, datum),
    ];
    for (final (_, was, datum) in changed) {
      if (was.name == datum.name) continue;
      entries.add(
        DataRenamed._(
          datum.id,
          parentId,
          pointer,
          previousName: was.name,
          name: datum.name,
          datum: was,
        ),
      );
    }
    for (final (index, was, datum) in changed) {
      if (was is FieldSnapshot && datum is FieldSnapshot) {
        if (writtenAlike(was.value, datum.value)) continue;
        entries.add(
          DataValueChanged._(
            datum.id,
            parentId,
            pointer,
            previousValue: was.value,
            value: datum.value,
          ),
        );
      } else {
        _compare(
          was._children,
          datum._children,
          datum.id,
          childPointer(pointer, tokenOf(datum, index)),
          datum is SequenceSnapshot
              ? (_, index) => '$index'
              : (datum, _) => datum.name,
          entries,
        );
      }
    }
  }
}

/// One entry of [DocumentChanges.entries].
///
/// An entry names its datum by [id] and its parent by [parentId]. It does not
/// say whether the parent is a group or a list, nor where a field stands
/// whose value changed. [DocumentChanges.after] says both: the parent is
/// found there by [parentPointer], and the datum among its children by [id].
sealed class DataChange {
  const DataChange._(this.id, this.parentId, this.parentPointer);

  /// The [DataSnapshot.id] of the datum that changed.
  final Object id;

  /// The [DataSnapshot.id] of its parent, or null for the datum at the top,
  /// whose parent is the document.
  final Object? parentId;

  /// The JSON Pointer (RFC 6901) of the parent in [DocumentChanges.after]: by
  /// name through a group and by index through a list. It starts with the
  /// name of the datum at the top, and is empty for the document itself.
  ///
  /// It is for a reader and for a formatter. To apply an entry use the ids.
  final String parentPointer;
}

/// A datum joined its parent.
final class DataInserted extends DataChange {
  const DataInserted._(
    super.id,
    super.parentId,
    super.parentPointer, {
    required this.index,
    required this.datum,
  }) : super._();

  /// Where the datum stands once it is put in.
  final int index;

  /// The datum as it is in [DocumentChanges.after], with all beneath it.
  final DataSnapshot datum;
}

/// A datum left its parent.
final class DataRemoved extends DataChange {
  const DataRemoved._(
    super.id,
    super.parentId,
    super.parentPointer, {
    required this.index,
    required this.datum,
  }) : super._();

  /// Where the datum stands before it is taken out.
  final int index;

  /// The datum as it was in [DocumentChanges.before], with all beneath it.
  final DataSnapshot datum;
}

/// A datum stands at another place under the same parent.
final class DataMoved extends DataChange {
  const DataMoved._(
    super.id,
    super.parentId,
    super.parentPointer, {
    required this.from,
    required this.to,
  }) : super._();

  /// Where the datum stands before it is taken out.
  final int from;

  /// Where the datum stands once it is put back.
  final int to;
}

/// A datum that its parent kept has another name.
final class DataRenamed extends DataChange {
  const DataRenamed._(
    super.id,
    super.parentId,
    super.parentPointer, {
    required this.previousName,
    required this.name,
    required this.datum,
  }) : super._();

  /// The name the datum had.
  final String previousName;

  /// The name the datum has.
  final String name;

  /// The datum as it was in [DocumentChanges.before], with all beneath it.
  final DataSnapshot datum;
}

/// A field that its parent kept holds another value.
final class DataValueChanged extends DataChange {
  const DataValueChanged._(
    super.id,
    super.parentId,
    super.parentPointer, {
    required this.previousValue,
    required this.value,
  }) : super._();

  /// What the field held.
  final Object? previousValue;

  /// What the field holds.
  final Object? value;
}
