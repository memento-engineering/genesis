/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:convert';

import 'data_renderer.dart';

/// Writes a data render tree as a document: the painter of the data
/// renderer.
///
/// A formatter reads the tree it is handed and nothing else: no element, no
/// context and no clock. The same tree gives the same output.
abstract interface class Formatter {
  /// Writes the tree beneath [root] to [out].
  void format(RenderData root, StringSink out);
}

/// Writes a data tree as one JSON object, `{root.name: value}`, on one line
/// with no trailing newline.
///
/// A [RenderNode] is an object keyed by its children's names in order, a
/// [RenderSequence] is an array of its children's values, and a
/// [RenderField] is its value.
///
/// Throws [StateError] for a node with two children of one name, which an
/// object cannot hold, and for a number that JSON cannot write (NaN or an
/// infinity).
final class JsonFormatter implements Formatter {
  /// Creates a JSON formatter.
  const JsonFormatter();

  @override
  void format(RenderData root, StringSink out) =>
      out.write(jsonEncode({root.name: _value(root)}));

  Object? _value(RenderData datum) => switch (datum) {
    RenderField() => _scalar(datum),
    RenderSequence(:final children) => [
      for (final child in children) _value(child),
    ],
    RenderNode() => _object(datum),
  };

  Object? _scalar(RenderField field) {
    final value = field.value;
    if (value is double && !value.isFinite) {
      throw StateError(
        'The field "${field.name}" holds $value, which JSON cannot write.',
      );
    }
    return value;
  }

  Map<String, Object?> _object(RenderNode node) {
    final object = <String, Object?>{};
    for (final child in node.children) {
      if (object.containsKey(child.name)) {
        throw StateError(
          'The node "${node.name}" has two children named "${child.name}". '
          'A JSON object holds one value per name: use a Sequence for a '
          'list.',
        );
      }
      object[child.name] = _value(child);
    }
    return object;
  }
}

/// Writes a data tree as markdown, each line ended by a newline.
///
/// - A [RenderField] is a list item: `- name: value`.
/// - A [RenderNode] is a heading of one `#` per level and its name. Beneath
///   it come its fields, then its groups and lists one level deeper. The
///   fields come first because a list item that followed a group would read
///   as part of that group.
/// - A [RenderSequence] is that heading, then a table when its children make
///   one: every child is a node that holds fields only, no child holds two
///   fields of one name, and at least one child holds a field. The table has
///   one row per child and one column per field name, in the order the names
///   are first seen, with an empty cell where a row has no such field. Any
///   other sequence writes its children in their order, one level deeper,
///   where a field that follows a group reads as part of that group.
///
/// Names and values are written as they are: markdown syntax in them is not
/// escaped. Three things are changed, so that a datum never ends its own
/// line or its own cell and no field is taken for a link definition: a line
/// break is written as `<br>`; in a table cell a backslash is written as
/// `\\` and a pipe as `\|`; and a field name that starts with `[` is written
/// with `\[`, since the list item would otherwise define a link and show
/// nothing.
final class MarkdownFormatter implements Formatter {
  /// Creates a markdown formatter.
  const MarkdownFormatter();

  @override
  void format(RenderData root, StringSink out) => _write(root, out, 1);

  void _write(RenderData datum, StringSink out, int level) {
    switch (datum) {
      case RenderField(:final name, :final value):
        out.writeln('- ${_item(name)}: ${_line('$value')}');
      case RenderNode(:final name, :final children):
        out.writeln('${'#' * level} ${_line(name)}');
        for (final child in children) {
          if (child is RenderField) _write(child, out, level + 1);
        }
        for (final child in children) {
          if (child is! RenderField) _write(child, out, level + 1);
        }
      case RenderSequence(:final name, :final children):
        out.writeln('${'#' * level} ${_line(name)}');
        if (!_table(children, out)) {
          for (final child in children) {
            _write(child, out, level + 1);
          }
        }
    }
  }

  // Writes [rows] as a table and returns true, or writes nothing and returns
  // false when they do not make one.
  bool _table(List<RenderData> rows, StringSink out) {
    final columns = <String>[];
    final cells = <Map<String, String>>[];
    for (final row in rows) {
      if (row is! RenderNode) return false;
      final values = <String, String>{};
      for (final field in row.children) {
        if (field is! RenderField) return false;
        // A row has one cell per column.
        if (values.containsKey(field.name)) return false;
        if (!columns.contains(field.name)) columns.add(field.name);
        values[field.name] = _cell('${field.value}');
      }
      cells.add(values);
    }
    if (columns.isEmpty) return false;
    out.writeln(_row([for (final column in columns) _cell(column)]));
    out.writeln('|${'---|' * columns.length}');
    for (final values in cells) {
      out.writeln(_row([for (final column in columns) values[column] ?? '']));
    }
    return true;
  }

  String _row(List<String> cells) {
    final row = StringBuffer('|');
    for (final cell in cells) {
      row.write(cell.isEmpty ? ' |' : ' $cell |');
    }
    return row.toString();
  }

  // The name that starts a list item. `- [name]: value` would define a link
  // and show nothing.
  String _item(String name) {
    final line = _line(name);
    // White space before the bracket does not stop a reader.
    return line.replaceFirstMapped(
      RegExp(r'^([ \t]*)\['),
      (match) => '${match[1]}\\[',
    );
  }

  // A datum is one line.
  String _line(String text) => text
      .replaceAll('\r\n', '<br>')
      .replaceAll('\n', '<br>')
      .replaceAll('\r', '<br>');

  // A cell is one line, and a pipe ends it. The backslash first, or one
  // that stood before a pipe would undo the escape of that pipe.
  String _cell(String text) =>
      _line(text).replaceAll(r'\', r'\\').replaceAll('|', r'\|');
}

/// Writes a data tree as XML, with no declaration, no whitespace between
/// elements and no trailing newline.
///
/// A [RenderNode] and a [RenderSequence] are an element named by their name
/// that holds their children. A [RenderField] is an element that holds its
/// value as escaped text, and nothing for null. `&`, `<` and `>` are written
/// as entities and a carriage return as `&#13;`, so a reader gets back the
/// text that was written.
///
/// Throws [StateError] for a name that is not an XML name, and for a value
/// that holds a character XML cannot carry: a control character below U+0020
/// other than tab, line feed and carriage return, U+FFFE, U+FFFF, or half of
/// a surrogate pair. Nothing is written to the sink when it throws.
final class XmlFormatter implements Formatter {
  /// Creates an XML formatter.
  const XmlFormatter();

  static final RegExp _name = RegExp(
    '^[$_nameStart][$_nameStart$_nameRest]*\$',
    unicode: true,
  );

  static const String _nameStart =
      r':A-Z_a-z\u{C0}-\u{D6}\u{D8}-\u{F6}\u{F8}-\u{2FF}\u{370}-\u{37D}'
      r'\u{37F}-\u{1FFF}\u{200C}-\u{200D}\u{2070}-\u{218F}\u{2C00}-\u{2FEF}'
      r'\u{3001}-\u{D7FF}\u{F900}-\u{FDCF}\u{FDF0}-\u{FFFD}'
      r'\u{10000}-\u{EFFFF}';

  static const String _nameRest =
      r'\-.0-9\u{B7}\u{300}-\u{36F}\u{203F}-\u{2040}';

  // What XML 1.0 has no way to write, as text or as a reference.
  static final RegExp _forbidden = RegExp(
    r'[\u{0}-\u{8}\u{B}\u{C}\u{E}-\u{1F}\u{D800}-\u{DFFF}\u{FFFE}\u{FFFF}]',
    unicode: true,
  );

  @override
  void format(RenderData root, StringSink out) {
    // Whole or not at all: a tree that is refused leaves no half document.
    final document = StringBuffer();
    _write(root, document);
    out.write(document);
  }

  void _write(RenderData datum, StringSink out) {
    final name = datum.name;
    if (!_name.hasMatch(name)) {
      throw StateError(
        '"$name" is not an XML name, so no element can carry it. A name '
        'starts with a letter, an underscore or a colon, and goes on with '
        'letters, digits, hyphens, full stops, underscores and colons.',
      );
    }
    out.write('<$name>');
    switch (datum) {
      case RenderField(:final value):
        if (value != null) out.write(_text('$value', name));
      case RenderNode(:final children) || RenderSequence(:final children):
        for (final child in children) {
          _write(child, out);
        }
    }
    out.write('</$name>');
  }

  String _text(String text, String field) {
    final forbidden = _forbidden.firstMatch(text);
    if (forbidden != null) {
      final code = forbidden[0]!.codeUnitAt(0).toRadixString(16).toUpperCase();
      throw StateError(
        'The field "$field" holds the character U+${code.padLeft(4, '0')}, '
        'which XML cannot carry.',
      );
    }
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('\r', '&#13;');
  }
}
