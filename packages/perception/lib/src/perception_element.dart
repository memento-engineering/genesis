import 'package:genesis_tree/genesis_tree.dart';

import 'field.dart';
import 'perception.dart';
import 'perception_context.dart';

/// Mounted, live node in the perception tree — `PerceptionElement extends
/// Element`.
///
/// Identity, lifecycle, keyed reconciliation, dirtiness, and the rebuild hook
/// are all inherited from the tree spine; this class adds the measurement
/// domain's vocabulary on top:
///
/// - [perception] — the domain view of [component];
/// - [perceptionId] — the domain alias of [elementId];
/// - [markNeedsHarvest] — the domain alias of the tree rebuild-marking, and
///   the single domain override point: tree-core invalidation
///   ([markNeedsRebuild], e.g. provider `dependencyChanged`) funnels through
///   it, so subclasses observing harvest scheduling override one method;
/// - [context] — the capability handle, upgraded to [PerceptionContext].
///
/// This element deliberately does NOT implement [PerceptionContext]: making
/// the element its own context re-commits Flutter's Element≡BuildContext sin,
/// and genesis sheds it.
abstract class PerceptionElement extends Element {
  /// Creates an element configured by [perception].
  PerceptionElement(Perception super.component);

  /// The current [Perception] configuration — the domain view of [component].
  Perception get perception => component as Perception;

  /// Domain alias of [elementId]: stable id for this mounted element,
  /// assigned at mount and never changing during the element's lifetime.
  String get perceptionId => elementId;

  PerceptionContext? _handle;

  /// The capability handle for this element, upgraded with the perception
  /// capabilities. Lazily wraps the canonical tree handle once; never the
  /// element itself.
  @override
  PerceptionContext get context =>
      _handle ??= createPerceptionContext(super.context);

  /// Funnel override: tree-core invalidation routes through the domain
  /// vocabulary, so overriding [markNeedsHarvest] observes every scheduling
  /// path (direct harvest marking and provider invalidation alike).
  @override
  void markNeedsRebuild() => markNeedsHarvest();

  /// Marks this element dirty so the next `PerceptionOwner.flushHarvest`
  /// re-runs its rebuild hook — delegates to the tree rebuild-marking
  /// ([Element.markNeedsRebuild]). On an inactive element nothing is
  /// scheduled, but the mark is kept, and the element is filed for harvest if
  /// another parent takes it by its [GlobalKey]. On an unmounted element it
  /// does nothing.
  void markNeedsHarvest() => super.markNeedsRebuild();

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    visitChildren((child) {
      if (child is FieldElement) {
        child.field.debugFillProperties(properties);
      }
    });
  }

  @override
  List<Diagnosticable> debugDescribeChildren() {
    final children = <Diagnosticable>[];
    visitChildren((child) {
      if (child is! FieldElement) {
        children.add(child);
      }
    });
    return children;
  }
}
