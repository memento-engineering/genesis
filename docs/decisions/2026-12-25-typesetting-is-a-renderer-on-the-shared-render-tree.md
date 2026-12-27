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
  slug: "typesetting-is-a-renderer-on-the-shared-render-tree"
  surfaces:
    - "packages/typesetting/lib/**"
  obsoletes: []
  updates:
    - "a23-typesetting-is-a-render-branch-vocabulary-not-a-paint-de"
    - "a24-genesis-typesetting-as-built-render-branch-surface-ai"
    - "adr-0004-render-backends"
    - "a37-one-stage-per-treeowner-multi-component-render-surfaces"
    - "a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one"
  obsoleted-by: null
  updated-by:
    - a-render-element-finds-its-render-parent-by-walking-up
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
    - text-with-longer-grapheme-clusters-is-outside-the-same-bytes-promise
  bead: "genesis-0pd"
  legacy-id: null
---

# Typesetting is a renderer on the shared render tree

Without this entry: A typesetting element holds no geometry and no paint: regions do, and a stage is one render owner under a TreeBinding. A change that puts a rect on an element, lets a stage drive its own frame, or brings back one stage per owner undoes the split.

## Context and Problem Statement

In `genesis_typesetting` an element was also the thing that shows: its
`RenderElement` owned the rect, the layout and the paint
(genesis#a23-typesetting-is-a-render-branch-vocabulary-not-a-paint-de,
genesis#a24-genesis-typesetting-as-built-render-branch-surface-ai,
genesis#adr-0004-render-backends Decision 2). Its `Stage` created a
`StageBinding`, claimed `BuildOwner.onNeedsFlush` and ran the frame, so one
owner served one stage
(genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces).

The owner ruled that what is shown is a third tree
(genesis#the-render-tree-is-a-third-tree-that-only-shows), that a binding
drives the frame
(genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary),
and that typesetting moves onto both first (Nico Spencer, 2026-12-24, bead
genesis-l71). Bead genesis-0pd built it.

## Decision Outcome

**D1. Typesetting is a renderer on the shared base.** `Box`, `Text` and
`Stage` are render components of `package:genesis_tree/rendering.dart`.
Their elements hold no geometry. Typesetting's own `RenderComponent`,
`RenderElement` and `RenderParentLink` are gone, with no deprecated aliases:
the names would collide with the base's.

**D2. The cell protocol is `RenderRegion`.** One abstract render object
holds `rect` and `flowHeight` and carries `layout`, `performLayout`, `paint`,
`paintSubtree`, `markNeedsLayout` and `clearRect`. `RenderBox`, `RenderText`
and `RenderStage` extend it. The name is `RenderRegion` because `RenderBox`
is the object of `Box`. Layout stays the flow it was: placement, with no
constraints protocol.

**D3. `StageRenderOwner` replaces `StageBinding`.** It is the `RenderOwner`
of one stage and holds the surface, the dirty regions, the relayout flag and
the frame records. It lays out in the render step of the binding's frame and
paints, swaps, emits and records in the paint step. `StageBinding` goes with
no alias, since its work is now two classes: the frame is the
`TreeBinding`'s.

**D4. A stage needs a binding, and may share it.** A stage mounted under an
owner with no `TreeBinding` throws `StateError`. A stage need not be the
root component, and any number of stages stand under one binding, each with
its own sink and render owner. A stage inside another stage's render tree
throws. This replaces the rule of
genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces.

**D5. The wrapper key lives in the base.** The inherited link a render
element puts around each child, and the namespaced key that keeps it from
answering to the child's own key
(genesis#a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one), are
`RenderElement.renderScopeFor` in `genesis_tree`. The rule is unchanged.

**D6. What a stage emits does not change.** For a given tree a stage writes
the same bytes and records the same frames, frame for frame, when a frame
fails as well as when it does not. The few places where it does differ are
listed, each with its reason, in D7 of
genesis#typesetting-split-build-calls-made-without-the-owner.
genesis#a-render-element-paints-at-most-once-per-frame and
genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over stay in
force, read with "region" for "render element" and "frame" for "pass".

The owner approved the design these six points state (Nico Spencer,
2026-12-24). Three calls in it were the agent's, made when the bead was
written: the name `RenderRegion`, that nothing keeps a deprecated alias, and
that a stage refuses to mount without a binding.

### Consequences

* Good, because a terminal surface and another renderer, such as a report,
  can show one tree under one binding.
* Good, because a region moved by a `GlobalKey` keeps its object.
* Bad, because every consumer that mounted a `Stage` on a bare owner now
  mounts it through a binding, and every subclass of a typesetting element
  that overrode `paint` or `performLayout` now subclasses a region.

### Confirmation

`packages/typesetting/test/render_region_test.dart` pins D1 to D5.
`packages/typesetting/test/stage_test.dart` pins D6, and
`packages/typesetting/test/failing_frame_parity_test.dart` pins it for
frames that fail, against a record taken from the library before the split.
`packages/typesetting/test/owed_work_regression_test.dart` pins the
follow-up frames and what a failing frame leaves.
