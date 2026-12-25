import 'package:genesis_tree/genesis_tree.dart';

import 'cell_grid.dart';
import 'rect.dart';
import 'render_element.dart';

/// A titled, bordered region (render vocabulary v1): draws a
/// box-drawing frame with [title] embedded in the top border and stacks its
/// children's render elements as lines inside the border.
///
/// [children] mix freely: render seeds ([Text], nested [Box]) and
/// composition seeds (Watch/Stateless/perception nodes) that resolve to
/// them — component elements are transparent to the render tree.
class Box extends RenderComponent {
  /// Creates a titled box over [children], optionally [key]ed.
  const Box({
    required this.title,
    this.children = const [],
    this.accent = -1,
    super.key,
  });

  /// The title embedded in the top border (bold; truncated to fit).
  final String title;

  /// The child configurations, reconciled by key identity.
  final List<Component> children;

  /// 256-color index for the border and title, or -1 for terminal default.
  final int accent;

  @override
  BoxElement createElement() => BoxElement(this);
}

/// Mounted render element for [Box]: reconciles its children inside its
/// render scope, flows them as lines inside the border, and paints the
/// frame as its artifact response.
class BoxElement extends RenderElement {
  /// Creates the element for [component].
  BoxElement(Box super.component);

  Box get _box => component as Box;

  List<Element> _children = const [];

  @override
  void performRebuild() {
    _children = updateChildren(_children, [
      for (final child in _box.children) renderScopeFor(child),
    ]);
    super.performRebuild();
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

  /// Border rows plus the flow of the content lines.
  @override
  int get flowHeight {
    var content = 0;
    for (final child in renderChildren) {
      content += child.flowHeight;
    }
    return content + 2;
  }

  /// Layout v1 flow: stacks render children as lines inside the border
  /// (one-cell frame plus one-cell left/right padding).
  @override
  void performLayout() {
    final innerWidth = rect.width >= 4 ? rect.width - 4 : 0;
    var y = rect.top + 1;
    for (final child in renderChildren) {
      child.layout(
        Rect.fromLTWH(rect.left + 2, y, innerWidth, child.flowHeight),
      );
      y += child.flowHeight;
    }
  }

  /// Paints the frame and blanks the interior; children paint their own
  /// lines after this (parent-first paint order).
  @override
  void paint(CellGrid grid) {
    if (rect.isEmpty) return;
    clearRect(grid);
    grid.drawBox(
      rect.left,
      rect.top,
      rect.width,
      rect.height,
      title: _box.title,
      fg: _box.accent,
    );
  }
}

/// Legacy name for [BoxElement].
@Deprecated('Use BoxElement instead.')
typedef BoxBranch = BoxElement;
