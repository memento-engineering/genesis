/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'build_context.dart';
import 'component.dart';
import 'data_renderer.dart';
import 'key.dart';
import 'stateless.dart';

/// Shows a value as data: a decoded JSON structure, or an object with a
/// `toJson` method.
///
/// It takes what `jsonEncode` takes, except for some rare forms of `toJson`
/// named below, and an enum that declares no `toJson` besides. It builds the
/// [Node], [Sequence] and [Field] components that show it:
///
/// - null, a [bool], a [num], a [String] and an enum are a [Field]. An enum is
///   shown by its name, unless it declares a `toJson`.
/// - a [Map] whose keys are all strings is a [Node] with one datum for each
///   entry, named by the entry's key.
/// - a [List] is a [Sequence] whose items are each named `item`.
/// - any other object with a `toJson` method, and an enum with one, is shown
///   by what that method returns.
///
/// ```dart
/// Node('station', children: [
///   const Field('name', 'alpha'),
///   JsonData('config', jsonDecode(source)),
/// ])
/// ```
///
/// `toJson` is called in every build of this component, once for a value, and
/// its result is not kept. It has to return a scalar, an enum that declares no
/// `toJson`, a map or a list. The items of that map or list are values in
/// their own right, and each may have a `toJson` of its own.
///
/// A `toJson` counts only if reading it gives a function that can be called
/// with no argument and has no type parameter. `jsonEncode` also calls a
/// generic `toJson<T>()`, a getter that returns an object with a `call`
/// method, and a `toJson` that only `noSuchMethod` answers. Here each of these
/// counts as no `toJson`.
///
/// Every other value throws [ArgumentError] in the build: a map with a key
/// that is not a string, a [Set], a [DateTime], an object with no `toJson` or
/// with one that does not count, and a `toJson` that returns any of these or
/// another object with a `toJson`. So does a value that contains itself.
/// An error that `toJson` throws leaves the build as it was thrown.
///
/// A map's entries are matched by name, so an entry keeps its place in the
/// render tree when the order of the map changes. A list's items are matched
/// by position, so an item inserted at the front reads as a change to every
/// item after it. Where the items have an identity, write one of these in
/// place of the list: a [Sequence] of components with keys, which is still a
/// list, or a [Node] whose children are named by id, which is not.
///
/// Nothing watches [value]. A map changed in place is read again when the
/// component above builds a new [JsonData] for it.
final class JsonData extends StatelessComponent {
  /// Creates a component that shows [value] under [name], optionally [key]ed.
  ///
  /// It checks nothing: a [value] that cannot be shown throws [ArgumentError]
  /// when the component builds.
  const JsonData(this.name, this.value, {super.key}) : _enclosing = null;

  const JsonData._within(this._enclosing, this.name, this.value, {super.key});

  /// The name of the datum within its parent.
  final String name;

  /// What is shown: null, a [bool], a [num], a [String], an enum, a [Map]
  /// whose keys are all strings, a [List], or an object with a `toJson` method
  /// that takes no argument.
  ///
  /// An enum is shown by its name, unless it declares a `toJson`, whose result
  /// is then shown.
  final Object? value;

  // The values this one stands inside, or null at the top.
  final _Enclosing? _enclosing;

  @override
  Component build(BuildContext context) {
    final value = this.value;
    final shown = _show(value, _enclosing);
    if (shown != null) return shown;

    final toJson = _toJsonOf(value);
    if (toJson == null) throw _unsupported(value);
    final enclosing = _enter(value!, _enclosing);
    final json = toJson();
    return _show(json, enclosing) ?? (throw _unsupported(json));
  }

  // The component for a value that is shown as it is, or null for one that
  // has to be asked for its `toJson` or refused.
  Component? _show(Object? value, _Enclosing? enclosing) {
    switch (value) {
      case null || bool() || num() || String():
        return Field(name, value);
      case Enum() when _toJsonOf(value) == null:
        return Field(name, value);
      case Map<Object?, Object?>()
          when value.keys.every((entry) => entry is String):
        final inside = _enter(value, enclosing);
        return Node(
          name,
          children: [
            for (final MapEntry(key: entry as String, :value) in value.entries)
              JsonData._within(inside, entry, value, key: _EntryKey(entry)),
          ],
        );
      case List<Object?>():
        final inside = _enter(value, enclosing);
        return Sequence(
          name,
          children: [
            for (final item in value) JsonData._within(inside, 'item', item),
          ],
        );
      default:
        return null;
    }
  }

  // The chain for what is built beneath [value].
  _Enclosing _enter(Object value, _Enclosing? enclosing) {
    for (var outer = enclosing; outer != null; outer = outer.outer) {
      if (identical(outer.value, value)) {
        throw ArgumentError(
          'The ${value.runtimeType} given for "$name" contains itself, so it '
              'has no end and cannot be shown.',
          'value',
        );
      }
    }
    return _Enclosing(value, enclosing);
  }

  // The value is left out of the error: it may be a whole document.
  ArgumentError _unsupported(Object? value) => ArgumentError(
    'JsonData cannot show the ${value.runtimeType} given for "$name". It '
        'shows null, a bool, a number, a string, an enum, a map whose keys '
        'are all strings, a list, and an object whose toJson takes no '
        'argument and returns one of these.',
    'value',
  );
}

// Reads the method and does not call it, so that a NoSuchMethodError thrown
// inside it is not taken for a missing method.
Object? Function()? _toJsonOf(Object? value) {
  final Object? method;
  try {
    method = (value as dynamic).toJson;
  } on NoSuchMethodError {
    return null;
  }
  return method is Object? Function() ? method : null;
}

// One value that a JsonData stands inside, and those outside that one.
final class _Enclosing {
  const _Enclosing(this.value, this.outer);

  final Object value;
  final _Enclosing? outer;
}

// The key of a map entry. It is of a type of its own, so that an entry never
// answers to a ValueKey that names a component by the same string.
final class _EntryKey extends Key {
  const _EntryKey(this.name) : super.empty();

  final String name;

  @override
  bool operator ==(Object other) => other is _EntryKey && other.name == name;

  @override
  int get hashCode => Object.hash(_EntryKey, name);

  @override
  String toString() => "[JsonData entry <'$name'>]";
}
