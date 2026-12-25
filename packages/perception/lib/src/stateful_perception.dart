import 'package:genesis_tree/genesis_tree.dart';
import 'package:meta/meta.dart';

import 'perception_context.dart';

/// A configuration whose element owns mutable [PerceptionState] — the
/// perception-domain face of the tree composition layer's [StatefulComponent].
abstract class StatefulPerception extends StatefulComponent {
  /// Creates a stateful perception, optionally [key]ed.
  const StatefulPerception({super.key});

  /// Creates the mutable state for an element of this perception.
  @override
  PerceptionState<StatefulPerception> createState();

  @override
  StatefulPerceptionElement createElement() => StatefulPerceptionElement(this);
}

/// Mutable state owned by a [StatefulPerceptionElement] — the perception
/// face of the tree composition layer's [State], with the domain vocabulary
/// layered on:
///
/// - [perception] — domain alias of [State.component];
/// - [perceived] — domain alias of the tree setState-analogue
///   ([State.setState]);
/// - [context] — the handle, upgraded to [PerceptionContext].
abstract class PerceptionState<T extends StatefulPerception> extends State<T> {
  /// Domain alias of [State.component]: the current [StatefulPerception]
  /// configuration of the owning element.
  T get perception => component;

  /// The owning element's capability handle, upgraded to
  /// [PerceptionContext]: a separate object, never the element itself;
  /// throws [StateError] when used while the element is inactive or after it
  /// unmounts (except `mounted`).
  @override
  PerceptionContext get context => super.context as PerceptionContext;

  /// Describes the child subtree for the current configuration and state.
  /// [context] is the element's [PerceptionContext] capability handle.
  @override
  Component build(covariant PerceptionContext context);

  /// Domain alias of the tree setState-analogue ([State.setState]): applies
  /// [fn], then marks the owning element as needing harvest.
  void perceived(VoidCallback fn) => setState(fn);
}

/// Mounted element for [StatefulPerception]: tree's [StatefulElement] with
/// the capability handle upgraded to [PerceptionContext] and the state
/// surfaced as [PerceptionState].
class StatefulPerceptionElement extends StatefulElement {
  /// Creates the element and its [PerceptionState] for [component].
  StatefulPerceptionElement(StatefulPerception super.component);

  PerceptionContext? _handle;

  @override
  PerceptionContext get context =>
      _handle ??= createPerceptionContext(super.context);

  /// The state, typed as [PerceptionState]. `@protected` (mirrors
  /// [StatefulElement.state]): subclass/test access only, never external.
  @protected
  @override
  PerceptionState<StatefulPerception> get state =>
      super.state as PerceptionState<StatefulPerception>;
}
