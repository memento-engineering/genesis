---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-render-tree-is-a-third-tree-that-only-shows"
  surfaces:
    - "packages/tree/lib/rendering.dart"
    - "packages/tree/lib/src/render_tree.dart"
  obsoletes: []
  updates:
    - "adr-0001-foundations"
    - "a11-layering-tree-owns-structure-composition-artifact-semant"
  obsoleted-by: null
  updated-by:
    - a-render-element-finds-its-render-parent-by-walking-up
  bead: "genesis-5vo"
  legacy-id: null
---

# The render tree is a real third tree that only shows, and its base ships in genesis_tree

Without this entry: A later change would hang what is shown on the element again, let a build read the render tree, or give a render object a resource to dispose.

## Context and Problem Statement

`genesis_tree` stopped at `Component` and `Element`. genesis#adr-0001-foundations
Decision 3 and genesis#a11-layering-tree-owns-structure-composition-artifact-semant
left what an element shows to each domain, and the package's README said the
layer was "deliberately not shipped" and had "no required shape". Typesetting
and perception each made the element itself do the showing, so an element was
both the reconciled identity and the thing painted, and the two packages
shared nothing.

The owner ruled on this in the design session of bead genesis-l71 (Nico
Spencer, 2026-12-24), and bead genesis-5vo built it.

## Decision Outcome

**D1. Three layers.** Configuration is `Component`, reconciliation is
`Element`, and rendering is `RenderObject`: a projection of configuration and
state. They are Flutter's `Widget`, `Element` and `RenderObject`.

**D2. The third tree is a real tree.** A render object knows its parent, its
children and its owner. Its children are held as a list on the object, in the
order of the elements that created them, so a painter walks the render tree
and never touches an element. It is not a set of objects hung on elements.

**D3. It only shows.** Nothing reconciles against the render tree and nothing
reads it to decide what runs. `RenderElement.renderObject` is protected, no
member of `BuildContext` returns a render object, and there is no analogue of
`LayoutBuilder`: no value flows from the render tree into a build. A render
object holds what is shown and no resource, so `RenderComponent` has two
verbs, `createRenderObject` and `updateRenderObject`, and nothing in the
layer is started, awaited or disposed. A process or other thing with a life
of its own belongs to a service that a provider holds; the render tree shows
the state that service projects.

**D4. The names.** The node, its component, its element and its owner are
`RenderObject`, `RenderComponent`, `RenderElement` and `RenderOwner`.
"Artifact" means what a renderer produces from a render tree, such as a
document or a frame of cells. It no longer names what an element owns.

**D5. The base ships in `genesis_tree`, outside the spine.** The four types
are exported by `package:genesis_tree/rendering.dart`. `element.dart` and
`build_owner.dart` import neither it nor a renderer, and `Element` gains no
render member: a render element is a subclass, as `RenderObjectElement` is in
Flutter.

**D6. A render element finds its parent through the tree.** A render element
with children wraps each child's component in an inherited link that names
it, and a render element that mounts or is activated reads the nearest link.
`Element`'s parent pointer stays private. A `GlobalKey` move takes the render
object along: it leaves the children of its old render parent and joins
those of the new one.

### Consequences

* Good, because typesetting and perception can share one base and one frame.
* Good, because a painter needs no element, so the same tree gives the same
  artifact.
* Bad, because "artifact" changes meaning: earlier entries and the grid's
  register use it for what an element or a leaf owns, and they are read with
  the old meaning until each is amended.
* Bad, because a renderer's elements each create one more object.

### Confirmation

`packages/tree/test/render_tree_test.dart` pins D2, D3 and D6.
`packages/tree/test/no_flutter_test.dart` and the import lines of
`packages/tree/lib/src/element.dart` and `packages/tree/lib/src/build_owner.dart`
hold D5.
