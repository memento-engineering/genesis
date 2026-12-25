import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:meta/meta.dart';

import 'cell_grid.dart';
import 'rect.dart';
import 'render_region.dart';

/// A titled, bordered region: draws a box-drawing frame with [title] in the
/// top border and stacks the regions of its children as lines inside the
/// border.
///
/// [children] mix freely: render components ([Text], a nested [Box]) and
/// other components that build to them. A component that is not a render
/// component is passed through by the render tree.
class Box extends RenderComponent {
  /// Creates a titled box over [children], optionally [key]ed.
  const Box({
    required this.title,
    this.children = const [],
    this.accent = -1,
    super.key,
  });

  /// The title in the top border (bold; truncated to fit).
  final String title;

  /// The child configurations, reconciled by key.
  final List<Component> children;

  /// 256-color index for the border and title, or -1 for terminal default.
  final int accent;

  @override
  BoxElement createElement() => BoxElement(this);

  @override
  RenderBox createRenderObject(BuildContext context) =>
      RenderBox(title: title, accent: accent);

  @override
  void updateRenderObject(BuildContext context, RenderBox object) {
    object
      ..title = title
      ..accent = accent
      // A rebuilt box is placed and painted again in the same frame.
      ..markNeedsLayout()
      ..markNeedsPaint();
  }
}

/// The mounted element of a [Box]: reconciles its children, each beneath
/// this box in the render tree.
class BoxElement extends RenderElement {
  /// Creates the element for [component].
  BoxElement(Box super.component);

  Box get _box => component as Box;

  List<Element> _children = const [];

  /// The region this element created, for tests and tools.
  @visibleForTesting
  RenderBox get region => renderObject as RenderBox;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    // Before the children: when one of them throws, the box still shows the
    // configuration it was given the next time it is painted.
    region
      ..title = _box.title
      ..accent = _box.accent;
    _reconcile();
    super.performRebuild();
  }

  void _reconcile() {
    _children = updateChildren(_children, [
      for (final child in _box.children) renderScopeFor(child),
    ]);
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

/// The region of a [Box]: a frame with [title] in its top border, and its
/// children stacked as lines inside.
class RenderBox extends RenderRegion {
  /// Creates a region that draws a frame with [title] in color [accent].
  RenderBox({required this.title, this.accent = -1});

  /// The title in the top border.
  String title;

  /// 256-color index for the border and title, or -1 for terminal default.
  int accent;

  /// The border rows plus the flow of the content lines.
  @override
  int get flowHeight {
    var content = 0;
    for (final region in regions) {
      content += region.flowHeight;
    }
    return content + 2;
  }

  /// Stacks the children as lines inside the border: a one-cell frame plus
  /// one cell of padding left and right.
  @override
  void performLayout() {
    final innerWidth = rect.width >= 4 ? rect.width - 4 : 0;
    var y = rect.top + 1;
    for (final region in regions) {
      region.layout(
        Rect.fromLTWH(rect.left + 2, y, innerWidth, region.flowHeight),
      );
      y += region.flowHeight;
    }
  }

  /// Paints the frame and blanks the interior; children paint their own
  /// lines after this.
  @override
  void paint(CellGrid grid) {
    if (rect.isEmpty) return;
    clearRect(grid);
    grid.drawBox(
      rect.left,
      rect.top,
      rect.width,
      rect.height,
      title: title,
      fg: accent,
    );
  }
}
