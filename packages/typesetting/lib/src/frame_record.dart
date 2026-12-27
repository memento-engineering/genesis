import 'package:genesis_tree/genesis_tree.dart';

import 'cell.dart';
import 'rect.dart';

/// Everything recorded about one frame of a stage: the per-frame instrumentation
/// surface (rebuilt elements, repainted rects, cells changed, bytes emitted)
/// for tests and ops.
///
/// A stage keeps only its last record, in `StageElement.lastFrame`.
/// `Stage.onFrame` collects more than the last one.
///
/// `onFrame` is not called for a frame whose sink threw: the record of that
/// frame is in `StageElement.lastFrame` until the next frame is recorded.
class FrameRecord {
  /// Creates a record; all collections are stored unmodifiable.
  FrameRecord({
    required this.index,
    required List<Element> rebuilt,
    required Set<Rect> repainted,
    required List<CellChange> changes,
    required this.bytes,
  }) : rebuilt = List.unmodifiable(rebuilt),
       repainted = Set.unmodifiable(repainted),
       changes = List.unmodifiable(changes);

  /// 0 is the first full paint; 1 and up are the frames after it.
  final int index;

  /// The elements the build step of this frame rebuilt from the dirty queue,
  /// as [BuildOwner.flush] returned them: those of the whole element tree,
  /// not only of this stage. Empty for frame 0, the first paint.
  final List<Element> rebuilt;

  /// The rects of the dirty regions this frame repainted into the back
  /// buffer, whether each painted on its own or was covered by a dirty
  /// ancestor's subtree paint.
  final Set<Rect> repainted;

  /// Minimal cell diff from `CellGrid.swap`.
  final List<CellChange> changes;

  /// UTF-8 ANSI bytes emitted for this frame (empty when nothing changed).
  final List<int> bytes;

  /// Number of cells that actually changed on screen this frame.
  int get cellsChanged => changes.length;

  /// Number of ANSI bytes emitted this frame.
  int get bytesEmitted => bytes.length;

  @override
  String toString() =>
      'FrameRecord(#$index, rebuilt=${rebuilt.length}, '
      'repainted=${repainted.length}, cells=$cellsChanged, '
      'bytes=$bytesEmitted)';
}
