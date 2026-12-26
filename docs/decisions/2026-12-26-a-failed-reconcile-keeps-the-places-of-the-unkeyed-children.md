---
status: accepted
date: 2026-12-26
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-failed-reconcile-keeps-the-places-of-the-unkeyed-children"
  surfaces:
    - "packages/tree/lib/src/element.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-cu6"
  legacy-id: null
---

# A failed reconcile keeps the places of the unkeyed children it let go

Without this entry: A later change would match the unkeyed siblings of a child whose replacement threw one place off, and lose their state.

## Context and Problem Statement

An unkeyed child is matched by its position among its unkeyed siblings. When a
reconcile drops such a child and the build of its replacement throws, the
parent holds one child fewer, by D3 of
genesis#a-failed-build-leaves-no-element-unheld-and-is-finished. The siblings
after it then moved up one place in the parent's list. The next reconcile
matched each with the component of the place before it, and a sibling that had
nothing to do with the failure lost its state.

The children of a render element did not have this. The wrapper around each
one held its place while the child was gone. Since
genesis#a-render-element-finds-its-render-parent-by-walking-up there is no
wrapper, and a stage `[Text, Counter]` whose first child was replaced by one
that threw showed the counter at zero once the replacement built. The children
of a `MultiChildComponent` had always behaved so.

## Decision Outcome

**D1. A child that a failed reconcile let go leaves its place empty.** The next
`updateChildren` counts that place when it matches the unkeyed children by
position, and makes a new element there. Each sibling is matched where it
stood before the failure. This holds through any number of failures, until a
reconcile returns.

**D2. It holds for every element that calls `updateChildren`**, not only for
render elements. The matching is in `Element`, and one rule for the position of
an unkeyed child serves all of them.

**D3. The parent still holds no child it dropped.** The empty place is known to
the parent's `Element` alone: `visitChildren` does not visit it, and
`forgetChild` is called as before. An element that owns children has nothing to
do for it.

These calls were an agent's, made when a review of bead genesis-cu6 found the
lost state. Accepting the loss was the other choice. It was not taken, because
that bead says that what a renderer shows does not change.

### Consequences

* Good, because a child whose build throws costs no unkeyed sibling its state.
* Bad, because every `Element` has one more field, which is null except after
  such a failure.
* Neutral, because a list that no longer declares the failed child is matched
  as if nothing had failed: the sibling that moves up into its place is a new
  element, as it is after any unkeyed removal of a child of another type.

### Confirmation

`packages/tree/test/failed_build_retry_regression_test.dart` pins D1 for
an element that is no render element, and `packages/typesetting/test/render_tree_test.dart`
pins D1 for `Stage` and `Box`.
