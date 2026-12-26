/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:convert';

import 'change_painter.dart';
import 'json_pointer.dart';

/// Writes what changed in a document as a JSON Patch (RFC 6902), for a reader
/// in another process.
///
/// It reads a [DocumentChanges], at any time, and never the tree:
///
/// ```dart
/// final changes = ChangePainter();
/// binding.attachRoot(
///   Document(painter: changes, child: const StationView()),
/// );
///
/// // Now and then:
/// const JsonPatchFormatter().format(changes.take(), socket);
/// ```
///
/// The patch turns [document] of [DocumentChanges.before] into [document] of
/// [DocumentChanges.after]. So the first patch a reader gets applies to `{}`.
///
/// The call above loses changes when [format] throws, as it does for a NaN:
/// [ChangePainter.take] has moved on by then, and the next patch starts from a
/// document the reader never got. Where that can happen, keep the
/// [ChangePainter.current] that was last sent and compare with
/// [DocumentChanges.between].
///
/// It uses the operations `add`, `remove`, `replace` and `move`. A datum that
/// a group kept under another name is a `remove` and an `add` of the datum as
/// it was, and what changed inside it follows under the new name.
///
/// A patch does not carry:
///
/// - the old values: a `replace` has only the new one;
/// - the order of a group's children, since a JSON object has none;
/// - the names of a list's items, which the document does not hold either.
///
/// So changes that are not empty can give an empty patch.
final class JsonPatchFormatter {
  /// Creates a formatter. It holds nothing.
  const JsonPatchFormatter();

  /// The JSON value of a document: `{}` when it shows nothing, which is when
  /// [root] is null, and `{root.name: value}` otherwise.
  ///
  /// `jsonEncode` writes it as a `JsonPainter` writes the same document.
  ///
  /// Throws [StateError] for a field that holds NaN or an infinity, which
  /// JSON cannot write.
  Map<String, Object?> document(DataSnapshot? root) => {
    if (root != null) root.name: _json(root),
  };

  /// The operations of the patch, in order, as values `jsonEncode` writes.
  ///
  /// Throws [StateError] when a value it writes holds NaN or an infinity. It
  /// checks only what it writes, and not the rest of the document.
  List<Map<String, Object?>> encode(DocumentChanges changes) {
    final parents = _Parents(changes.after);
    final operations = <Map<String, Object?>>[];
    final entries = changes.entries;
    var start = 0;
    while (start < entries.length) {
      // The entries that join, leave, move or rename the children of one
      // parent stand together.
      final DataChange(:parentId, :parentPointer) = entries[start];
      var end = start + 1;
      while (end < entries.length && entries[end].parentId == parentId) {
        end++;
      }
      final run = entries.getRange(start, end);
      final parent = parents.at(parentPointer);
      operations.addAll(
        parent.isList ? _inList(parent, run) : _inGroup(parent, run),
      );
      start = end;
    }
    return operations;
  }

  /// Writes the patch as one JSON array on [out], on one line with no
  /// trailing newline. A patch with no operation is `[]`.
  ///
  /// Throws [StateError] as [encode] does. Nothing is written then.
  void format(DocumentChanges changes, StringSink out) =>
      out.write(jsonEncode(encode(changes)));

  // The indexes of the entries are counted as a JSON Patch counts them.
  static Iterable<Map<String, Object?>> _inList(
    _Parent parent,
    Iterable<DataChange> run,
  ) => [
    for (final entry in run)
      ...switch (entry) {
        DataInserted(:final index, :final datum) => [
          _add(parent.pathOf('$index'), datum),
        ],
        DataRemoved(:final index) => [_remove(parent.pathOf('$index'))],
        DataMoved(:final from, :final to) => [
          {
            'op': 'move',
            'from': parent.pathOf('$from'),
            'path': parent.pathOf('$to'),
          },
        ],
        // A list does not write the names of its items.
        DataRenamed() => const [],
        DataValueChanged(:final id) => [_replace(parent, id)],
      },
  ];

  // Every removal before every addition: a child can take a name that another
  // gives up.
  static Iterable<Map<String, Object?>> _inGroup(
    _Parent parent,
    Iterable<DataChange> run,
  ) {
    final removed = <Map<String, Object?>>[];
    final renamed = <Map<String, Object?>>[];
    final joined = <Map<String, Object?>>[];
    final replaced = <Map<String, Object?>>[];
    for (final entry in run) {
      switch (entry) {
        case DataInserted(:final datum):
          joined.add(_add(parent.pathOf(datum.name), datum));
        case DataRemoved(:final datum):
          removed.add(_remove(parent.pathOf(datum.name)));
        case DataMoved():
          // An object has no order.
          break;
        case DataRenamed(:final previousName, :final name, :final datum):
          // The renames come after the removals, so the names of the children
          // that left stand first.
          removed.add(_remove(parent.pathOf(previousName)));
          renamed.add(_add(parent.pathOf(name), datum));
        case DataValueChanged(:final id):
          replaced.add(_replace(parent, id));
      }
    }
    return [...removed, ...renamed, ...joined, ...replaced];
  }

  static Map<String, Object?> _add(String path, DataSnapshot datum) => {
    'op': 'add',
    'path': path,
    'value': _json(datum),
  };

  static Map<String, Object?> _remove(String path) => {
    'op': 'remove',
    'path': path,
  };

  // Where the field stands in the document after is where it stands now: all
  // that is above it and beside it is already written.
  static Map<String, Object?> _replace(_Parent parent, Object id) {
    final index = parent.indexes[id]!;
    final field = parent.children[index];
    return {
      'op': 'replace',
      'path': parent.pathOf(parent.isList ? '$index' : field.name),
      'value': _json(field),
    };
  }

  static Object? _json(DataSnapshot datum) {
    _check(datum);
    return datum.toJson();
  }

  static void _check(DataSnapshot datum) {
    switch (datum) {
      case NodeSnapshot(:final children) || SequenceSnapshot(:final children):
        children.forEach(_check);
      case FieldSnapshot(:final name, :final value):
        if (value is double && !value.isFinite) {
          throw StateError(
            'The field "$name" holds $value, which JSON cannot write.',
          );
        }
    }
  }
}

// The parents that the entries of one patch name, in the document after. Each
// is looked up once and its children are listed once, however many entries it
// has.
final class _Parents {
  _Parents(DataSnapshot? document)
    : _found = {
        '': _Parent('', [?document], isList: false),
      };

  final Map<String, _Parent> _found;

  _Parent at(String pointer) => _found[pointer] ??= _find(pointer);

  _Parent _find(String pointer) {
    final above = at(pointer.substring(0, pointer.lastIndexOf('/')));
    return switch (above.byPath[pointer]!) {
      NodeSnapshot(:final children) => _Parent(
        pointer,
        children,
        isList: false,
      ),
      SequenceSnapshot(:final children) => _Parent(
        pointer,
        children,
        isList: true,
      ),
      FieldSnapshot(:final name) => throw StateError(
        'The field "$name" at $pointer has no children.',
      ),
    };
  }
}

// A group, a list or the document itself, which is a group.
final class _Parent {
  _Parent(this.pointer, this.children, {required this.isList});

  final String pointer;
  final List<DataSnapshot> children;
  final bool isList;

  // Where the child with an id stands.
  late final Map<Object, int> indexes = {
    for (final (index, child) in children.indexed) child.id: index,
  };

  late final Map<String, DataSnapshot> byPath = {
    for (final (index, child) in children.indexed)
      pathOf(isList ? '$index' : child.name): child,
  };

  String pathOf(String token) => childPointer(pointer, token);
}
