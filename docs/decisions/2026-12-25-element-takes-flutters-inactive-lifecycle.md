---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "element-takes-flutters-inactive-lifecycle"
  surfaces:
    - "packages/tree/**"
    - "packages/perception/lib/**"
    - "packages/typesetting/lib/**"
    - "packages/dialogue/lib/**"
  obsoletes: []
  updates:
    - "a31-branch-purity-invariant-lazy-dependent-set-decider-nico"
    - "adr-0001-foundations"
    - "mid-flush-dirty-must-target-a-descendant"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-ztf"
  legacy-id: null
---

# Element takes Flutter's inactive lifecycle: reconcile deactivates, the end of the flush unmounts

Without this entry: A later change would unmount a dropped child during reconcile again, or tear children down in an element's unmount, and so end the state of every component that moves; or it would cite the purity invariant to refuse the lifecycle callbacks on Element.

## Context and Problem Statement

An `Element` in `genesis_tree` was mounted once and unmounted once. Reconcile
unmounted a child the moment its parent dropped it, so a component that moved
to another parent in the same build was torn down and built again, and
whatever its `State` held ended: in the grid, one such move killed a running
process and started it again. A parent's `State.dispose` also ran before the
states beneath it.

genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico, folded
into Decision 3 of genesis#adr-0001-foundations, kept `Element` to identity,
keyed reconcile, dirtiness and one rebuild hook, and gave a test for any
addition: "if it is a callback the framework calls back into, it belongs in a
subclass". Flutter's inactive lifecycle is made of such callbacks, so that
rule refused it.

Nico Spencer ruled on 2026-12-24, in the design session of bead genesis-l71:
"i want to expand on Flutter's full inactive lifecycle in the spine. That
sounds more complete." He approved the design that follows from it the same
day. Bead genesis-ztf builds it.

## Decision Outcome

**D1. `Element` takes Flutter's lifecycle.** An element is initial, active,
inactive or defunct. Reconcile deactivates a child it drops and never unmounts
it. The owner unmounts every element that is still inactive when the flush
ends, deepest subtree first and children before parents.

**D2. `mounted` and `active` are two questions.** An element is mounted from
its mount to its unmount, the inactive interval included. It is active only
while it is in the tree. An inactive element is not built, and every member of
its `BuildContext` except `mounted` throws a `StateError`.

**D3. The callbacks of that lifecycle belong to `Element`.** `deactivate`,
`activate`, `deactivateChild` and `forgetChild` are members of the base class,
and `State` has `deactivate` and `activate`. This is a second sanctioned
exception to the purity invariant of
genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico and of
Decision 3 of genesis#adr-0001-foundations, beside inherited-value
propagation. The invariant holds for everything else: no rendering, gestures,
post-frame callbacks, timers or listeners on `Element`.

**D4. Disposal is the end of the flush.** `State.dispose` runs once, when the
owner unmounts the element, after the states beneath it. It runs after the
build pass, so the ancestry rule of
genesis#mid-flush-dirty-must-target-a-descendant does not reach it: a
`dispose` may mark any element dirty, and that element builds in the next
flush.

**D5. A reconcile made outside a flush is finished by a flush.**
`BuildOwner.finalizeTree()` is public and does what the end of a flush does. A
reconcile made outside a flush that drops an element calls `onNeedsFlush`, as
a mark does; this amends the sentence of genesis#adr-0001-foundations that
ties `onNeedsFlush` to the dirty set alone. `unmountRoot()` finalizes before
it returns, and so does a root mount made outside a flush that left no
element dirty.

**D6. An element that owns children follows the lifecycle.** It drops a child
with `deactivateChild`, overrides `forgetChild` to let go of a child that
another parent took, and does not unmount its children in `unmount`. This
binds every element subclass in genesis and in its consumers.

### Consequences

* Good, because a component can keep its element, its state and its subtree
  across a move, which is what a global key needs.
* Good, because disposal order is the one Flutter authors already know:
  children first.
* Bad, because every consumer's element that owns children changes, and a test
  that drove an element by hand sees a disposal only after the tree is
  finalized.
* Bad, because the base class is larger than the purity invariant allowed.

### Confirmation

`packages/tree/test/element_lifecycle_test.dart` pins D1, D2, D4 and D5.
