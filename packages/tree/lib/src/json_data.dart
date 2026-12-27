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
/// One element builds the whole tree, however deep [value] is: no [JsonData]
/// stands inside another. A value that is refused anywhere in it is refused
/// before any of the tree is built.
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
/// list, or a [Node] whose children are named by id, which is not. `Each`
/// builds such components with keys from a list, and keeps the one of an item
/// that is equal.
///
/// Nothing watches [value]. A map changed in place is read again when the
/// component above builds a new [JsonData] for it.
final class JsonData extends StatelessComponent {
  /// Creates a component that shows [value] under [name], optionally [key]ed.
  ///
  /// It checks nothing: a [value] that cannot be shown throws [ArgumentError]
  /// when the component builds.
  const JsonData(this.name, this.value, {super.key});

  /// The name of the datum within its parent.
  final String name;

  /// What is shown: null, a [bool], a [num], a [String], an enum, a [Map]
  /// whose keys are all strings, a [List], or an object with a `toJson` method
  /// that takes no argument.
  ///
  /// An enum is shown by its name, unless it declares a `toJson`, whose result
  /// is then shown.
  final Object? value;

  @override
  Component build(BuildContext context) => _componentFor(name, value);
}

// The complete tree for [value], which stands inside [outer] and is keyed by
// [key]. A value that a `toJson` [returned] is not asked for its own.
//
// A map or a list is copied before anything in it is shown, because a `toJson`
// in it may change it.
Component _componentFor(
  String name,
  Object? value, {
  _Enclosing? outer,
  Key? key,
  bool returned = false,
}) {
  switch (value) {
    case null || bool() || num() || String():
      return Field(name, value, key: key);
    case Enum() when _toJsonOf(value) == null:
      return Field(name, value, key: key);
    case Map<Object?, Object?>()
        when value.keys.every((entry) => entry is String):
      final inside = _enter(name, value, outer);
      return Node(
        name,
        key: key,
        children: [
          for (final MapEntry(key: entry as String, :value) in [
            ...value.entries,
          ])
            _componentFor(entry, value, outer: inside, key: _EntryKey(entry)),
        ],
      );
    case List<Object?>():
      final inside = _enter(name, value, outer);
      return Sequence(
        name,
        key: key,
        children: [
          for (final item in [...value])
            _componentFor('item', item, outer: inside),
        ],
      );
    default:
      final toJson = returned ? null : _toJsonOf(value);
      if (toJson == null) throw _unsupported(name, value);
      final inside = _enter(name, value, outer);
      return _componentFor(
        name,
        toJson(),
        outer: inside,
        key: key,
        returned: true,
      );
  }
}

// The chain for what stands inside [value], which is given for [name].
_Enclosing _enter(String name, Object value, _Enclosing? outer) {
  for (var link = outer; link != null; link = link.outer) {
    if (identical(link.value, value)) {
      throw ArgumentError(
        'The ${value.runtimeType} given for "$name" contains itself, so it '
            'has no end and cannot be shown.',
        'value',
      );
    }
  }
  return _Enclosing(value, outer);
}

// The value is left out of the error: it may be a whole document.
ArgumentError _unsupported(String name, Object? value) => ArgumentError(
  'JsonData cannot show the ${value.runtimeType} given for "$name". It '
      'shows null, a bool, a number, a string, an enum, a map whose keys '
      'are all strings, a list, and an object whose toJson takes no '
      'argument and returns one of these.',
  'value',
);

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

// One value that another stands inside, and those outside that one.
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
