/// The render tree of `genesis_tree`: the third tree, which only shows.
///
/// A [RenderComponent] configures a [RenderObject], its [RenderElement]
/// creates and attaches it, and a [RenderOwner] holds one render tree. A
/// renderer subclasses [RenderOwner] and paints the tree in its
/// `performPaint`. It builds its own vocabulary on these four:
/// `package:genesis_tree/data.dart` is one.
///
/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'src/render_tree.dart';

export 'src/render_tree.dart'
    show RenderComponent, RenderElement, RenderObject, RenderOwner;
