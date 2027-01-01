import 'package:meta/meta.dart';

import 'component.dart';
import 'element.dart';
import 'error_component.dart';
import 'error_details.dart';
import 'render_tree.dart';

/// An element with exactly one child that shows nothing itself, and that
/// holds an error.
///
/// It owns the child. When the function that describes the child throws, and
/// when an error rises from beneath while the child is reconciled, it drops
/// the whole child, reports the error to `BuildOwner.reportError`, and puts a
/// stand-in in the place of the child: what `RenderOwner.buildErrorComponent`
/// of the renderer above returns, or an [ErrorComponent] where no renderer is
/// above or where this element stands beneath a stand-in itself. Its rebuild
/// has then returned: nothing above it hears of the error, and nothing builds
/// it again because of it. Its next ordinary rebuild drops the stand-in and
/// mounts the child fresh.
///
/// When a `GlobalKey` moves it under another renderer, it drops the stand-in
/// and asks that renderer for one with the details it reported. It does not
/// build again for that, and reports nothing. An element that the move marks
/// for a rebuild leaves the answer to that rebuild.
///
/// A renderer that throws instead of returning a stand-in is not held here:
/// that error leaves the element as the error of a hook does. So does the
/// error of a stand-in that cannot mount, after at most one more was tried.
///
/// What the element runs outside [rebuildChild] is not held here. The hooks
/// of a state are such calls: their error leaves the element, for the nearest
/// element above that holds.
mixin HoldingElementMixin on Element implements SettlesAfterMove {
  Element? _child;

  // Whether the function that describes the child threw in the last rebuild.
  bool _describingFailed = false;

  // What the child stands for while it is a stand-in, also while it is being
  // mounted: the report, and the render owner that answered, or null when none
  // was asked.
  ({TreeErrorDetails details, RenderOwner? answeredBy})? _standIn;

  // The report a stand-in is owed for, from a move that let go of the last one
  // until another is mounted.
  TreeErrorDetails? _owedFor;

  /// The one child this element holds, or null when it has none.
  @internal
  Element? get heldChild => _child;

  /// Whether this element holds errors. The default is true.
  ///
  /// The wrapper that a binding puts around its root answers false, so that a
  /// root that cannot mount still fails to mount.
  @protected
  bool get holdsFailures => true;

  @override
  @internal
  bool get holdsOwnError => _describingFailed;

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
    _owedFor = null;
    try {
      built = describe();
    } catch (error, stackTrace) {
      _describingFailed = true;
      built = _standInFor(error, stackTrace);
    }
    try {
      if (_standIn != null && !_describingFailed) {
        // Dropped and never updated in place, whatever the child is now.
        _standIn = null;
        final standIn = _child;
        _child = null;
        if (standIn != null) deactivateChild(standIn);
      }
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

  // Drops the child, so that the stand-in never updates it in place, reports
  // [error], and returns the stand-in. What the renderer above throws when it
  // is asked for one is not caught.
  Component _standInFor(Object error, StackTrace stackTrace) {
    _standIn = null;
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
    return _askForStandIn(details);
  }

  // Beneath a stand-in the renderer is not asked again: one whose answer
  // always fails would be asked without end.
  Component _askForStandIn(TreeErrorDetails details) {
    final renderer = _standsBeneathStandIn(this)
        ? null
        : renderOwnerAbove(this);
    final standIn = errorComponentFrom(renderer, details);
    _standIn = (details: details, answeredBy: renderer);
    return standIn;
  }

  /// Package-internal: lets go of a stand-in that another renderer gave than
  /// the one this element stands under now, and returns what asks the new one.
  @internal
  @override
  void Function()? placeTaken() {
    if (_owedFor == null) {
      final standIn = _standIn;
      if (standIn == null) return null;
      // A stand-in above the render root took the whole tree along, renderer
      // and all, so what that renderer answered stays.
      final answeredBy = standIn.answeredBy;
      final same = answeredBy == null
          ? _standsBeneathStandIn(this) || renderOwnerAbove(this) == null
          : !_standsBeneathStandIn(this, inRenderTree: true) &&
                standsUnderRenderOwner(this, answeredBy);
      if (same) return null;
      _owedFor = standIn.details;
      _standIn = null;
      final child = _child;
      _child = null;
      if (child != null) dropFailedChild(this, child);
    }
    return _settleOwedStandIn;
  }

  // A rebuild that came first has settled it, and one that is owed will: a
  // state and a provider are always built again at a new place, and so is what
  // read an inherited value. While this throws it stays owed, for the next
  // parent that takes this element.
  void _settleOwedStandIn() {
    final details = _owedFor;
    if (details == null || !active || dirty) return;
    final standIn = _askForStandIn(details);
    try {
      _child = reconcileChild(null, standIn);
    } catch (error, stackTrace) {
      _child = updateChild(null, _standInFor(error, stackTrace), 0);
    }
    _owedFor = null;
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

// Whether an element above [element] holds a stand-in, which [element] is then
// a part of. With [inRenderTree], only up to the root of the render tree that
// [element] stands in.
bool _standsBeneathStandIn(Element element, {bool inRenderTree = false}) {
  for (var above = parentOf(element); above != null; above = parentOf(above)) {
    if (above is HoldingElementMixin && above._standIn != null) return true;
    if (inRenderTree && isRenderTreeRoot(above)) return false;
  }
  return false;
}

/// Package-internal: whether the last build of [element] threw and [element]
/// holds that error, so that the build may not have reached all its lookups.
///
/// False when the error it holds rose from beneath: its own build returned.
@internal
bool holdsErrorOfItsOwnBuild(Element element) =>
    element is HoldingElementMixin && element._describingFailed;
