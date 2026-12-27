import 'package:meta/meta.dart';

/// A first-class identity token for a `Component`, used by keyed reconciliation to
/// pair a new configuration with an existing mounted `Element` across rebuilds.
///
/// A `Key` is the reconciliation identity: `Component.canUpdate` and
/// `Element.updateChildren` match by `runtimeType` + key equality, so a key
/// must define value `==`/`hashCode` (every concrete key here does). Reusing
/// the same key on the same position across a re-emission keeps the element —
/// and its state — alive instead of tearing it down and rebuilding.
///
/// Two local kinds ship on the spine:
///
/// - [ValueKey] — keyed by a value's `==`/`hashCode` (the common case; the
///   unnamed [Key] factory builds a `ValueKey<String>`).
/// - [ObjectKey] — keyed by the *identity* of an object, for when two equal-by-
///   value objects must still be told apart.
///
/// A local key is matched among the children of one parent. A [GlobalKey] is
/// matched across the whole tree of one `BuildOwner`.
///
/// `Key` is intentionally **open** (abstract, not sealed): the spine ships the
/// two common kinds, and domains and consumers define their own `Key` subtypes
/// by extending it and supplying `==`/`hashCode`. The reconciler only ever
/// consults key equality, so any well-behaved subtype slots in.
///
/// ## A global key moves an element; it does not find one
///
/// A component that carries a [GlobalKey] keeps its `Element`, its `State`
/// and its whole subtree when it moves to another parent, where a local key
/// keeps them only among the children of one parent. That is all a global
/// key does here. Flutter's `GlobalKey` also lets any code reach the element,
/// its context or its state from anywhere (`currentState`, `currentContext`);
/// genesis **refuses that** by design. A [GlobalKey] has no such members, and
/// the registry that maps a key to its element is internal to the owner. An
/// element is reached by walking from a root and a value by an inherited
/// lookup, never through a hidden side-channel.
///
/// There is no `LocalKey` layer: the local kinds extend `Key` directly, and
/// the global kinds extend [GlobalKey].
@immutable
abstract class Key {
  /// Constructs a [ValueKey] that matches on the equality of the given string.
  ///
  /// This is the ergonomic default for the overwhelmingly common string-keyed
  /// case (`key: const Key('counter')` is `ValueKey<String>('counter')`).
  const factory Key(String value) = ValueKey<String>;

  /// Const constructor for subclasses. The unnamed [Key] constructor is a
  /// factory, so subclasses chain to this instead (`: super.empty()`).
  @protected
  const Key.empty();
}

/// A [Key] backed by a [value] of type [T]; equal when both the runtime type
/// and the value are equal.
///
/// `ValueKey<int>(1)` and `ValueKey<num>(1)` are distinct — the type parameter
/// is part of identity — which is exactly the "no accidental cross-type
/// collision" guarantee a bare `Object` key cannot give.
class ValueKey<T> extends Key {
  /// Creates a key that delegates its identity to [value]'s `==`/`hashCode`.
  const ValueKey(this.value) : super.empty();

  /// The value this key matches on.
  final T value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is ValueKey<T> && other.value == value;
  }

  @override
  int get hashCode => Object.hash(runtimeType, value);

  @override
  String toString() {
    final valueString = T == String ? "<'$value'>" : '<$value>';
    return '[ValueKey<$T> $valueString]';
  }
}

/// A [Key] backed by the *identity* of [value]; equal only when both keys wrap
/// the identical (`identical`) object.
///
/// Use this when value equality is too coarse — two distinct objects that
/// compare equal by `==` must still be reconciled as separate children
/// (Flutter's classic example: keying list rows by the model object itself so
/// equal-looking entries stay distinct).
class ObjectKey extends Key {
  /// Creates a key that matches on the identity of [value].
  const ObjectKey(this.value) : super.empty();

  /// The object this key matches on by identity.
  final Object? value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is ObjectKey && identical(other.value, value);
  }

  @override
  int get hashCode => Object.hash(runtimeType, identityHashCode(value));

  @override
  String toString() {
    final type = value == null ? 'null' : value.runtimeType.toString();
    final id = value == null
        ? ''
        : '#${identityHashCode(value).toRadixString(16)}';
    return '[ObjectKey $type$id]';
  }
}

/// A [Key] that names one element in the whole tree of a `BuildOwner`.
///
/// A component with a `GlobalKey` that leaves one parent and appears under
/// another in the same flush keeps its `Element`, its `State` and its
/// subtree: nothing is disposed and nothing is initialized again. Each
/// element of the moved subtree is deactivated at the old place and activated
/// at the new one, and an element that watched a provider rebuilds against
/// the providers above its new place.
///
/// A component whose key nobody takes by the end of the flush is unmounted
/// like any other, and its key is free again.
///
/// One key names one place. A key used at two places in the tree at once is a
/// defect, and `BuildOwner.reportError` receives a `StateError` that names
/// them, in release too. When a parent places a key that another place holds
/// in the same flush, its build throws that error, and an `ErrorComponent`
/// stands where the error is held. When the first place was never built
/// again, the end of the flush finds the key at both, and nothing is put in
/// place.
///
/// When the build at a new place fails, the parent the element was taken from
/// gets it back in the same flush, with its state. An element that was still
/// on its way to a place whose build threw first is unmounted with its state.
///
/// A plain `GlobalKey()` is equal only to itself, so it must be created once
/// and kept, in a `State` field or a top-level variable, never in a `build`.
/// For a key that can be written where it is used, see [GlobalValueKey] and
/// [GlobalObjectKey].
///
/// A global key offers no lookup: there is no way to get the element, the
/// context or the state it names.
class GlobalKey extends Key {
  /// Creates a key that is equal only to itself.
  ///
  /// [debugLabel] appears in [toString] and has no other effect.
  GlobalKey({String? debugLabel}) : _debugLabel = debugLabel, super.empty();

  /// Const constructor for subclasses that define their own equality.
  @protected
  const GlobalKey.constructor() : _debugLabel = null, super.empty();

  final String? _debugLabel;

  @override
  String toString() {
    final label = _debugLabel == null ? '' : ' $_debugLabel';
    return '[GlobalKey#${identityHashCode(this).toRadixString(16)}$label]';
  }
}

/// A [GlobalKey] backed by a [value] of type [T]; equal when both the runtime
/// type and the value are equal.
///
/// The global counterpart of [ValueKey]: two keys built at different times
/// from equal values name the same element, so the key can be written where
/// it is used, `const GlobalValueKey('step/12')`. As with [ValueKey], the type
/// parameter is part of the identity: `GlobalValueKey<int>(1)` and
/// `GlobalValueKey<num>(1)` are distinct.
class GlobalValueKey<T> extends GlobalKey {
  /// Creates a global key that delegates its identity to [value]'s
  /// `==`/`hashCode`.
  const GlobalValueKey(this.value) : super.constructor();

  /// The value this key matches on.
  final T value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is GlobalValueKey<T> && other.value == value;
  }

  @override
  int get hashCode => Object.hash(runtimeType, value);

  @override
  String toString() {
    final valueString = T == String ? "<'$value'>" : '<$value>';
    return '[GlobalValueKey<$T> $valueString]';
  }
}

/// A [GlobalKey] backed by the *identity* of [value]; equal only when both
/// keys wrap the identical (`identical`) object.
///
/// The global counterpart of [ObjectKey]: use it to tie an element to one
/// object, such as a model object that the element shows wherever it is
/// placed. Two strings or two numbers that are equal are not always
/// identical, so key those with [GlobalValueKey].
class GlobalObjectKey extends GlobalKey {
  /// Creates a global key that matches on the identity of [value].
  const GlobalObjectKey(this.value) : super.constructor();

  /// The object this key matches on by identity.
  final Object value;

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is GlobalObjectKey && identical(other.value, value);
  }

  @override
  int get hashCode => Object.hash(runtimeType, identityHashCode(value));

  @override
  String toString() =>
      '[GlobalObjectKey ${value.runtimeType}'
      '#${identityHashCode(value).toRadixString(16)}]';
}
