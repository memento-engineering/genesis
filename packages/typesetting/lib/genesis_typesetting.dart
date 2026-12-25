/// A terminal renderer on the render tree of `genesis_tree`: the render
/// components `Stage`, `Box` and `Text` create regions of a double-buffered
/// `CellGrid`, and a stage paints its dirty regions and writes the minimal
/// ANSI payload to its sink in each frame of a `TreeBinding`.
///
/// The library knows no domain node types: a domain composes these
/// components the way widgets compose render object widgets.
library;

export 'src/ansi_encoder.dart';
export 'src/box.dart';
export 'src/cell.dart';
export 'src/cell_grid.dart';
export 'src/frame_record.dart';
export 'src/rect.dart';
export 'src/render_region.dart';
export 'src/stage.dart';
export 'src/stage_render_owner.dart';
export 'src/text.dart';
