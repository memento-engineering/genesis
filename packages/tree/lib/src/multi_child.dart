/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'element.dart';
import 'component.dart';

/// A [Component] that carries a fixed, ordered list of child seeds directly in its
/// configuration — the MultiChildRenderObjectWidget analogue, and the
/// multi-child sibling of the single-child component seeds
/// (`StatelessComponent`/`StatefulComponent`/`HookComponent`).
///
/// A component component *builds* one child from a `build()` method; a
/// `MultiChildComponent` instead *declares* its children up front. Its
/// [MultiChildElement] keyed-reconciles them against the previous set on every
/// rebuild ([Element.updateChildren]): a child matched by key (or, when unkeyed,
/// by position) keeps its element identity across rebuilds; a child that appears
/// mounts; a child that vanishes is dropped and unmounts at the end of the
/// flush; and the resulting child order
/// follows [children]. The identical-config fast path is inherited unchanged —
/// a child component reused by `identical` instance prunes its subtree at reconcile
/// time.
///
/// `MultiChildComponent` is `abstract` deliberately: a component's `runtimeType` is its
/// reconciliation tag ([Component.canUpdate]), so a topology of distinct container
/// kinds (e.g. a Grid of Rigs of Steps) must subclass it once per kind — two
/// kinds sharing this base directly would reconcile into one another. A container
/// kind that means something subclasses this class, and [Fragment] is the kind
/// for children that have no container of their own. Subclasses pass their
/// children up and may add their own typed fields:
///
/// ```dart
/// class Grid extends MultiChildComponent {
///   const Grid(List<Rig> rigs) : super(children: rigs);
/// }
/// ```
abstract class MultiChildComponent extends Component {
  /// Creates a multi-child component configured with [children] (default empty),
  /// optionally [key]ed for keyed reconciliation by its own parent.
  const MultiChildComponent({this.children = const [], super.key});

  /// The ordered child configurations this component reconciles. Each may carry its
  /// own [Component.key] for keyed identity; unkeyed children match positionally. A
  /// key must be unique among siblings (asserted in debug by
  /// [Element.updateChildren]).
  final List<Component> children;

  @override
  MultiChildElement createElement() => MultiChildElement(this);

  @override
  @Deprecated('Use createElement instead.')
  MultiChildElement createBranch() => createElement();
}

/// A [MultiChildComponent] that shows what its children show, and nothing
/// itself. `const Fragment()` shows nothing.
///
/// Return one from a build that has to show no datum, or several, under a
/// parent it does not know:
///
/// ```dart
/// Component build(BuildContext context) =>
///     Fragment(children: [for (final name in names) Field(name, 'on')]);
/// ```
///
/// It makes no render object. What its children show attaches under the
/// nearest render object above, in the order of [children] and between what the
/// siblings of the fragment show.
///
/// The parent keeps its own rules. A `Document` shows one datum at its top and
/// refuses several, so a fragment directly under a `Document` may show one
/// datum at most.
///
/// It is final and has no fields of its own: for a container kind that means
/// something, subclass [MultiChildComponent].
final class Fragment extends MultiChildComponent {
  /// Creates a fragment of [children] (default empty), optionally [key]ed.
  const Fragment({super.children, super.key});
}

/// Mounted element for a [MultiChildComponent]: keyed-reconciles the component's declared
/// [MultiChildComponent.children] — the MultiChildRenderObjectElement analogue.
///
/// It carries no build contract of its own; its rebuild hook simply reconciles
/// the live child list against the component's children through
/// [Element.updateChildren], so a config update re-reconciles in place,
/// preserving the element identity of every matched child. Concrete and reusable across container kinds (like `StatelessElement`
/// across stateless seeds): a domain that needs no extra behaviour reuses it
/// verbatim; one that needs an artifact response may subclass it and extend
/// [performRebuild] after `super` (the RenderObjectElement pattern).
class MultiChildElement extends Element {
  /// Creates the element for [component].
  MultiChildElement(MultiChildComponent super.component);

  List<Element> _children = const [];

  /// The mounted child elements, in tree order. Exposed for testing.
  /// Do not use in production code.
  List<Element> get children => _children;

  List<Component> get _childComponents =>
      (component as MultiChildComponent).children;

  @override
  void mount(Element? parent, Object? slot) {
    // First reconcile is unconditional (the BuildableElement first-build idiom):
    // a freshly mounted container builds its child subtree immediately, so
    // mountRoot(component) yields a full tree without an external markNeedsRebuild.
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    _children = updateChildren(_children, _childComponents);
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

/// Legacy name for [MultiChildComponent].
@Deprecated('Use MultiChildComponent instead.')
typedef MultiChildSeed = MultiChildComponent;

/// Legacy name for [MultiChildElement].
@Deprecated('Use MultiChildElement instead.')
typedef MultiChildBranch = MultiChildElement;
