import 'package:meta/meta.dart';

import 'component.dart';
import 'element.dart';
import 'error_component.dart';
import 'error_details.dart';

/// An element with exactly one child that shows nothing itself, and that
/// holds an error.
///
/// It owns the child. When the function that describes the child throws, and
/// when an error rises from beneath while the child is reconciled, it drops
/// the whole child, reports the error to `BuildOwner.reportError`, and puts
/// an [ErrorComponent] in the place of the child. Its rebuild has then
/// returned: nothing above it hears of the error, and nothing builds it again
/// because of it. Its next ordinary rebuild replaces the stand-in.
///
/// What the element runs outside [rebuildChild] is not held here. The hooks
/// of a state are such calls: their error leaves the element, for the nearest
/// element above that holds.
mixin HoldingElementMixin on Element {
  Element? _child;

  // Whether the function that describes the child threw in the last rebuild.
  bool _describingFailed = false;

  /// The one child this element holds, or null when it has none.
  @internal
  Element? get heldChild => _child;

  /// Whether this element holds errors. The default is true.
  ///
  /// The wrapper that a binding puts around its root answers false, so that a
  /// root that cannot mount still fails to mount.
  @protected
  bool get holdsFailures => true;

  /// Reconciles the child with the component that [describe] returns, and
  /// holds what either of the two throws.
  @protected
  void rebuildChild(Component Function() describe) {
    if (!holdsFailures) {
      _child = reconcileChild(_child, describe());
      return;
    }
    Component built;
    _describingFailed = false;
    try {
      built = describe();
    } catch (error, stackTrace) {
      _describingFailed = true;
      built = _standInFor(error, stackTrace);
    }
    try {
      _child = reconcileChild(_child, built);
    } catch (error, stackTrace) {
      built = _standInFor(error, stackTrace);
      _child = updateChild(null, built, 0);
    }
  }

  /// Reconciles [child] with [built] and returns the child to hold from now
  /// on. An override that does more with the child does it here, where an
  /// error is held.
  @protected
  Element? reconcileChild(Element? child, Component built) =>
      updateChild(child, built, 0);

  // Drops the child, so that the stand-in never updates it in place, and
  // reports [error].
  Component _standInFor(Object error, StackTrace stackTrace) {
    final chain = describeElementChain(this, parentOf(this));
    TreeErrorDetails report(Object error, StackTrace stackTrace) {
      final details = TreeErrorDetails(
        exception: error,
        stack: stackTrace,
        context: 'building ${chain.first}',
        elements: chain,
      );
      owner!.fileError(details);
      return details;
    }

    final child = _child;
    _child = null;
    (Object, StackTrace)? announcing;
    if (child != null) {
      try {
        dropFailedChild(this, child);
      } catch (error, stackTrace) {
        // Outside a flush a drop is announced, and the callback may throw.
        // The child is dropped by then.
        announcing = (error, stackTrace);
      }
    }
    final details = report(error, stackTrace);
    if (announcing case (final error, final stackTrace)) {
      report(error, stackTrace);
    }
    return ErrorComponent(details);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

/// Package-internal: whether the last build of [element] threw and [element]
/// holds that error, so that the build may not have reached all its lookups.
///
/// False when the error it holds rose from beneath: its own build returned.
@internal
bool holdsErrorOfItsOwnBuild(Element element) =>
    element is HoldingElementMixin && element._describingFailed;
