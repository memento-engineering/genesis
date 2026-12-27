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
  slug: "a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/render_tree.dart"
  obsoletes: []
  updates:
    - "a37-one-stage-per-treeowner-multi-component-render-surfaces"
  obsoleted-by: null
  updated-by:
    - a-state-notifier-provider-is-two-providers-on-the-public-base
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
    - a-watch-that-finds-no-provider-does-only-the-spine-lookup
    - the-renderer-says-what-stands-in-place-of-a-failed-subtree
  bead: "genesis-5vo"
  legacy-id: null
---

# A binding drives the frame, and each renderer has its own vocabulary on the shared base

Without this entry: A later change would let a renderer's root claim the owner's flush callback again, or would give every renderer one shared vocabulary.

## Context and Problem Statement

`BuildOwner.onNeedsFlush` is one callback. The `Stage` of
`genesis_typesetting` claimed it and drove the frame itself, and
genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces recorded
the result: one `Stage` per owner, which had to be the render root. One owner
therefore served one renderer, and a second renderer in the same tree, such
as a report beside a terminal surface, had no step of its own after the
build.

The owner ruled on this in the design session of bead genesis-l71 (Nico
Spencer, 2026-12-24), and bead genesis-5vo built it.

## Decision Outcome

**D1. A binding drives the frame.** `TreeBinding` stands outside the tree on
one `BuildOwner` and claims its `onNeedsFlush`; a second claim throws. It
does what Flutter's `WidgetsBinding` does. A frame runs three steps in order:
build (`BuildOwner.flush()`), render (every registered `RenderOwner` brings
its render tree up to date) and paint (every `RenderOwner` whose tree
changed produces its artifact). `GlobalKey`s do not need a binding: they work
on a bare owner.

**D2. One claim on the flush per owner, any number of renderers.** The one
claim is the binding's. A renderer's root no longer claims the callback and
no longer drives frames; it registers its `RenderOwner` with the binding.
Several roots can stand in one element tree, each with a render tree and a
`RenderOwner` of its own, under the same providers. This replaces the rule of
genesis#a37-one-stage-per-treeowner-multi-component-render-surfaces that a
`Stage` is the one render root of its owner. Typesetting's `Stage` keeps
claiming the callback, on an owner that has no binding, until it moves onto
the binding.

**D3. Each renderer has its own vocabulary on the shared base.** A renderer
is a protocol on the base (its own `RenderObject` subclasses), a root
component and one or more painters. A render element attaches only under a
render object of its own protocol, and a root attaches under none. There is
no one vocabulary for every renderer.

**D4. The binding provides itself to the tree.** It mounts the root wrapped
in an inherited value, and a renderer's root finds it through the context
when it mounts.

**D5. A change that arrives during the build is held.** A notification that
arrives while the build step runs, from outside the element that is
building, is held by the binding and marks its dependents when the step is
over, so they build in the next frame. The provider registry and the
notifier provider deliver through it when the tree has a binding.

### Consequences

* Good, because a terminal surface and a report can show one tree, each in
  its own render tree, in one frame.
* Good, because a test runs one frame at once with `pump()`.
* Bad, because a renderer's root needs a binding above it, so a tree with a
  renderer is mounted with `TreeBinding.attachRoot`, not on a bare owner.

### Confirmation

`packages/tree/test/binding_test.dart` pins D1, D4 and D5.
`packages/tree/test/render_tree_test.dart` pins D2 and D3.
