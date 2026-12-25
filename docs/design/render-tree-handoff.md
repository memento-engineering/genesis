# Handoff: the render-tree refactor in genesis

As of 2026-12-25. For a session that designs on top of this refactor and did
not see the design session. It is an index: what to read, what is settled, and
what can still change.

## Where things are

| What | Where |
|---|---|
| The approved design | branch `design/genesis-l71`, `docs/design/render-tree-and-global-keys.md` |
| This handoff | branch `design/genesis-l71`, `docs/design/render-tree-handoff.md` |
| The code | branch `feature/render-tree` on origin; its gate passes |
| The decisions | `docs/decisions/` on `feature/render-tree`, not on main |
| The beads | the genesis bead store (`bd show <id>` in the genesis checkout) |

Read the design without a checkout:

```bash
git show origin/design/genesis-l71:docs/design/render-tree-and-global-keys.md
```

The local worktree of `feature/render-tree` is `.claude/worktrees/render-tree`
under the genesis checkout. Design documents are never landed on main.

## Read in this order

1. The design, sections 1, 2 and 9: what the owner ruled, the three layers,
   the names.
2. Sections 3, 4 and 10: the element lifecycle, global keys, and the
   principle for a handle that is kept.
3. Sections 5, 6 and 7: the frame (`TreeBinding`), the render tree, renderers.
4. Section 8: services, processes and providers. Section 15: open points.
5. The beads below. Each states what binds without the design document.

## Beads

| Bead | State | What it is |
|---|---|---|
| genesis-l71 | closed | The design session. The owner approved it on 2026-12-24. |
| genesis-ztf | closed: built on `feature/render-tree`, not yet on main | The spine: the inactive lifecycle, global keys on `BuildOwner`, no lookup from an element that has left the tree. |
| genesis-5vo | closed: built on `feature/render-tree`, not yet on main | `TreeBinding` drives the frame; `genesis_tree` ships the `Render` cluster and a data renderer. |
| genesis-0pd | in progress | `genesis_typesetting` renders through the render tree; `Stage` no longer drives the frame. |
| genesis-26p | draft | `genesis_perception` renders through the data renderer. Five questions are open for the owner. |
| genesis-7wr | draft | The branch lands on main as one breaking release. |
| genesis-oqz | closed, on main | `genesis_tree` depends on `state_notifier` and ships `StateNotifierProvider`. |
| genesis-0vd | closed, on main | The lint for a value from `read` that is stored in a field. |
| genesis-mcx | design, not started | How the provider cluster aligns with the `provider` and `state_notifier` packages. |
| genesis-edx | draft, waits on genesis-mcx | A provider that can hold no value while it stays mounted. |

## Decisions

Three entries record the owner's rulings. They are in `docs/decisions/` on
`feature/render-tree`:

- `genesis#element-takes-flutters-inactive-lifecycle`
- `genesis#a-global-key-moves-an-element-and-finds-none`
- `genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal`

They amend `genesis#adr-0001-foundations` Decision 3,
`genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico`,
`genesis#a40-first-class-key-type-on-the-spine-seed-key-typed-key-del`,
`genesis#lifecycle-phase-guard-is-public-tree-api`,
`genesis#mid-flush-dirty-must-target-a-descendant` and
`genesis#release-mode-tree-invariants-throw-in-release`.

Three more entries record calls made while building the spine:

- `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished`
- `genesis#build-owner-entry-points-refuse-re-entry-and-announce-once`
- `genesis#consumers-of-the-tree-follow-the-element-lifecycle`

Three entries record the owner's rulings on the render tree, and a fourth
the calls made while building it:

- `genesis#the-render-tree-is-a-third-tree-that-only-shows`
- `genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary`
- `genesis#the-data-renderer-ships-in-genesis-tree-with-sequence`
- `genesis#render-tree-and-binding-build-calls-made-without-the-owner`

They amend `genesis#adr-0001-foundations` Decision 3,
`genesis#a11-layering-tree-owns-structure-composition-artifact-semant`,
`genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces` and
`genesis#a22-expression-row-tests-consume-genesis-perception-no-reinv`.

The public contract of what is built is in `packages/tree/README.md` on
`feature/render-tree`, section "Frames and the render tree".

## What is settled

- **Lifecycle.** An element is initial, active, inactive or defunct. Reconcile
  deactivates what it drops; the end of the flush unmounts it, children
  before parents. `mounted` includes the inactive interval and `active` does
  not. An element that owns children drops one with `deactivateChild`,
  overrides `forgetChild`, and never unmounts its children itself.
- **Global keys.** `GlobalKey`, `GlobalValueKey<T>` and `GlobalObjectKey`. A
  key moves an element with its state and its subtree. It finds nothing:
  there is no `currentState`, `currentContext` or `currentElement`. The
  registry is on `BuildOwner`; there is no `GlobalKeyScope`.
- **Kept handles.** A `State` takes a handle with `watch` in
  `didChangeDependencies`, replaces it when that runs again, and calls the
  stored handle from `dispose`. `read` is for a call made now. An element
  that has left the tree looks nothing up; a live element may still read
  while another `State` is disposed.
- **Disposal order.** `State.dispose` runs at the end of the flush, after the
  states beneath it. A provider's value is disposed after its subtree.
- **Names.** The `Render` cluster, `TreeBinding`, one vocabulary per renderer.
- **Reactive primitive.** `state_notifier`.

## What can still change

- The API of `TreeBinding`, `rendering.dart` and `data.dart` is built and
  reviewed, and experimental until typesetting and perception both stand on
  it. genesis-0pd may still add a member to the base.
- Everything under genesis-mcx: the provider alignment, the Locator interface
  (hidden until it is designed), and whether `TreeLifecycleParticipant`
  survives. The owner's first thought is to drop it.
- The answers to the five open questions on genesis-26p.
- The shape of genesis-edx, which follows genesis-mcx.

## What not to assume

- The lifecycle is not on main. The branch reaches main once, through
  genesis-7wr.
- `BuildOwner.finalizeTree()` does nothing while an element is still dirty,
  and `flush`, `finalizeTree` and `unmountRoot` throw when called from a build
  or a disposal. A driver schedules its flush from `onNeedsFlush`.
- After a build throws, the elements above it are unfinished until it builds
  again; they then rebuild next, in a pass of their own inside the same
  flush. `packages/tree/test/lifecycle_property_test.dart` checks the
  lifecycle over generated trees and is the place to add a new invariant.
- `BuildOwner.needsFlush` says whether a flush is owed. A driver that gives up
  a flush it scheduled assigns its `onNeedsFlush` callback again.
- The grid's and lenny's own elements are not migrated. Each repository gets
  its own bead, which genesis-7wr lists.
