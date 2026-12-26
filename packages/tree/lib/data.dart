/// The data renderer of `genesis_tree`: a tree of named groups, scalars and
/// lists, and painters that write it as JSON, markdown or XML or say what
/// changed in it.
///
/// [Node], [Field] and [Sequence] are the vocabulary, and [JsonData] builds
/// them for a decoded JSON value or an object with a `toJson`. A [Document]
/// is the root of one data tree, and has a [DataPainter] paint it in each
/// frame in which it changed. [JsonPainter], [MarkdownPainter] and
/// [XmlPainter] each write the whole document on a sink:
///
/// ```dart
/// binding.attachRoot(
///   Document(painter: JsonPainter(stdout), child: const StationView()),
/// );
/// ```
///
/// [ChangePainter] writes nothing. It keeps a copy of the document, and says
/// what changed in it since a reader last asked: see [ChangePainter.take].
///
/// A test mounts a document with a painter that writes on a `StringBuffer`,
/// and compares what the buffer holds. A painter of your own extends
/// [DataPainter] and is told what changed: see [DataPaintingContext].
///
/// The base types these stand on, such as `RenderObject`, come from
/// `package:genesis_tree/rendering.dart`. A painter needs only this library.
///
/// `genesis_perception` declares components called `Node` and `Field` too. A
/// file that imports both libraries hides one pair or imports one library
/// with a prefix.
///
/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'src/change_painter.dart';
import 'src/data_painters.dart';
import 'src/data_renderer.dart';
import 'src/json_data.dart';

export 'src/change_painter.dart';
export 'src/data_painters.dart';
export 'src/data_renderer.dart' hide DocumentOwner;
export 'src/iterable_changes.dart';
export 'src/json_data.dart';
