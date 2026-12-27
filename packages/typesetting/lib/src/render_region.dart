import 'package:genesis_tree/rendering.dart';
import 'package:meta/meta.dart';

import 'cell.dart';
import 'cell_grid.dart';
import 'rect.dart';
import 'stage_render_owner.dart';

/// A render object of the cell renderer: a region of a [CellGrid] that knows
/// where it is ([rect]) and paints its own cells.
///
/// [Box], [Text] and [Stage] each create one. The regions of a stage make its
/// render tree: a region's [children] are the regions directly beneath it, in
/// the order of the components that created them, whatever other components
/// stand between.
///
/// Layout is a minimal flow: the parent assigns [rect] from the top down with
/// [layout], and a child reports the rows it takes with [flowHeight]. It is
/// placement and not negotiation: there is no constraints protocol.
abstract class RenderRegion extends RenderObject {
  static int _nextOrdinal = 0;

  /// The order in which regions were created, which breaks ties between
  /// regions of one depth when a stage paints them.
  @internal
  final int ordinal = _nextOrdinal++;

  Rect _rect = Rect.zero;
  List<RenderRegion> _regions = const [];

  // Where this region last placed each of its children. A child that a
  // GlobalKey moved to another stage may be laid out there before this
  // region hears that it left, so its own rect no longer says what this
  // region showed.
  final Map<RenderRegion, Rect> _placed = Map.identity();

  /// The cells this region paints into, assigned by its parent during
  /// layout. [Rect.zero] before the first layout.
  Rect get rect => _rect;

  /// The rows this region takes when its parent stacks it.
  int get flowHeight;

  /// The regions directly beneath this one, in order.
  List<RenderRegion> get regions => _regions;

  StageRenderOwner? get _stage => owner as StageRenderOwner?;

  /// A region stands beneath a region.
  @override
  @protected
  bool acceptsChild(RenderObject child) => child is RenderRegion;

  /// A region that joined is painted at its new place, a region that left
  /// had cells this one paints over again, and either way the flow below
  /// this region has another shape.
  @override
  @protected
  @mustCallSuper
  void childrenChanged() {
    final before = _regions;
    final after = List<RenderRegion>.unmodifiable(
      children.cast<RenderRegion>(),
    );
    _regions = after;
    for (final region in after) {
      if (before.contains(region)) continue;
      // Until this region places it, it is painted at the rect it brought.
      _placed.putIfAbsent(region, () => region._rect);
      region.markNeedsPaint();
    }
    var cellsLeft = false;
    for (final region in before) {
      if (after.contains(region)) continue;
      final placed = _placed.remove(region);
      if (placed != null && !placed.isEmpty) cellsLeft = true;
    }
    if (cellsLeft) markNeedsPaint();
    markNeedsLayout();
  }

  /// Says that the flow changed shape, so the stage lays its regions out
  /// again in the next frame. A region that is in no stage remembers it, and
  /// the stage that takes it lays out.
  void markNeedsLayout() {
    final stage = _stage;
    if (stage != null) {
      stage.scheduleRelayout();
      return;
    }
    _relayoutOwed = true;
    // Counts as a change, so the stage that takes this region hears of it.
    markNeedsPaint();
  }

  /// Whether every region above this one has taken the region beneath it
  /// into its list. False for a region that joined the stage after the
  /// render step of the running frame: it has no place yet, so the stage
  /// paints it in the next frame.
  @internal
  bool get isPlaced {
    for (var region = this; ;) {
      final above = region.parent;
      if (above is! RenderRegion) return true;
      if (!above._placed.containsKey(region)) return false;
      region = above;
    }
  }

  // Whether a relayout was asked for while this region was in no stage.
  bool _relayoutOwed = false;

  /// Whether a relayout was asked for while this region was in no stage,
  /// which this call forgets. Called by the stage that takes the region.
  @internal
  bool takeOwedRelayout() {
    final owed = _relayoutOwed;
    _relayoutOwed = false;
    return owed;
  }

  /// Places this region at [newRect] and lays out its children with
  /// [performLayout]. A region whose rect changes is painted again.
  void layout(Rect newRect) {
    final above = parent;
    if (above is RenderRegion) above._placed[this] = newRect;
    if (newRect != _rect) {
      _rect = newRect;
      _stage?.noteRectChanged();
      markNeedsPaint();
    }
    performLayout();
  }

  /// Places the [regions] inside [rect]. A leaf does nothing.
  @protected
  void performLayout() {}

  /// Paints this region's own cells into the back buffer of [grid], touching
  /// only cells inside [rect]; children paint themselves.
  ///
  /// It must paint the whole rect the same way each time: the double buffer
  /// turns an identical repaint into zero emitted bytes.
  void paint(CellGrid grid);

  /// Paints this region, then the regions beneath it, parent first, so a
  /// container that blanks its rect never erases what its children painted.
  /// Called by the stage's paint step.
  ///
  /// An override must still paint this region's whole subtree: when it
  /// returns, the stage counts every dirty region beneath as painted by it
  /// and does not paint that region again in the same frame. This holds
  /// whether or not the override calls `super`.
  ///
  /// Each region is also reported to its stage just before its own
  /// `paintSubtree` runs: by its parent's subtree paint, and again by
  /// itself. That report takes the region out of the dirty set before it
  /// paints, so a repaint it requests while painting gets a follow-up frame,
  /// and a region whose own paint throws inside an ancestor's subtree paint
  /// counts as attempted and is not retried.
  void paintSubtree(CellGrid grid) {
    _stage?.notePainting(this);
    paint(grid);
    for (final region in _regions) {
      _stage?.notePainting(region);
      region.paintSubtree(grid);
    }
  }

  /// Blanks every cell of [rect] in [grid]: the start of a paint that leaves
  /// no stale glyph behind.
  @protected
  void clearRect(CellGrid grid) {
    for (var y = _rect.top; y < _rect.bottom; y++) {
      for (var x = _rect.left; x < _rect.right; x++) {
        grid.set(x, y, Cell.blank);
      }
    }
  }
}
