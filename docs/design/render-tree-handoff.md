# Handoff: the render-tree refactor in genesis

> **Landed 2026-12-27.** The branch `feature/render-tree` is on `main` as one
> commit, 229520d, and is released: `genesis_tree` 0.7.0-dev.1, and
> `genesis_taxonomy`, `genesis_typesetting`, `genesis_dialogue` and
> `genesis_consent` 0.2.0-dev.2, all on pub.dev. Read the code on `main` now;
> where this document says "the branch", it means what is on `main`. Each
> package's CHANGELOG lists what broke and what to write in its place.
> `origin/feature/render-tree` is kept for its history.


As of 2026-12-25. For a session that designs on top of this refactor and did
not see the design session. It is an index: what to read, what is settled, and
what can still change.

## Where things are

| What | Where |
|---|---|
| The approved design | branch `design/genesis-l71`, `docs/design/render-tree-and-global-keys.md` |
| The design that replaces its sections 7.1 and 7.3; every point in it is ruled by the owner, the last on 2026-12-26 | branch `design/genesis-26p`, `docs/design/data-renderer-changes-and-perception-retired.md` |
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
| genesis-0pd | closed: built on `feature/render-tree`, not yet on main | `genesis_typesetting` renders through the render tree; `Stage` no longer drives the frame. |
| genesis-26p | designed and built on `feature/render-tree` (2026-12-26, at `3e6186a`) by six beads, all closed: genesis-9ld, genesis-6ex, genesis-wwe, genesis-ibf, genesis-did, genesis-ubx | `genesis_perception` is retired, and the data renderer reports what changed. It will be built as six beads. |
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

Two entries record the typesetting split, the first the design the owner
approved and the second the calls made while building it:

- `genesis#typesetting-is-a-renderer-on-the-shared-render-tree`
- `genesis#typesetting-split-build-calls-made-without-the-owner`

They amend `genesis#a23-typesetting-is-a-render-branch-vocabulary-not-a-paint-de`,
`genesis#a24-genesis-typesetting-as-built-render-branch-surface-ai`,
`genesis#adr-0004-render-backends`,
`genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces`,
`genesis#a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one` and
D2 of `genesis#render-tree-and-binding-build-calls-made-without-the-owner`.

The public contract of what is built is in `packages/tree/README.md` on
`feature/render-tree`, section "Frames and the render tree", and in
`packages/typesetting/README.md`.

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
- **Typesetting.** `Box`, `Text` and `Stage` are render components. Their
  elements hold no geometry: `RenderRegion` and `RenderBox`, `RenderText`,
  `RenderStage` hold rect, layout and paint. `StageRenderOwner` replaced
  `StageBinding`. A stage is mounted through `TreeBinding.attachRoot`, need
  not be the root, and several stand under one binding. No deprecated alias
  was kept.
- **A frame that throws.** It rethrows its first error once and schedules no
  further frame. A failed build is not rendered or painted. What the frame
  left is served by the next frame that is asked for, by a mark or by
  `scheduleFrame()`.
- **Reactive primitive.** `state_notifier`.

## What can still change

- The API of `TreeBinding`, `rendering.dart` and `data.dart` is built and
  reviewed, and experimental until perception stands on it too. Typesetting
  does, and added two members to the base: `RenderOwner.rebuiltBeneath` and
  an overridable `RenderOwner.needsPaint`.
- Everything under genesis-mcx: the provider alignment, the Locator interface
  (hidden until it is designed), and whether `TreeLifecycleParticipant`
  survives. The owner's first thought is to drop it.
- The data renderer is built on the branch (2026-12-26), on the design of
  `design/genesis-26p`, ruled in full by the owner. `genesis_perception` is
  gone. The root of a data tree is `Document(painter:, child:)`; a painter
  extends `DataPainter`, may hold state and holds what it writes on;
  `JsonPainter`, `MarkdownPainter` and `XmlPainter` are made with their sink;
  `ChangePainter` keeps a plain copy of the document and gives what changed
  with `take()`; `JsonPatchFormatter` writes that as a JSON Patch; `JsonData`
  shows a JSON-able value. All of it is experimental until the branch lands
  and a consumer stands on it. A build that throws still costs the whole
  binding its frame; holding it to the subtree is genesis-h23, not designed.
- The shape of genesis-edx, which follows genesis-mcx.

## What not to assume

- Sections 7.1 and 7.3 of the approved design no longer hold. Do not design
  on `Report(onPaint:)`, on the `Formatter` interface, or on anything in
  `genesis_perception` (`PerceptionContext`, `PerceptionOwner`,
  `StatelessPerception`, `serializePerceptionFragment`,
  `projectPerceptionTree`): all of it is going.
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
- A `Stage` does not mount on a bare `BuildOwner`: it throws a `StateError`.
  A surface that shows a stage is given a binding
  (`DialogueSurface(registry: ..., binding: TreeBinding())`).
- A stage's frames are not exactly those of before the split. The stated
  differences are D7 of
  `genesis#typesetting-split-build-calls-made-without-the-owner`.
- The grid's and lenny's own elements are not migrated. Each repository gets
  its own bead, which genesis-7wr lists.
