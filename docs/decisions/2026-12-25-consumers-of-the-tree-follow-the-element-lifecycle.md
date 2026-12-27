---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "consumers-of-the-tree-follow-the-element-lifecycle"
  surfaces:
    - "packages/dialogue/lib/src/surface.dart"
    - "packages/consent/lib/src/router.dart"
    - "packages/typesetting/lib/src/stage.dart"
    - "packages/typesetting/lib/src/render_region.dart"
  obsoletes: []
  updates:
    - "in-pass-frame-requests-buy-one-follow-up-for-work-left-over"
  obsoleted-by: null
  updated-by:
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
    - an-error-at-unmount-is-reported-and-every-unmount-still-runs
  bead: "genesis-ztf"
  legacy-id: null
---

# The surface, the router and the stage follow the element lifecycle

Without this entry: A later change would have DialogueSurface.apply return with removed components still mounted on an owner nobody flushes, let the consent ledger differ from the mounted tree after a disposal throws, keep a deactivated render element in the dirty-paint set, or leave a Stage uncalled after a pass that threw.

## Context and Problem Statement

genesis#element-takes-flutters-inactive-lifecycle changes when an element is
unmounted: at the end of a flush, and no longer inside the reconcile that
dropped it. Three packages in this repository drive the tree in ways that
depended on the old timing. `DialogueSurface.apply` reconciles with a direct
`Element.update` and has no flush of its own. `ConsentRouter` keeps a ledger
of the message the tree holds. The `Stage` of `genesis_typesetting` is the
driver that flushes, and its render elements keep their own parent links and
a dirty-paint set ordered by depth.

Bead genesis-ztf migrated them, and adversarial reviews found where the
first migration was wrong: a surface that never disposed what a failed apply
removed, a router that refused valid actions after a disposal threw, and a
stage that stopped drawing for good after one failed pass.

## Decision Outcome

**D1. An apply ends its own reconcile.** `DialogueSurface.apply` finalizes the
tree after its update, so the components a message removed are unmounted
before it returns. When the update throws part way, it finalizes as well and
rethrows the update's error. When the update leaves an element dirty, the
flush that builds that element unmounts them.

**D2. The surface says which message the tree holds.**
`DialogueSurface.appliedMessage` changes when the tree has taken a message,
before the disposals that message causes. `ConsentRouter.apply` records an
emission whenever the tree took it, also when a disposal then throws, so
routing follows the tree that is mounted.

**D3. A render element leaves the render tree when it is deactivated.** It
detaches from its render parent and leaves the dirty-paint set in
`deactivate`, and attaches and asks for a paint in `activate`.
`StageBinding.cancelRepaint` is public for that.

**D4. A stage that gave up a pass is called for the next mark.** A pass that
throws still schedules no follow-up, as
genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over rules.
The binding then assigns its `onNeedsFlush` callback again, so the owner
announces the next mark, and it reads `BuildOwner.needsFlush` after each
flush instead of inferring from the lifecycle phase whether work is left.

### Consequences

* Good, because a surface with no driver still disposes what it removes.
* Good, because a stage survives a throwing sink or `onFrame`.
* Bad, because `apply` can now throw from a disposal after the tree took the
  message; a caller that keeps a record reads `appliedMessage`.

### Confirmation

`packages/dialogue/test/surface_reconcile_test.dart`,
`packages/consent/test/router_test.dart`,
`packages/typesetting/test/failed_pass_test.dart` and
`packages/typesetting/test/lifecycle_test.dart`.
