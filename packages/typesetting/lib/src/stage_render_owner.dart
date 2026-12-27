import 'dart:convert';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:meta/meta.dart';

import 'ansi_encoder.dart';
import 'cell_grid.dart';
import 'frame_record.dart';
import 'rect.dart';
import 'render_region.dart';
import 'text.dart';

/// Holds the render tree of one [Stage]: its surface, what in it is out of
/// date, and the record of its last frame.
///
/// A stage's element creates it and registers it with the `TreeBinding`,
/// whose frame calls it twice. In the render step, [flush] brings the
/// regions' children up to date and, if the flow changed shape, lays the
/// regions out again from the stage down. In the paint step, [paint] paints
/// the dirty regions parent first, swaps the buffers, writes the minimal ANSI
/// payload to the sink and records a [FrameRecord].
///
/// Each region paints at most once per frame. A dirty region that an
/// ancestor's subtree paint already reached in this step, or that stands
/// beneath an ancestor whose subtree paint completed in this step, is not
/// painted again, and still counts as repainted in the frame's record.
///
/// A repaint or a relayout asked for while the stage paints, by a painter,
/// by the sink or by `onFrame`, is not dropped: it is served by one
/// follow-up frame, into which every such request coalesces. When the frame
/// throws, or when an error is reported in it and it is itself the follow-up
/// of a frame that reported one, it gets no follow-up. The request then stays
/// owed until something else asks for a frame.
///
/// When a step throws, the binding reports the error to the build owner,
/// through `BuildOwner.reportError`, and the frame goes on. Regions the
/// paint step had not reached stay dirty and an unfinished relayout stays
/// owed, and both are served by the next frame that runs: they ask for none
/// themselves. A region whose own paint threw counts as attempted and is not
/// retried.
///
/// While the stage is out of the element tree it is neither laid out nor
/// painted.
class StageRenderOwner extends RenderOwner {
  /// Creates the owner of a stage of [width] by [height] cells that writes
  /// to [sink] and reports to [onFrame] each frame whose sink write did not
  /// throw.
  StageRenderOwner({
    required int width,
    required int height,
    required Sink<List<int>> sink,
    void Function(FrameRecord frame)? onFrame,
  }) : grid = CellGrid(width, height),
       _sink = sink,
       _onFrame = onFrame;

  final Sink<List<int>> _sink;
  final void Function(FrameRecord frame)? _onFrame;

  /// The double-buffered surface.
  final CellGrid grid;

  /// The stateless encoder for payloads and full-redraw baselines.
  final AnsiEncoder encoder = const AnsiEncoder();

  // Regions that wait for a paint.
  final Set<RenderRegion> _dirty = Set.identity();

  FrameRecord? _lastFrame;

  // How many frames were recorded: the index of the next record.
  int _frameCount = 0;

  bool _needsLayout = true;
  bool _rectChanged = false;
  bool _renderFailed = false;
  // Whether the running frame has decided its layout, so a relayout asked
  // for from now on is for a later frame.
  bool _pastLayout = false;
  // Whether a relayout was asked for after this frame decided its layout.
  bool _lateRelayout = false;
  // Whether the running frame is one this stage records, also when no
  // region is dirty: something was built beneath it, or it was laid out.
  bool _takesFrame = false;
  bool _painted = false;
  int _flushCount = 0;
  List<Element> _rebuilt = const [];

  /// Package-internal: throws when the stage stands where no stage may.
  /// Called in every render step, once the build has settled where a
  /// `GlobalKey` put the stage.
  @internal
  void Function()? checkPlace;

  /// The record of the last frame; null until a frame was recorded.
  ///
  /// It is kept before the bytes go to the sink, so a sink or an `onFrame`
  /// that throws leaves the record of that frame here.
  FrameRecord? get lastFrame => _lastFrame;

  /// The number of frames this stage took part in after frame 0.
  int get flushCount => _flushCount;

  /// Whether the stage has something to lay out or paint: a region that
  /// waits for its paint, a relayout that is owed, or a frame to record for
  /// a build beneath it. A repaint asked for during the paint step that the
  /// same step still served leaves nothing owed. False while the stage is
  /// out of the element tree.
  @override
  bool get needsPaint =>
      hasActiveRoot && (_takesFrame || _needsLayout || _dirty.isNotEmpty);

  /// Adds [object] to the dirty regions. Called by
  /// `RenderObject.markNeedsPaint`.
  @override
  void requestPaint(RenderObject object) {
    final region = object as RenderRegion;
    _dirty.add(region);
    _markedInPaint?.add(region);
    // Its flow changed shape while it was in no stage.
    if (region.takeOwedRelayout()) _oweRelayout();
    super.requestPaint(object);
  }

  /// Says that the flow changed shape, so the next frame lays the regions
  /// out again from the stage down. Called by
  /// [RenderRegion.markNeedsLayout].
  void scheduleRelayout() {
    _oweRelayout();
    final root = this.root;
    // A relayout takes a frame of its own, like a repaint.
    if (root != null) super.requestPaint(root);
  }

  void _oweRelayout() {
    _needsLayout = true;
    if (_pastLayout) _lateRelayout = true;
  }

  /// Notes that layout moved or resized a region, so the stage repaints and
  /// the cells that region left are cleared. Called by
  /// [RenderRegion.layout].
  void noteRectChanged() {
    _rectChanged = true;
  }

  // Regions whose paint began in the running paint step; null outside it.
  Set<RenderRegion>? _paintedInPaint;

  // The rects the running paint step repainted; null outside it.
  Set<Rect>? _repaintedInPaint;

  // Regions whose repaint was asked for after the running paint step began;
  // null outside it.
  Set<RenderRegion>? _markedInPaint;

  /// Notes that the paint of [region] is about to run. Called by
  /// [RenderRegion.paintSubtree] for itself and for each child just before
  /// that child's `paintSubtree` runs.
  ///
  /// During this stage's paint step, the first note of a dirty [region]
  /// takes it out of the dirty regions, before it paints, so a repaint asked
  /// for during or after its paint stays owed, and its rect counts as
  /// repainted in this frame. Later notes of the same region in the same
  /// step do nothing. Outside the paint step this does nothing.
  void notePainting(RenderRegion region) {
    final painted = _paintedInPaint;
    if (painted == null || !identical(region.owner, this)) return;
    if (!painted.add(region)) return;
    if (_dirty.remove(region)) _repaintedInPaint!.add(region.rect);
  }

  // A build beneath the stage takes a frame of the stage, with a record of
  // its own, also when no region changed.
  @override
  void rebuiltBeneath(RenderObject above) {
    _takesFrame = true;
  }

  /// The render step: brings the children of the regions up to date, then
  /// lays the regions out again if the flow changed shape.
  @override
  void flush(List<Element> rebuilt) {
    _pastLayout = false;
    _lateRelayout = false;
    _rebuilt = rebuilt;
    _renderFailed = true;
    _takesFrame = false;
    try {
      super.flush(rebuilt);
      _layOut();
      _renderFailed = false;
    } finally {
      _pastLayout = true;
    }
  }

  // Lays the regions out from the stage down, if the flow changed shape.
  void _layOut() {
    final root = this.root;
    if (root == null || !hasActiveRoot) return;
    // Throws while the stage stands inside another stage: it is neither
    // laid out nor painted there.
    checkPlace?.call();
    _pastLayout = true;
    if (_needsLayout) {
      _takesFrame = true;
      _needsLayout = false;
      try {
        (root as RenderRegion).layout(
          Rect.fromLTWH(0, 0, grid.width, grid.height),
        );
      } catch (_) {
        // The relayout did not finish: it stays owed.
        _needsLayout = true;
        rethrow;
      }
      // A region moved, so the cells it left must be cleared. The note
      // outlives a layout that threw: the layout that serves it finds the
      // rects in place already.
      if (_rectChanged) {
        _rectChanged = false;
        requestPaint(root);
      }
    }
  }

  /// A [Text] that says what the tree was doing and the first line of the
  /// exception's text, such as `building Counter#4: Bad state: no value`.
  ///
  /// It is one line, cut to the width as any [Text] is. An exception that
  /// throws when it is asked for its text is named by its type.
  @override
  @protected
  Component buildErrorComponent(TreeErrorDetails details) {
    final exception = details.exception;
    String text;
    try {
      text = exception.toString();
    } catch (_) {
      // An answer that throws would cost more of the tree than the failed part.
      text = '${exception.runtimeType}';
    }
    final message = const LineSplitter().convert(text).firstOrNull ?? '';
    final context = details.context;
    return Text(context == null ? message : '$context: $message');
  }

  @override
  @protected
  void performPaint(RenderObject root) {
    // This paint step cannot serve a relayout that came after the layout.
    // Asked for again here, it counts as asked for too late for this frame.
    if (_lateRelayout) super.requestPaint(root);
    _takesFrame = false;
    final first = !_painted;
    _painted = true;
    if (!first) _flushCount++;
    // A render step that threw left the regions half placed. Nothing is
    // painted over that; what is dirty stays dirty for the next frame.
    if (_renderFailed) return;
    // Parents first, so every ancestor is handled before what stands beneath
    // it. Each region leaves the dirty set just before its own paint runs,
    // whether this loop paints it or an ancestor's subtree paint reaches it
    // first, so a throw leaves the regions not yet reached dirty, while the
    // region that threw counts as attempted. Each region paints at most once
    // per frame:
    // - a region whose paint began in this step is skipped; a repaint it
    //   asked for since then stays owed;
    // - a dirty region beneath an ancestor whose subtree paint completed in
    //   this step, or that was itself covered, is covered by that paint and
    //   counts as repainted, unless its repaint was asked for during this
    //   step: it may have painted already, so it stays owed.
    final dirty = List<RenderRegion>.of(_dirty)
      ..sort((a, b) {
        final byDepth = a.depth.compareTo(b.depth);
        return byDepth != 0 ? byDepth : a.ordinal.compareTo(b.ordinal);
      });
    final painted = Set<RenderRegion>.identity();
    final served = Set<RenderRegion>.identity();
    final marked = Set<RenderRegion>.identity();
    final repainted = <Rect>{};
    _paintedInPaint = painted;
    _repaintedInPaint = repainted;
    _markedInPaint = marked;
    try {
      for (final region in dirty) {
        if (painted.contains(region)) continue;
        if (!_dirty.contains(region)) continue;
        if (!identical(region.owner, this)) {
          // It left this stage since it was marked.
          _dirty.remove(region);
          continue;
        }
        if (!region.isPlaced) {
          // It joined after this frame's render step. It stays dirty, and
          // the next frame places it before it paints.
          super.requestPaint(region);
          continue;
        }
        if (_hasServedAncestor(region, served)) {
          if (marked.contains(region)) continue;
          _dirty.remove(region);
          served.add(region);
          repainted.add(region.rect);
          continue;
        }
        _dirty.remove(region);
        painted.add(region);
        repainted.add(region.rect);
        try {
          region.paintSubtree(grid);
        } catch (_) {
          // The paint blanked cells of regions it then did not reach. They
          // are owed, whether or not they were dirty; the one that threw
          // counts as attempted.
          _owePaintBeneath(region, painted);
          rethrow;
        }
        served.add(region);
      }
    } finally {
      _paintedInPaint = null;
      _repaintedInPaint = null;
      _markedInPaint = null;
    }
    // Swap, encode, emit, record.
    final changes = grid.swap();
    final bytes = encoder.encodeBytes(changes);
    final frame = FrameRecord(
      index: _frameCount,
      rebuilt: first ? const [] : _rebuilt,
      repainted: repainted,
      changes: changes,
      bytes: bytes,
    );
    _frameCount++;
    _lastFrame = frame;
    if (bytes.isNotEmpty) _sink.add(bytes);
    _onFrame?.call(frame);
  }

  // Adds every region beneath [region] whose paint did not begin in this
  // step to the dirty regions, without asking for a frame.
  void _owePaintBeneath(RenderRegion region, Set<RenderRegion> painted) {
    for (final child in region.regions) {
      if (!painted.contains(child)) _dirty.add(child);
      _owePaintBeneath(child, painted);
    }
  }

  // Whether a region above [region] is in [served]: its subtree paint
  // completed in this step, or it was itself covered.
  bool _hasServedAncestor(RenderRegion region, Set<RenderRegion> served) {
    for (var above = region.parent; above != null; above = above.parent) {
      if (served.contains(above)) return true;
    }
    return false;
  }
}
