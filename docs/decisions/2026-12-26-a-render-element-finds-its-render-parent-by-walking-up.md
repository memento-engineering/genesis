---
status: accepted
date: 2026-12-26
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-render-element-finds-its-render-parent-by-walking-up"
  surfaces:
    - "packages/tree/lib/src/render_tree.dart"
  obsoletes:
    - "a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one"
  updates:
    - "the-render-tree-is-a-third-tree-that-only-shows"
    - "typesetting-is-a-renderer-on-the-shared-render-tree"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-cu6"
  legacy-id: null
---

# A render element finds its render parent by walking up, and no element stands around a render child

Without this entry: A later change would put an element or an inherited link around each render child again, or a render field on every element, to tell a render element where to attach.

## Context and Problem Statement

A render element attaches its object under the render object above it, so it
has to find the render element above. D6 of
genesis#the-render-tree-is-a-third-tree-that-only-shows did that with an
inherited link: a render element with children wrapped each child's component
in an inherited component that named it, and a child read the nearest link. The
reason was that `Element`'s parent pointer stays private. It dates from when
the render element was in `genesis_typesetting`. It is in `genesis_tree` now,
which reads the parent through an accessor of its own.

The wrapper needed a rule of its own. When it carried the child's key, two
elements answered to one key, and an action router that looks a component up by
its id found both.
genesis#a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one therefore
gave the wrapper a key of another type, made from the child's key, so that the
child stayed the one element that answers to its key. D5 of
genesis#typesetting-is-a-renderer-on-the-shared-render-tree moved that key
into the base. This entry replaces the first of the two: there is no wrapper
left for it to rule on.

The wrapper cost one element for each render child, and a set of dependents
with each. A data tree of 2,000 records with 15 JSON values each mounted 90,006
elements, of which 30,002 were wrappers (desktop Dart VM, 2026-12-26).

Neither Flutter nor jaspr has such an element (both read on 2026-12-26). In
Flutter the render element walks up
(`packages/flutter/lib/src/widgets/framework.dart`; asserts left out):

```dart
RenderObjectElement? _findAncestorRenderObjectElement() {
  Element? ancestor = _parent;
  while (ancestor != null && ancestor is! RenderObjectElement) {
    ancestor = ancestor?._parent;
  }
  return ancestor as RenderObjectElement?;
}
```

In jaspr every element is handed the nearest render element at mount
(`packages/jaspr/lib/src/framework/framework.dart`):

```dart
_parent = parent;
_parentRenderObjectElement = parent is RenderObjectElement ? parent : parent?._parentRenderObjectElement;
```

## Decision Outcome

**D1. A render element finds its render parent by walking up.** It reads the
parent of its element, then the parent of that, and stops at the first
`RenderElement` or at the root. It does so when it mounts and when a
`GlobalKey` move activates it. The render step finds the render element above
a rebuilt element the same way.

**D2. No element stands around a render child.** A render element hands the
components of its children to `updateChild` or `updateChildren` as they are.
The element of a render child is the direct child of its render parent's
element, or of a component between them.

**D3. `Element` gains nothing for it.** The walk belongs to `RenderElement`.
jaspr's field was not taken: it is render state on every element, which D5 of
genesis#the-render-tree-is-a-third-tree-that-only-shows and
genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico rule out.

**D4. A render element attaches under the nearest one above it, whether or not
that one meant it as a child.** Before, only a wrapped child attached. A
render object still refuses one of another renderer.

**D5. A keyed child is the one element that answers to its key.** No code
enforces it any longer: no second element is made that could carry the key. An
element that a render element adds around a child in future does not carry the
child's key.

### What changes in the entries this one names

* genesis#the-render-tree-is-a-third-tree-that-only-shows: in D6 the inherited
  link lapses. Its parent pointer stays private to the package, and a
  `GlobalKey` move still takes the render object along.
* genesis#typesetting-is-a-renderer-on-the-shared-render-tree: D5 lapses.
* genesis#a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one: all of
  it is replaced, by D2 and D5.

genesis#genesis-perception-is-retired says among its consequences that
`visitChildren` of a data `Node`'s element does not give its children directly.
That was the wrapper, and is no longer so. No decision in that entry changes.

### Which calls were the agent's

Nico Spencer ruled on 2026-12-26 that the wrapper goes and that a render
element finds its parent by walking up as Flutter does: "yes". These calls were
an agent's, made when bead genesis-cu6 was written or built:

* that jaspr's field is not taken (D3);
* that D4 is accepted, and is not guarded against;
* that nothing deprecated stays behind for `renderScopeFor`;
* that `enclosingRenderObject()` still throws on an inactive element, as the
  inherited lookup did, where a bare walk would answer null;
* that a list whose reconcile threw may show less than it did, as the
  consequences below say;
* the edges to the three entries above.

### Consequences

* Good, because a render child costs one element, not two.
* Good, because a duplicate key among the children of a render element is
  reported with the key the author wrote.
* Bad, because every renderer that called `renderScopeFor` has to drop the
  call, and code that stepped over the wrapper in `visitChildren` has to stop.
* Bad, because a render element that loses a `GlobalKey` child to a build that
  then fails is now itself rebuilt to get the child back, where the wrapper
  was. Its `updateRenderObject` runs once more in that case.
* Bad, because a list of render children whose reconcile throws part way shows
  less until a build succeeds. A child that had already been replaced, or
  taken by its `GlobalKey`, before the throw stayed in its wrapper and was
  shown by the next frame. It is let go now, as it always was beneath a
  `MultiChildComponent`, and its place is empty. State it had gathered since is
  lost, and so is the state of a child taken by its `GlobalKey` when no parent
  takes it back in the next flush. Children that were only updated stay.
* Neutral, because a render ancestor adds one level of depth and not two, and
  the owner builds dirty elements in the order of their depth. Components that
  do not depend on each other can therefore build in another order, and
  renderers that mount in the same frame can paint in another order. Nothing
  promises either order, and what each shows is the same.

A wrapper also held the place of an unkeyed child whose replacement threw.
Nothing holds it now: the next reconcile matches the unkeyed siblings after
it one place off, and they lose their state, as they always did beneath a
`MultiChildComponent`. A keyed sibling keeps its state. This is accepted until
a build that throws leaves something in the failed child's place, which is a
design of its own. `packages/typesetting/test/render_tree_test.dart` pins it
for a stage and a box.

### Confirmation

`packages/tree/test/render_tree_test.dart` pins D1, D2 and D4,
`packages/tree/test/document_test.dart` and
`packages/typesetting/test/render_tree_test.dart` count the elements (D2), and
`packages/typesetting/test/render_scope_key_test.dart` pins D5.
`packages/typesetting/test/render_tree_test.dart` also pins what a stage shows
after a reconcile that threw.
