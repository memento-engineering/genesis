// What the tests of ChangePainter share: a mounted tree that a test builds
// again, a wrapper that reads the render tree in the paint, and a comparison
// of a snapshot with it.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:meta/meta.dart';
import 'package:test/test.dart';

import 'recording_build_owner.dart';

/// Shows its children, and has no data of its own.
class Group extends MultiChildComponent {
  const Group(List<Component> children, {super.key})
    : super(children: children);
}

/// A component whose build throws `StateError('build')`.
class Bomb extends StatelessComponent {
  const Bomb({super.key});

  @override
  Component build(BuildContext context) => throw StateError('build');
}

class _Host extends StatefulComponent {
  const _Host(this.scene);

  final Scene scene;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() => component.scene._rebuild = () => setState(() {});

  @override
  Component build(BuildContext context) => component.scene.builder();
}

/// A tree built by [builder], which reads what the test changed.
class Scene {
  /// Mounts the tree and runs its first frame.
  Scene(this.builder) {
    addTearDown(() {
      binding.dispose();
      expect(owner.errors, isEmpty, reason: 'reports that no test took');
    });
    binding.attachRoot(_Host(this));
  }

  final Component Function() builder;
  final RecordingBuildOwner owner = RecordingBuildOwner();
  late final TreeBinding binding = TreeBinding(owner: owner);
  late void Function() _rebuild;

  /// Builds again and runs one frame.
  void pump() {
    _rebuild();
    binding.pump();
  }

  /// The element of the one component in the tree that passes [test].
  Element elementWhere(bool Function(Component component) test) {
    final found = <Element>[];
    void visit(Element element) {
      if (test(element.component)) found.add(element);
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    return found.single;
  }
}

/// Hands each paint on to [inner], and calls [before] and [after] around it.
/// Either may throw.
class WrappingPainter extends DataPainter {
  WrappingPainter(this.inner, {this.before, this.after});

  final DataPainter inner;
  void Function(DataPaintingContext context)? before;
  void Function(DataPaintingContext context)? after;

  @override
  @protected
  void paint(DataPaintingContext context) {
    before?.call(context);
    inner.paint(context);
    after?.call(context);
  }

  @override
  @protected
  bool shouldRepaint(WrappingPainter previous) => true;
}

/// The children of [datum], none for a field.
List<DataSnapshot> childrenOf(DataSnapshot datum) => switch (datum) {
  NodeSnapshot(:final children) ||
  SequenceSnapshot(:final children) => children,
  FieldSnapshot() => const [],
};

/// [value] as it is written, with its type: tells 1 from 1.0 and '1'.
String written(Object? value) => switch (value) {
  final String value => '"$value"',
  final value => '$value',
};

/// The kind, name, value and order of [datum] and all beneath it.
String describe(DataSnapshot? datum) => switch (datum) {
  null => 'nothing',
  FieldSnapshot(:final name, :final value) => '"$name"=${written(value)}',
  NodeSnapshot(:final name, :final children) =>
    '"$name"{${children.map(describe).join(',')}}',
  SequenceSnapshot(:final name, :final children) =>
    '"$name"[${children.map(describe).join(',')}]',
};

/// The same text for a render tree, read without a painter.
String describeRendered(RenderData? datum) => switch (datum) {
  null => 'nothing',
  RenderField(:final name, :final value) => '"$name"=${written(value)}',
  RenderNode(:final name, :final children) =>
    '"$name"{${children.map(describeRendered).join(',')}}',
  RenderSequence(:final name, :final children) =>
    '"$name"[${children.map(describeRendered).join(',')}]',
};

/// The datum in [document] that the JSON Pointer [pointer] leads to, or null
/// for the empty one, which is the document itself.
DataSnapshot? follow(DataSnapshot? document, String pointer) {
  DataSnapshot? found;
  for (final escaped in pointer.split('/').skip(1)) {
    final token = escaped.replaceAll('~1', '/').replaceAll('~0', '~');
    final children = found == null ? [?document] : childrenOf(found);
    found = found is SequenceSnapshot
        ? children[int.parse(token)]
        : children.singleWhere((child) => child.name == token);
  }
  return found;
}
