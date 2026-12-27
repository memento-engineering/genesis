---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "typesetting-split-build-calls-made-without-the-owner"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/render_tree.dart"
    - "packages/typesetting/lib/src/stage_render_owner.dart"
    - "packages/typesetting/lib/src/frame_record.dart"
    - "packages/dialogue/lib/src/surface.dart"
  obsoletes: []
  updates:
    - "render-tree-and-binding-build-calls-made-without-the-owner"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
    - a-stage-keeps-only-its-last-frame-record
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
  bead: "genesis-0pd"
  legacy-id: null
---

# Typesetting split: build calls made without the owner

Without this entry: A frame that throws rethrows once and schedules nothing; a failed build is not rendered or painted. A change that lets a failing frame paint a half-built tree or schedule its own follow-up brings back a loop a deterministic fault never leaves.

## Context and Problem Statement

Moving `genesis_typesetting` onto the render tree and the binding
(genesis#typesetting-is-a-renderer-on-the-shared-render-tree, bead
genesis-0pd) was built in an unattended run. The calls below were made in
that run, with no human in the loop. One of them changes a call of the run
before it
(genesis#render-tree-and-binding-build-calls-made-without-the-owner D2).

## Decision Outcome

**D1. A frame that throws is one bounded event.** This replaces D2 of
genesis#render-tree-and-binding-build-calls-made-without-the-owner.

* When the build step throws, the tree is half reconciled. No renderer is
  brought up to date or painted in that frame. The first frame that builds
  afterwards makes every children list again.
* In the render and paint steps each renderer gets its turn even when
  another one throws, and a `childrenChanged` that throws does not stop the
  other lists of its step.
* The first error is rethrown when the frame is over. A frame that threw
  schedules no further frame. What it left is served by the next frame that
  is asked for: by a mark, by a paint a render object asks for, or by
  `scheduleFrame`.
* A mark that a notifier makes in the render or paint step of a frame that
  throws is delivered inside that frame, so it asks for no frame either. The
  element it marked builds in the next frame that is asked for.
* A direct `update` of a render element that throws part way leaves that
  element's children list owed, for the next frame that is asked for.
* A `childrenChanged` that throws is called again in the next frame that is
  asked for, though the list is the same by then.

The earlier call let a failing frame paint and schedule its own follow-up.
Under it a painter that marks its tree and throws every time ran without
end in microtasks, 1000 paints in one turn of the event queue in a probe.
It also broke
genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over D3,
which the stage must keep: a throwing pass schedules no follow-up and
nothing is retried by itself.

**D2. A render owner hears of a build beneath it.**
`RenderOwner.rebuiltBeneath(above)` is called in the render step for each
element the build step rebuilt that is not a render element and stands in
that owner's tree, also in the frame that follows a failed build. An
override that throws does not stop the step. A stage uses the hook to take
a frame, with a record of its own, for a build that changed no region, as
it did before the split.

**D3. `FrameRecord.rebuilt` is the build step's list.** It holds the
elements the frame's build rebuilt from the dirty queue, for the whole
element tree. With two stages under one binding, each stage that takes the
frame records the same list. A stage takes a frame only when an element in
its tree was rebuilt or one of its regions asked for layout or paint.

**D4. A first frame that throws leaves the stage mounted.** The mount and
the first frame are two steps of `TreeBinding.attachRoot`. When the frame
throws, the error leaves `attachRoot` and the root stays attached. Before
the split the frame was part of the mount and a throw unwound it.

**D5. `DialogueSurface` may be given a binding.** With one it mounts its
tree through `TreeBinding.attachRoot`, on the binding's owner; an owner
that is not the binding's is refused. Without one it mounts on the bare
owner, as before. The console passes one, because it shows the tree on a
stage.

**D6. An element's region is read through a testing getter.**
`TextElement.region`, `BoxElement.region` and `StageElement.region` are
`@visibleForTesting`. The base keeps `RenderElement.renderObject` protected
(genesis#the-render-tree-is-a-third-tree-that-only-shows), and a consumer
reads `grid`, `frames` and `flushCount` from `StageElement`.

**D7. Where a stage's frames differ from before the split.** Each of these
follows from a rule of the base and was kept.

* A mark made while the root mounts is served by frame 0, which
  `TreeBinding.attachRoot` runs after the mount. Before, frame 0 was painted
  inside the mount and such a mark got a frame of its own.
* Dirty regions paint by their depth in the render tree, parents first,
  then in the order the regions were created. Before, the order was by
  depth in the element tree. The two differ only between regions of
  separate branches, so in what a throwing painter leaves unpainted.
* A region that a `GlobalKey` takes back unchanged, to the stage that has
  shown it, is not painted again and is not in `FrameRecord.repainted`. The
  bytes are the same: before, the repaint was identical and emitted none.
  One case differs in bytes: when a build fails after it moved a keyed
  child, the old library painted the parent that child had left, and with
  it whatever the failed build had already changed beneath, such as a new
  box title. The new library shows that change when the box is next
  painted.
* Where a `GlobalKey` puts a stage is judged in the render step of the
  frame and not while the build activates it, because the component above
  it may be replaced in the same build. A stage that does stand inside
  another stage after the build throws `StateError` from the render step of
  every frame, and is neither laid out nor painted. A stage that mounts
  inside another stage is still refused by the build.
* A region that joins a stage after the render step of a frame, moved there
  by a direct update from a paint callback, is painted in the next frame,
  once the stage has placed it.
* A stage that a `GlobalKey` moves is not rebuilt by the move. The root of a
  render tree finds its binding without a dependency, because the binding
  of a tree never changes.
* When a painter throws inside the subtree paint of a region above it, the
  regions of that subtree the paint did not reach are owed, dirty or not,
  and the next frame that is asked for paints them. Before, a clean region
  the ancestor had blanked stayed blank.
* When a layout throws after it moved regions, the layout that serves it
  still clears the cells they left. Before, those rows stayed on screen.

**D8. A stage reports the work it owes.** `StageRenderOwner.needsPaint` is
true while a relayout is owed, a dirty region waits, or a build beneath the
stage has a frame to record, and for nothing else: a repaint asked for
during the paint step that the same step still served leaves nothing owed.
The binding gives the stage its paint step in the next frame that runs, and
schedules that frame itself unless the frame before threw. A parent region
remembers where it placed each child, so the stage a region left clears its
cells even when another stage has laid the region out first. A region that
asks for a relayout while it is in no stage remembers it, and the stage
that takes it lays out.

### Consequences

* Good, because one failing build, painter or sink costs one error and
  cannot hold the event loop.
* Bad, because after a frame that threw, what it left waits until something
  asks for a frame. A driver that wants it sooner calls `scheduleFrame`.
* Bad, because a consumer that read a half-reconciled tree's output after a
  failing build now sees the output of the frame before.

### Confirmation

`packages/tree/test/binding_test.dart` pins D1.
`packages/typesetting/test/failing_frame_parity_test.dart`,
`packages/typesetting/test/lifecycle_test.dart` and
`packages/tree/test/render_hook_regression_test.dart` pin D2.
`packages/typesetting/test/paint_order_test.dart` and
`packages/typesetting/test/key_move_regression_test.dart` pin D7.
`packages/typesetting/test/owed_work_regression_test.dart` pins D8.
`packages/typesetting/test/failed_reconcile_regression_test.dart` pins what
a reconcile that throws part way leaves a stage showing.
`packages/typesetting/test/render_region_test.dart` pins D3.
`packages/typesetting/test/stage_test.dart` pins D4.
`packages/dialogue/test/surface_binding_test.dart` pins D5.
