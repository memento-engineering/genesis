import 'package:genesis_tree/genesis_tree.dart';

import 'perception.dart';
import 'perception_element.dart';

/// Named container perception: a keyed-multichild structural node in a
/// measurement (the measurement vocabulary, built on the tree spine).
///
/// Children are typed [Component] — perception's public signatures surface tree
/// types — so a Node freely mixes domain artifacts ([Perception]s such
/// as `Field`) with composition configs (`StatelessPerception`, `Watch`, …).
class Node extends Perception {
  /// Creates a named container with [children], optionally [key]ed.
  const Node(this.name, {this.children = const [], super.key});

  /// The structural name of this node in the measurement.
  final String name;

  /// The child configurations, reconciled by key identity.
  final List<Component> children;

  @override
  NodeElement createElement() => NodeElement(this);
}

/// Mounted element for [Node]: a NON-component element whose artifact
/// response in the rebuild hook is keyed reconciliation of its children —
/// no build contract.
class NodeElement extends PerceptionElement {
  /// Creates the element for [component].
  NodeElement(Node super.component);

  List<Element> _children = const [];

  /// The mounted child elements, in tree order. Exposed for testing.
  /// Do not use in production code.
  List<Element> get children => _children;

  Node get _node => perception as Node;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  /// The artifact response: reconcile the children against the current
  /// configuration. A config update reaches this hook automatically, so
  /// children reconcile on every in-place update.
  @override
  void performRebuild() {
    _children = updateChildren(_children, _node.children);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    for (final child in _children) {
      visitor(child);
    }
  }

  /// The owner has already unmounted the children. The list is emptied so
  /// that a reference kept to this element reports none, not the last tree
  /// it held.
  @override
  void unmount() {
    _children = const [];
    super.unmount();
  }

  /// Drops the reference to [child], which another parent is taking by its
  /// [GlobalKey], or which a reconcile dropped before it threw. The tree
  /// unmounts whatever is still a child of this element when this element is
  /// unmounted, so nothing is torn down here.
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
