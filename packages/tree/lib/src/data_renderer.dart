/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'build_context.dart';
import 'component.dart';
import 'element.dart';
import 'render_tree.dart';

/// A node of a data render tree: a named group, a named scalar or a named
/// list.
///
/// A data tree is what the data renderer shows. A [Formatter] reads it and
/// writes a document: nothing else is needed to paint it, and the same tree
/// gives the same document.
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
    _data = List.unmodifiable(super.children.cast<RenderData>());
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
    _data = List.unmodifiable(super.children.cast<RenderData>());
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
    if (_writtenAlike(value, current)) return;
    _value = _checked(value, name);
    markNeedsPaint();
  }

  // Sets both, or neither when [value] is refused, which is reported under
  // the new name.
  void _update(String name, Object? value) {
    final checked = _checked(value, name);
    this.name = name;
    if (_writtenAlike(checked, _value)) return;
    _value = checked;
    markNeedsPaint();
  }

  static bool _writtenAlike(Object? a, Object? b) {
    // Numbers by identity, which tells 1 from 1.0 and -0.0 from 0.0.
    if (identical(a, b)) return true;
    if (a is String) return a == b;
    return a is double && b is double && a.isNaN && b.isNaN;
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
/// such as a list of steps. A formatter writes it as a list: a JSON array,
/// or in markdown a table when every item is a group of fields.
final class Sequence extends RenderComponent {
  /// Creates a list called [name] that holds [children], optionally [key]ed.
  const Sequence(this.name, {this.children = const [], super.key});

  /// The name of this list within its parent.
  final String name;

  /// The components whose data are the items of this list, in order.
  final List<Component> children;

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
  RenderElement createElement() => _DataLeafElement(this);

  @override
  RenderField createRenderObject(BuildContext context) =>
      RenderField(name, _shown);

  @override
  void updateRenderObject(BuildContext context, RenderField object) {
    object._update(name, _shown);
  }
}

/// The root of a data render tree: shows the one data tree beneath [child],
/// and hands it to [onPaint] in every frame in which it changed.
///
/// ```dart
/// binding.attachRoot(
///   Report(
///     onPaint: (root) => const JsonFormatter().format(root, stdout),
///     child: const StationView(),
///   ),
/// );
/// ```
///
/// A report needs a `TreeBinding`: it throws [StateError] when it mounts in
/// a tree that was mounted on a bare `BuildOwner`. Several reports may stand
/// in one tree, each with a data tree of its own, and a report may stand
/// beneath a component of another renderer.
final class Report extends RenderComponent {
  /// Creates a report over [child], optionally [key]ed.
  const Report({required this.child, required this.onPaint, super.key});

  /// The component whose data this report shows. It must show one datum at
  /// its top: one [Node], [Sequence] or [Field].
  final Component child;

  /// Called with the root of the data tree in the paint step of every frame
  /// in which the tree changed, the first frame included. Not called while
  /// [child] shows no datum.
  ///
  /// It must not change the tree: it reads [root] and writes somewhere else.
  final void Function(RenderData root) onPaint;

  @override
  RenderElement createElement() => _ReportElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderReport();
}

/// What a [Report] attaches nothing under: it holds the top of one data tree.
final class _RenderReport extends RenderObject {
  @override
  bool acceptsChild(RenderObject child) => child is RenderData;
}

/// Paints a report through its element, whose component may be replaced by one
/// with another `onPaint`.
final class _ReportRenderOwner extends RenderOwner {
  _ReportRenderOwner(this._element);

  final _ReportElement _element;

  @override
  void performPaint(RenderObject root) => _element._paint(root);
}

final class _ReportElement extends RenderElement {
  _ReportElement(Report super.component);

  Element? _child;

  Report get _report => component as Report;

  @override
  RenderOwner createRenderOwner() => _ReportRenderOwner(this);

  void _paint(RenderObject root) {
    final top = root.children;
    if (top.isEmpty) return;
    if (top.length > 1) {
      throw StateError(
        'A Report shows one data tree, and its child shows ${top.length} at '
        'its top: ${[for (final datum in top) (datum as RenderData).name]}. '
        'Put them in one Node or Sequence.',
      );
    }
    _report.onPaint(top.single as RenderData);
  }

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
    _child = updateChild(_child, renderScopeFor(_report.child), 0);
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
    _children = updateChildren(_children, [
      for (final child in _declared) renderScopeFor(child),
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
