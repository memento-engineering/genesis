// Shared test fixtures for the tree package.
//
// `Node`/`NodeElement` is the bare keyed-multichild container analog of
// perception's Node, kept as a TEST FIXTURE deliberately: `tree` core is
// artifact-agnostic (ADR-0001 Decision 3), so container primitives with
// domain meaning live with their domains. Tests use this analog to exercise
// keyed reconciliation and to prove non-component elements keep their own
// artifact response (ADR-0001 Decision 4).
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/element.dart'
    show deactivateRecursively, unmountRecursively;

/// Bare leaf component: its element has no children and no build contract.
class Leaf extends Component {
  const Leaf(this.tag, {super.key});
  final String tag;
  @override
  LeafElement createElement() => LeafElement(this);
}

/// Element for [Leaf]; the empty default [Element.performRebuild] hook.
class LeafElement extends Element {
  LeafElement(Leaf super.component);
}

/// Bare keyed-multichild container component (perception Node analog).
class Node extends Component {
  const Node(this.name, {this.children = const [], super.key});
  final String name;
  final List<Component> children;
  @override
  NodeElement createElement() => NodeElement(this);
}

/// Element for [Node]: a NON-component element whose artifact response in the
/// rebuild hook is keyed reconciliation of its children — no build contract.
class NodeElement extends Element {
  NodeElement(Node super.component);

  List<Element> _children = const [];

  /// Exposed for testing.
  List<Element> get children => _children;

  Node get _node => component as Node;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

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

  @override
  void forgetChild(Element child) {
    _children = [
      for (final held in _children)
        if (!identical(held, child)) held,
    ];
    super.forgetChild(child);
  }
}

/// Shows [initial] until its state is told to show something else.
class Host extends StatefulComponent {
  const Host(this.initial, this.onCreate);
  final Component initial;
  final void Function(HostState state) onCreate;
  @override
  State<Host> createState() {
    final state = HostState();
    onCreate(state);
    return state;
  }
}

/// State of [Host].
class HostState extends State<Host> {
  Component? _shown;
  void show(Component next) => setState(() => _shown = next);
  @override
  Component build(BuildContext context) => _shown ?? component.initial;
}

/// A component whose build throws `StateError('bomb')`.
class Bomb extends StatelessComponent {
  const Bomb();
  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

/// Every element of the subtree at [root] that satisfies [test], in tree order.
List<Element> elementsWhere(Element root, bool Function(Element e) test) {
  final found = <Element>[];
  void walk(Element e) {
    if (test(e)) found.add(e);
    e.visitChildren(walk);
  }

  walk(root);
  return found;
}

/// Takes [element] and its subtree down outside any reconcile, as the owner
/// does for a dropped subtree: deactivate parent before child, then unmount
/// children before parents. Rethrows the first teardown error.
///
/// For tests that drive one element by hand. A tree is taken down with
/// `BuildOwner.unmountRoot`.
void takeDown(Element element) {
  Object? firstError;
  StackTrace? firstStackTrace;
  deactivateRecursively(element);
  unmountRecursively(element, (error, stackTrace, _, _) {
    firstError ??= error;
    firstStackTrace ??= stackTrace;
  });
  if (firstError != null) {
    Error.throwWithStackTrace(firstError!, firstStackTrace!);
  }
}
