import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:meta/meta.dart';

import 'cell_grid.dart';
import 'render_region.dart';

/// A single glyph run: one line of [content], such as a name-value readout
/// like `count: 3`.
class Text extends RenderComponent {
  /// Creates a one-line glyph run, optionally [key]ed.
  const Text(this.content, {super.key});

  /// The characters to set. Truncated to the width of the laid-out rect; one
  /// UTF-16 code unit is one column.
  final String content;

  @override
  TextElement createElement() => TextElement(this);

  @override
  RenderText createRenderObject(BuildContext context) => RenderText(content);

  @override
  void updateRenderObject(BuildContext context, RenderText object) {
    object.content = content;
    // A rebuilt text is placed and painted again in the same frame.
    object
      ..markNeedsLayout()
      ..markNeedsPaint();
  }
}

/// The mounted element of a [Text]: a leaf of the render tree.
class TextElement extends RenderElement {
  /// Creates the element for [component].
  TextElement(Text super.component);

  /// The region this element created, for tests and tools.
  @visibleForTesting
  RenderText get region => renderObject as RenderText;
}

/// The region of a [Text]: one flow line that shows [content].
class RenderText extends RenderRegion {
  /// Creates a region that shows [content].
  RenderText(this.content);

  /// The characters this region sets.
  String content;

  @override
  int get flowHeight => 1;

  @override
  void paint(CellGrid grid) {
    if (rect.isEmpty) return;
    clearRect(grid);
    var content = this.content;
    if (content.length > rect.width) {
      content = content.substring(0, rect.width);
    }
    grid.putText(rect.left, rect.top, content);
  }
}
