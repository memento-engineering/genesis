import 'package:genesis_tree/rendering.dart';

/// A render owner that paints by calling [onPaint] with the root of its tree.
class PaintingRenderOwner extends RenderOwner {
  PaintingRenderOwner(this.onPaint);

  final void Function(RenderObject root) onPaint;

  @override
  void performPaint(RenderObject root) => onPaint(root);
}
