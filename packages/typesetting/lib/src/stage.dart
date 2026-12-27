import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:meta/meta.dart';

import 'ansi_encoder.dart';
import 'cell_grid.dart';
import 'frame_record.dart';
import 'rect.dart';
import 'render_region.dart';
import 'stage_render_owner.dart';

/// The root of a terminal surface: [width] by [height] cells that emit ANSI
/// bytes to [sink], with the regions of its [children] stacked top to
/// bottom, full width.
///
/// A stage is painted by the frame of a `TreeBinding`, so its tree is
/// mounted through one:
///
/// ```dart
/// final binding = TreeBinding();
/// binding.attachRoot(Stage(width: 80, height: 24, sink: stdout, children: [
///   // Box, Text, and components that build to them
/// ]));
/// // Frame 0 is painted. From here, a change paints in the next frame.
/// ```
///
/// A stage need not be the root component: it can stand below providers and
/// other components, and one binding serves any number of stages, each with
/// its own sink. A stage cannot stand inside another stage: mounting one
/// there throws a [StateError], and a stage that a `GlobalKey` moves there
/// is not painted: each frame reports the error to `BuildOwner.reportError`.
///
/// Write-only: the stage emits diff payloads and nothing else. It does not
/// clear the screen, park the cursor or query the terminal; screen setup and
/// teardown belong to the embedder.
class Stage extends RenderComponent {
  /// Creates the configuration of a surface.
  const Stage({
    required this.width,
    required this.height,
    required this.sink,
    this.children = const [],
    this.onFrame,
    super.key,
  });

  /// The width of the surface in columns, fixed for the life of the stage.
  final int width;

  /// The height of the surface in rows, fixed for the life of the stage.
  final int height;

  /// Receives the UTF-8 ANSI payload of every frame that is not empty. The
  /// stage keeps the sink it was mounted with.
  final Sink<List<int>> sink;

  /// The child configurations: render components and components that build
  /// to them.
  final List<Component> children;

  /// Called with each [FrameRecord] after the record is kept and its payload
  /// is written to [sink].
  ///
  /// The stage keeps only the last record, so pass the `add` of a list to
  /// collect more.
  ///
  /// It is not called for a frame whose sink threw: the record of that frame
  /// is in [StageElement.lastFrame] until the next frame is recorded.
  ///
  /// The stage keeps the observer it was mounted with.
  final void Function(FrameRecord frame)? onFrame;

  @override
  StageElement createElement() => StageElement(this);

  @override
  RenderStage createRenderObject(BuildContext context) => RenderStage(height);

  @override
  void updateRenderObject(BuildContext context, RenderStage object) {
    // A rebuilt stage is laid out and painted again in the same frame.
    object
      ..markNeedsLayout()
      ..markNeedsPaint();
  }
}

/// The mounted element of a [Stage]: the root of one render tree.
///
/// The surface ([grid], [encoder]) and the record of its last frame
/// ([lastFrame], with [flushCount]) are reachable from here for tests and
/// tools.
class StageElement extends RenderElement {
  /// Creates the element for [component].
  StageElement(Stage super.component);

  Stage get _stage => component as Stage;

  StageRenderOwner? _renderOwner;
  List<Element> _children = const [];

  StageRenderOwner get _owned {
    final renderOwner = _renderOwner;
    if (renderOwner == null) {
      throw StateError('StageElement used before mount().');
    }
    return renderOwner;
  }

  /// The double-buffered surface, so tests and tools can read the front
  /// buffer and compute full-redraw baselines.
  CellGrid get grid => _owned.grid;

  /// The encoder that produces the emitted payloads, and the full-redraw
  /// baseline through [AnsiEncoder.fullRedrawBytes].
  AnsiEncoder get encoder => _owned.encoder;

  /// The record of the last frame; null until a frame was recorded.
  ///
  /// It is kept before the bytes go to the sink, so a sink or an `onFrame`
  /// that throws leaves the record of that frame here.
  FrameRecord? get lastFrame => _owned.lastFrame;

  /// The number of frames this stage took part in after frame 0.
  int get flushCount => _owned.flushCount;

  /// The region this element created, for tests and tools.
  @visibleForTesting
  RenderStage get region => renderObject as RenderStage;

  /// A stage is the root of a render tree of its own.
  ///
  /// Throws [StateError] when the stage stands inside another stage.
  @override
  @protected
  StageRenderOwner createRenderOwner() {
    _checkNotNested();
    return _renderOwner = StageRenderOwner(
      width: _stage.width,
      height: _stage.height,
      sink: _stage.sink,
      onFrame: _stage.onFrame,
    )..checkPlace = _checkNotNested;
  }

  void _checkNotNested() {
    final above = enclosingRenderObject();
    if (above is RenderRegion) {
      throw StateError(
        'A Stage cannot stand inside another Stage: it found a '
        '${above.runtimeType} above it. A stage is the root of a surface; '
        'put a Box where a region inside a stage is meant.',
      );
    }
  }

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    _reconcile();
    super.performRebuild();
  }

  @override
  @mustCallSuper
  void activate() {
    super.activate();
    // Where a GlobalKey put the stage is judged in the render step, not
    // here: the component above it may be about to be replaced, and with it
    // this stage. Back in the tree, perhaps with another flow beneath it.
    _renderOwner?.scheduleRelayout();
  }

  void _reconcile() {
    _children = updateChildren(_children, _stage.children);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    for (final child in _children) {
      visitor(child);
    }
  }

  @override
  void forgetChild(Element child) {
    // A new list: a reconcile may be reading the old one.
    _children = [
      for (final held in _children)
        if (!identical(held, child)) held,
    ];
    super.forgetChild(child);
  }
}

/// The region of a [Stage]: the whole surface, with its children stacked
/// top to bottom, full width.
class RenderStage extends RenderRegion {
  /// Creates the region of a surface of [height] rows.
  RenderStage(this.height);

  /// The height of the surface in rows.
  final int height;

  @override
  int get flowHeight => height;

  /// Stacks the children top to bottom, full width, each taking the rows its
  /// [RenderRegion.flowHeight] reports. Children past the bottom edge are
  /// clipped by the grid.
  @override
  void performLayout() {
    var y = rect.top;
    for (final region in regions) {
      region.layout(Rect.fromLTWH(rect.left, y, rect.width, region.flowHeight));
      y += region.flowHeight;
    }
  }

  /// The stage's own cells are the background: blank.
  @override
  void paint(CellGrid grid) => clearRect(grid);
}
