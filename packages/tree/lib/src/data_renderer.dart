/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:convert';

import 'package:genesis_foundation/genesis_foundation.dart';
import 'package:meta/meta.dart';

import 'build_context.dart';
import 'component.dart';
import 'element.dart';
import 'error_details.dart';
import 'render_tree.dart';
import 'written_alike.dart';

/// A node of a data render tree: a named group, a named scalar or a named
/// list.
///
/// A data tree is what the data renderer shows. A [DataPainter] reads it and
/// writes a document or keeps what it read: nothing else is needed to paint
/// it.
sealed class RenderData extends RenderObject {
  RenderData(this._name);

  String _name;

  /// The name of this datum within its parent.
  String get name => _name;
  set name(String value) {
    if (value == _name) return;
    _name = value;
    markNeedsPaint();
  }

  @override
  bool acceptsChild(RenderObject child) => child is RenderData;

  // Tells the document that the list of this datum was [before] and is
  // [after].
  void _listChanged(List<RenderData> before, List<RenderData> after) {
    final owner = this.owner;
    // Null in no render tree, and another kind beneath another renderer.
    if (owner is DocumentOwner) owner._recordList(this, before, after);
  }
}

/// A named group of data, shown for a [Node].
final class RenderNode extends RenderData {
  /// Creates an empty group called [name].
  RenderNode(super.name);

  List<RenderData> _data = const [];

  /// The data in this group, in the order of the components that declared
  /// them.
  @override
  List<RenderData> get children => _data;

  @override
  void childrenChanged() {
    final before = _data;
    _data = List.unmodifiable(super.children.cast<RenderData>());
    _listChanged(before, _data);
  }
}

/// A named, ordered list of data, shown for a [Sequence].
///
/// A [RenderNode] is read by the names of its children, so two of one name
/// cannot both be told apart. A sequence is read by position, so its
/// children may share a name.
final class RenderSequence extends RenderData {
  /// Creates an empty list called [name].
  RenderSequence(super.name);

  List<RenderData> _data = const [];

  /// The items of this list, in the order of the components that declared
  /// them.
  @override
  List<RenderData> get children => _data;

  @override
  void childrenChanged() {
    final before = _data;
    _data = List.unmodifiable(super.children.cast<RenderData>());
    _listChanged(before, _data);
  }
}

/// A named scalar, shown for a [Field].
final class RenderField extends RenderData {
  /// Creates a field called [name] that holds [value]: null, a [bool], a
  /// [num] or a [String].
  RenderField(super.name, Object? value) : _value = _checked(value, name);

  Object? _value;

  /// What the field holds: null, a [bool], a [num] or a [String].
  ///
  /// Setting a value that is written differently marks the tree for paint.
  /// So `1.0` replaces `1` and `-0.0` replaces `0.0`, although each pair is
  /// equal, and one NaN does not replace another.
  ///
  /// Throws [ArgumentError] for any other kind of value, and keeps the one it
  /// held.
  Object? get value => _value;
  set value(Object? value) {
    final current = _value;
    if (writtenAlike(value, current)) return;
    _value = _checked(value, name);
    markNeedsPaint();
  }

  // Sets both, or neither when [value] is refused, which is reported under
  // the new name.
  void _update(String name, Object? value) {
    final checked = _checked(value, name);
    this.name = name;
    if (writtenAlike(checked, _value)) return;
    _value = checked;
    markNeedsPaint();
  }

  @override
  bool acceptsChild(RenderObject child) => false;

  static Object? _checked(Object? value, String name) {
    if (value == null || value is bool || value is num || value is String) {
      return value;
    }
    throw ArgumentError.value(
      value,
      'value',
      'The field "$name" was given a ${value.runtimeType}. A field holds '
          'null, a bool, a number or a string; the Field component also '
          'takes an enum, which it shows by its name.',
    );
  }
}

/// A named group of data.
///
/// ```dart
/// Node('station', children: [
///   Field('name', 'alpha'),
///   Sequence('steps', children: [for (final step in steps) StepView(step)]),
/// ])
/// ```
///
/// A child is any component. The data it shows are the [Node], [Field] and
/// [Sequence] components nearest beneath it, however many stateless,
/// stateful or inherited components lie between.
final class Node extends RenderComponent {
  /// Creates a group called [name] that holds [children], optionally
  /// [key]ed.
  const Node(this.name, {this.children = const [], super.key});

  /// The name of this group within its parent.
  final String name;

  /// The components whose data this group holds, in order.
  final List<Component> children;

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(_nameProperty(name));
  }

  @override
  RenderElement createElement() => _DataListElement(this);

  @override
  RenderNode createRenderObject(BuildContext context) => RenderNode(name);

  @override
  void updateRenderObject(BuildContext context, RenderNode object) {
    object.name = name;
  }
}

/// A named, ordered list of data.
///
/// Use it where position matters or where several children share a name,
/// such as a list of steps. A stock painter writes it as a list: a JSON
/// array, or in markdown a table when every item is a group of fields.
final class Sequence extends RenderComponent {
  /// Creates a list called [name] that holds [children], optionally [key]ed.
  const Sequence(this.name, {this.children = const [], super.key});

  /// The name of this list within its parent.
  final String name;

  /// The components whose data are the items of this list, in order.
  final List<Component> children;

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(_nameProperty(name));
  }

  @override
  RenderElement createElement() => _DataListElement(this);

  @override
  RenderSequence createRenderObject(BuildContext context) =>
      RenderSequence(name);

  @override
  void updateRenderObject(BuildContext context, RenderSequence object) {
    object.name = name;
  }
}

/// A named scalar.
///
/// [value] is null, a [bool], a [num], a [String] or an [Enum], which is
/// shown by its `name`. Any other value throws [ArgumentError] when the
/// field mounts or is updated.
final class Field extends RenderComponent {
  /// Creates a field called [name] that holds [value], optionally [key]ed.
  const Field(this.name, this.value, {super.key});

  /// The name of this datum within its parent.
  final String name;

  /// What the field holds.
  final Object? value;

  Object? get _shown => switch (value) {
    final Enum value => value.name,
    final value => value,
  };

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(_nameProperty(name))
      ..add(_valueProperty(value));
  }

  @override
  RenderElement createElement() => _DataLeafElement(this);

  @override
  RenderField createRenderObject(BuildContext context) =>
      RenderField(name, _shown);

  @override
  void updateRenderObject(BuildContext context, RenderField object) {
    object._update(name, _shown);
  }
}

DiagnosticsProperty _nameProperty(String name) => DiagnosticsProperty.string(
  name: 'name',
  level: DiagnosticsLevel.info,
  value: name,
);

// Describes any value, one that a field refuses when it mounts too: a dump is
// read to find what is wrong.
DiagnosticsProperty _valueProperty(Object? value) {
  const name = 'value';
  const level = DiagnosticsLevel.info;
  return switch (value) {
    final String value => DiagnosticsProperty.string(
      name: name,
      level: level,
      value: value,
    ),
    final int value => DiagnosticsProperty.int(
      name: name,
      level: level,
      value: value,
    ),
    final double value => DiagnosticsProperty.double(
      name: name,
      level: level,
      value: value,
    ),
    final bool value => DiagnosticsProperty.flag(
      name: name,
      level: level,
      value: value,
    ),
    final Enum value => DiagnosticsProperty.enumValue(
      name: name,
      level: level,
      value: value.name,
      enumType: '${value.runtimeType}',
    ),
    _ => DiagnosticsProperty.string(name: name, level: level, value: '$value'),
  };
}

/// Paints a data render tree: writes it somewhere, or keeps what it read.
///
/// A [Document] is given a painter and calls it in the paint step of a frame
/// in which its tree changed.
///
/// A painter may hold state, such as the sink it writes on or what it has
/// written. One that does is made once and kept by whoever reads it, as a
/// controller is. It is not made in a build method, where each build would
/// make another. The document names no destination: a painter holds its own.
///
/// ```dart
/// final class NamePainter extends DataPainter {
///   NamePainter(this.names);
///
///   final List<String> names;
///
///   @override
///   void paint(DataPaintingContext context) {
///     final root = context.root;
///     if (root != null) names.add(root.name);
///   }
///
///   @override
///   bool shouldRepaint(NamePainter previous) =>
///       !identical(names, previous.names);
/// }
/// ```
///
/// A painter is not told when its document mounts or unmounts. It keeps what
/// it was last given.
///
/// A document with a part whose build threw is painted in the same frame. The
/// failed part reaches the painter as a [Node] named `error-<n>` with the
/// fields `message` and `context`, a datum like any other. There is one
/// exception. Where the failed part stands beside the datum at the top of the
/// document, its error node is a second datum at the top: the paint is refused
/// and reported until that part builds again.
///
/// An error that rises above a document is held by an element above it. The
/// document is dropped, and its painter is not told, as for any unmount.
abstract class DataPainter {
  /// Creates a painter.
  const DataPainter();

  /// Paints the document that [context] describes.
  ///
  /// Only the document calls it, in the paint step of a frame in which its
  /// tree changed. It must not change the tree it paints: it reads
  /// [DataPaintingContext.root] and writes somewhere else.
  ///
  /// An error it throws is reported to `BuildOwner.reportError`, and nothing
  /// is painted in its place. The next paint comes when the document next
  /// changes, not in the next frame, and it is whole.
  @protected
  void paint(DataPaintingContext context);

  /// Whether this painter has to be given the whole document, now that it
  /// takes the place of [previous].
  ///
  /// Only the document calls it, when an update gives it another painter of
  /// the same type. True has this painter paint the whole document in the
  /// frame of that update. False leaves it to the next change, which this
  /// painter is given as one: it is right only when this painter needs
  /// nothing that [previous] was given.
  ///
  /// It is not called for the same object, which changes nothing, nor for a
  /// painter of another type, which always paints the whole document.
  ///
  /// An error it throws is an error of the build that made the update. An
  /// element above that holds it drops the document with both painters, and
  /// the next good build mounts a fresh document that is painted whole. Only a
  /// direct update with no such element above the document throws the error,
  /// and that leaves [previous] in place.
  @protected
  bool shouldRepaint(covariant DataPainter previous);
}

/// What a [DataPainter] is handed for one paint. Only a [Document] makes one.
final class DataPaintingContext {
  DataPaintingContext._({
    required this.root,
    required this.isWhole,
    required this.dirty,
    required this.document,
  });

  /// Names the document that paints: the same object in every paint of one
  /// mounted [Document], and another for every other one. Holding it keeps no
  /// tree alive.
  @internal
  final Object document;

  /// The datum at the top of the document, or null when it shows none.
  ///
  /// A document that has shown a datum and comes to show none is painted once
  /// with null. One that has shown none yet is not painted.
  final RenderData? root;

  /// Whether the painter has to read all of the document from [root], because
  /// [dirty] does not say what changed.
  ///
  /// True in the first paint of a document, in the first paint of a painter
  /// that replaced another and has to be given everything, and in the first
  /// paint after one that threw.
  final bool isWhole;

  /// What changed since the last paint that returned: every object that can
  /// be reached from [root] and
  ///
  /// - whose name or value changed,
  /// - whose list of children changed, or
  /// - that is new in the list it stands in, or stands beneath one that is.
  ///
  /// Ordered by depth, and by the order in the tree within one depth. It
  /// holds no object twice, and cannot be modified. What left the document is
  /// not in it: the object whose list lost a child is.
  ///
  /// An object may be in it that shows what it showed before, when it left
  /// the document and came back within one frame. It is empty when [isWhole]
  /// is true, and it may be empty when nothing that can be reached changed.
  ///
  /// There is one exception. Something can change the tree between the render
  /// step and this document's paint step of the same frame, such as a painter
  /// of another document that updates an element directly. The painter then
  /// reads the children lists of the render step, and a changed object that
  /// such an update moved or removed, or that stands beneath one it did, can
  /// be missing from [dirty] in that one paint. The document is painted again
  /// in the next frame. That paint holds the parents whose lists changed, and
  /// the object too if it is still in this document.
  final List<RenderData> dirty;
}

/// The root of a data render tree: shows the one data tree beneath [child],
/// and has [painter] paint it in every frame in which it changed.
///
/// ```dart
/// binding.attachRoot(
///   Document(
///     painter: JsonPainter(stdout),
///     child: const StationView(),
///   ),
/// );
/// ```
///
/// A document needs a `TreeBinding`: it throws [StateError] when it mounts in
/// a tree that was mounted on a bare `BuildOwner`. Several documents may
/// stand in one tree, each with a data tree of its own, and a document may
/// stand beneath a component of another renderer.
///
/// The first paint is whole, and each later one says what changed: see
/// [DataPaintingContext]. A document that comes to show no datum is painted
/// once more. Unmounting it paints nothing.
final class Document extends RenderComponent {
  /// Creates a document over [child] that [painter] paints, optionally
  /// [key]ed.
  const Document({required this.painter, required this.child, super.key});

  /// What paints this document.
  ///
  /// An update with the same object changes nothing. One with a painter of
  /// another type paints the whole document, and so does one of the same type
  /// whose [DataPainter.shouldRepaint] says so.
  final DataPainter painter;

  /// The component whose data this document shows. It shows one datum at its
  /// top, one [Node], [Sequence] or [Field], or none. One that shows several
  /// throws [StateError] in the paint step.
  final Component child;

  @override
  RenderElement createElement() => _DocumentElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDocument();
}

/// What a [Document] attaches nothing under: it holds the top of one data
/// tree.
final class _RenderDocument extends RenderObject {
  List<RenderData> _top = const [];

  @override
  List<RenderData> get children => _top;

  @override
  bool acceptsChild(RenderObject child) => child is RenderData;

  @override
  void childrenChanged() {
    final before = _top;
    _top = List.unmodifiable(super.children.cast<RenderData>());
    final owner = this.owner;
    if (owner is DocumentOwner) owner._recordJoined(before, _top);
  }
}

// Each control character, each unpaired surrogate and the two noncharacters
// that XML refuses. In unicode mode a surrogate pair is one character, which
// the class of surrogates does not match.
final RegExp _unwritable = RegExp(
  r'[\u0000-\u001F\u007F-\u009F\uD800-\uDFFF\uFFFE\uFFFF]',
  unicode: true,
);

// The text of a stand-in, in characters that every format can write.
String _writable(String text) => text.replaceAll(_unwritable, '\uFFFD');

/// Package-internal: holds the render tree of one [Document], records what
/// changes in it between paints, and hands that to the painter.
@internal
final class DocumentOwner extends RenderOwner {
  /// Creates the owner of a document that [painter] paints.
  DocumentOwner(DataPainter painter) : _painter = painter;

  DataPainter _painter;

  // Names this document to a painter, which may hold it for as long as it
  // likes: it leads to nothing.
  final Object _token = Object();

  // Whether the next paint is of the whole document. While it is, nothing is
  // recorded: that paint reads everything.
  bool _whole = true;

  // Whether a painter was ever offered a datum, and whether the last paint
  // was of a document that shows none.
  bool _hasShown = false;
  bool _paintedEmpty = false;

  // The objects that said they changed or whose list did, and those that are
  // new in a list. What stands beneath one that joined is found by the paint.
  // A paint empties them, and so does an update that gives the document a
  // painter that is painted whole. A frame in which a build fails paints too.
  Set<RenderData> _changed = Set.identity();
  Set<RenderData> _joined = Set.identity();

  /// How many objects are recorded for the next paint.
  @visibleForTesting
  int get debugRecordedCount =>
      _changed.length +
      _joined.where((datum) => !_changed.contains(datum)).length;

  void _recordList(
    RenderData parent,
    List<RenderData> before,
    List<RenderData> after,
  ) {
    if (_whole) return;
    _changed.add(parent);
    _recordJoined(before, after);
  }

  void _recordJoined(List<RenderData> before, List<RenderData> after) {
    if (_whole) return;
    final held = Set<RenderData>.identity()..addAll(before);
    for (final datum in after) {
      if (!held.contains(datum)) _joined.add(datum);
    }
  }

  void _dropRecord() {
    _changed = Set.identity();
    _joined = Set.identity();
  }

  void _makeWhole() {
    _whole = true;
    _dropRecord();
  }

  // The painter of the component after an update.
  void _updatePainter(DataPainter next) {
    final previous = _painter;
    if (identical(next, previous)) return;
    final repaint =
        next.runtimeType != previous.runtimeType ||
        next.shouldRepaint(previous);
    // Not before shouldRepaint returned: one that throws replaces nothing.
    _painter = next;
    if (!repaint) return;
    _makeWhole();
    final root = this.root;
    if (root != null) requestPaint(root);
  }

  @override
  void requestPaint(RenderObject object) {
    if (!_whole && object is RenderData) _changed.add(object);
    super.requestPaint(object);
  }

  // How many stand-ins this document was given. It never goes back, so no two
  // of them share a name.
  int _standInCount = 0;

  /// A [Node] that says a part of the document is in error.
  ///
  /// It is named `error-<n>`, where n counts the stand-ins of this document
  /// from 1. Its field `message` holds the first line of the exception's text,
  /// and its field `context` what the tree was doing. A character that some
  /// format cannot write is shown as U+FFFD in both. An exception that throws
  /// when it is asked for its text is named by its type.
  ///
  /// Names of the form `error-<n>` are used for stand-ins. A sibling that the
  /// author gave such a name makes two of one name, which a painter refuses.
  @override
  @protected
  Component buildErrorComponent(TreeErrorDetails details) {
    final exception = details.exception;
    String text;
    try {
      text = exception.toString();
    } catch (_) {
      // An answer that throws would cost more of the tree than the failed part.
      text = '${exception.runtimeType}';
    }
    final message = const LineSplitter().convert(text).firstOrNull ?? '';
    return Node(
      'error-${++_standInCount}',
      children: [
        Field('message', _writable(message)),
        Field('context', _writable(details.context ?? '')),
      ],
    );
  }

  @override
  void performPaint(RenderObject root) {
    try {
      _paintTop((root as _RenderDocument).children);
    } catch (_) {
      // Kept objects would have no limit while every paint throws.
      _makeWhole();
      rethrow;
    }
  }

  void _paintTop(List<RenderData> top) {
    if (top.length > 1) {
      throw StateError(
        'A Document shows one data tree, and its child shows ${top.length} at '
        'its top: ${[for (final datum in top) datum.name]}. '
        'Put them in one Node or Sequence.',
      );
    }
    final root = top.firstOrNull;
    // Taken before the painter runs: a change made by it is for the next.
    final changed = _changed;
    final joined = _joined;
    _dropRecord();
    final reached = Set<RenderData>.identity();
    final dirty = root == null || _whole
        ? const <RenderData>[]
        : _dirtyBeneath(root, changed, joined, reached);

    if (root != null || (_hasShown && (_whole || !_paintedEmpty))) {
      final context = DataPaintingContext._(
        root: root,
        isWhole: _whole,
        dirty: dirty,
        document: _token,
      );
      if (root != null) _hasShown = true;
      _paintedEmpty = root == null;
      _whole = false;
      _painter.paint(context);
    }

    // The painter may have had the document given another painter.
    if (_whole) return;
    // An object can join or move between the render step and this paint. Its
    // parent lists it one frame later, and it is painted then.
    bool isAwaited(RenderData datum) =>
        !reached.contains(datum) && identical(datum.owner, this);
    _changed.addAll(changed.where(isAwaited));
    _joined.addAll(joined.where(isAwaited));
    // Asked for here: when the object is moved back before the next render
    // step, no list differs and nothing else asks for that paint.
    final document = this.root;
    if (document != null && (_changed.isNotEmpty || _joined.isNotEmpty)) {
      requestPaint(document);
    }
  }

  // What is dirty, breadth first from [root]. Goes only into an object that
  // is recorded or stands above one that is, and into what joined. It looks
  // at every child of each object it goes into, so one changed field in a
  // list of n children costs n; it does not go into subtrees that hold no
  // change. Every datum it goes into is put in [reached].
  static List<RenderData> _dirtyBeneath(
    RenderData root,
    Set<RenderData> changed,
    Set<RenderData> joined,
    Set<RenderData> reached,
  ) {
    final onTheWay = Set<RenderObject>.identity();
    for (final recorded in changed.followedBy(joined)) {
      RenderObject? object = recorded;
      while (object != null && onTheWay.add(object)) {
        object = object.parent;
      }
    }
    final dirty = <RenderData>[];
    var level = [(root, false)];
    while (level.isNotEmpty) {
      final next = <(RenderData, bool)>[];
      for (final (datum, isBeneathJoined) in level) {
        final isNew = isBeneathJoined || joined.contains(datum);
        if (!isNew && !onTheWay.contains(datum)) continue;
        if (!reached.add(datum)) continue;
        if (isNew || changed.contains(datum)) dirty.add(datum);
        switch (datum) {
          case RenderField():
            break;
          case RenderNode(:final children) || RenderSequence(:final children):
            for (final child in children) {
              next.add((child, isNew));
            }
        }
      }
      level = next;
    }
    return List.unmodifiable(dirty);
  }
}

final class _DocumentElement extends RenderElement {
  _DocumentElement(Document super.component);

  Element? _child;

  Document get _document => component as Document;

  late final DocumentOwner _owner = DocumentOwner(_document.painter);

  @override
  RenderOwner createRenderOwner() => _owner;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    // Before the children: an error that a hook throws beneath does not cost
    // the document its new painter.
    _owner._updatePainter(_document.painter);
    _reconcile();
  }

  void _reconcile() {
    _child = updateChild(_child, _document.child, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

/// The element of [Node] and of [Sequence]: reconciles the children its
/// component declares.
final class _DataListElement extends RenderElement {
  _DataListElement(super.component);

  List<Element> _children = const [];

  List<Component> get _declared => switch (component) {
    Node(:final children) => children,
    Sequence(:final children) => children,
    _ => const [],
  };

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _reconcile();
  }

  void _reconcile() {
    _children = updateChildren(_children, _declared);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    for (final child in _children) {
      visitor(child);
    }
  }

  @override
  void forgetChild(Element child) {
    if (_children.contains(child)) {
      _children = [
        for (final held in _children)
          if (!identical(held, child)) held,
      ];
    }
    super.forgetChild(child);
  }
}

/// The element of [Field]: a leaf.
final class _DataLeafElement extends RenderElement {
  _DataLeafElement(Field super.component);
}
