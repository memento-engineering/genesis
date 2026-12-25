/// The data renderer of `genesis_tree`: a tree of named groups, scalars and
/// lists, and formatters that write it as JSON, markdown or XML.
///
/// [Node], [Field] and [Sequence] are the vocabulary. A [Report] is the root
/// of one data tree and hands it to a painter, which is usually a
/// [Formatter]. A test mounts a tree and compares the document it formats
/// to.
///
/// The base types these stand on, such as `RenderObject`, come from
/// `package:genesis_tree/rendering.dart`. A formatter needs only this
/// library.
///
/// `genesis_perception` declares components called `Node` and `Field` too. A
/// file that imports both libraries hides one pair or imports one library
/// with a prefix.
///
/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'src/data_formatters.dart';
import 'src/data_renderer.dart';

export 'src/data_formatters.dart';
export 'src/data_renderer.dart';
