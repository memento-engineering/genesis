/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'build_context.dart';
import 'component.dart';
import 'key.dart';
import 'multi_child.dart';
import 'stateful.dart';

/// Builds one child for each item of a list, and gives the same component
/// again for an item that is `==` to the last one with its identity. The child
/// of such an item is not built again.
///
/// ```dart
/// Sequence('alarms', children: [
///   Each(
///     alarms,
///     keyOf: (alarm) => alarm.id,
///     builder: (alarm, key) => Field('alarm', alarm.text, key: key),
///   ),
/// ])
/// ```
///
/// What is built for an item must depend on that item alone. A component that
/// [builder] returns reads anything else from its own context, and is then
/// built again when that changes. A new [builder] or [keyOf] drops nothing
/// that is kept, so a function may be written where the [Each] is built. To
/// change what is built for equal items, give the [Each] a new key.
///
/// An item changed in place is equal to itself, so its child is not built
/// again. Let the items be immutable values with an `==` of their own.
///
/// Something is kept only for the items of the last build that did not throw.
/// An item that left and comes back is built again. A child whose own build
/// threw keeps its stand-in for as long as its item stays equal.
///
/// Every item gets a child, whether or not anyone looks at it: this is not a
/// lazy list. An empty list shows nothing.
final class Each<T extends Object> extends StatefulComponent {
  /// Creates a component that builds one child for each of [items], optionally
  /// [key]ed.
  const Each(
    this.items, {
    required this.keyOf,
    required this.builder,
    super.key,
  });

  /// The items, in the order their children are shown.
  final List<T> items;

  /// The identity of an item among [items].
  ///
  /// Two items of one build with equal identities throw an [ArgumentError] in
  /// that build.
  final Object Function(T item) keyOf;

  /// Builds the child for an item. It must give the child the key it is
  /// handed, and it must depend on the item alone.
  ///
  /// The key is not checked. A child without it is matched by position, as
  /// under any parent with a list of children.
  final Component Function(T item, Key key) builder;

  @override
  State<Each<T>> createState() => _EachState<T>();
}

final class _EachState<T extends Object> extends State<Each<T>> {
  // What the last build that returned was made of, by the value of keyOf. A
  // build that throws leaves it as it was.
  Map<Object, ({T item, Component built})> _kept = const {};

  @override
  Component build(BuildContext context) {
    final Each(:items, :keyOf, :builder) = component;
    final next = <Object, ({T item, Component built})>{};
    for (final item in items) {
      final identity = keyOf(item);
      if (next.containsKey(identity)) {
        throw ArgumentError.value(
          identity,
          'keyOf',
          'Two items of one Each have this identity. Give each item its own',
        );
      }
      final last = _kept[identity];
      next[identity] = last != null && last.item == item
          ? last
          : (item: item, built: builder(item, ValueKey<Object>(identity)));
    }
    // A memo and no effect: it decides which components are made again, and
    // nothing outside this state reads it.
    // ignore: genesis_lint/no_effects_in_build
    _kept = next;
    return next.isEmpty
        ? const Fragment()
        : Fragment(children: [for (final entry in next.values) entry.built]);
  }
}
