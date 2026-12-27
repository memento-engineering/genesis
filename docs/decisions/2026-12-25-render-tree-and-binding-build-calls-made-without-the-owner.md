---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "render-tree-and-binding-build-calls-made-without-the-owner"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/render_tree.dart"
    - "packages/tree/lib/src/data_renderer.dart"
    - "packages/tree/lib/src/data_painters.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by:
    - a-binding-with-frames-disabled-schedules-none-and-still-pumps-one
    - a-document-tells-its-painter-what-changed
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
    - an-error-at-unmount-is-reported-and-every-unmount-still-runs
    - typesetting-split-build-calls-made-without-the-owner
  bead: "genesis-5vo"
  legacy-id: null
---

# The render step, the frame's schedule and the data formats: calls the design left open

Without this entry: A later change would read reorders from the list flush() returns, drop a frame after a reconcile made inside one, or change what a formatter writes for an edge case.

## Context and Problem Statement

The design of the render tree, the binding and the data renderer
(genesis#the-render-tree-is-a-third-tree-that-only-shows,
genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary,
genesis#the-data-renderer-ships-in-genesis-tree-with-sequence) left a number
of cases open, and one of its statements did not hold against the code: it
has the render step read the list `BuildOwner.flush()` returns to find
reorders, and that list holds only the elements built from the dirty queue,
not those an update cascade rebuilt. Bead genesis-5vo built the three with no
person in the loop, so the calls below are an agent's.

## Decision Outcome

**D1. How the render step learns what changed.** A render element marks its
own children list when it is rebuilt, by any route. A render element that
joins a render tree marks its render parent and itself; one that leaves
marks its render parent. An element in the list `flush()` returned that is
not a render element marks the render element above it. A marked element
has its children collected again by a walk down from it that stops at each
nearest render element. A direct `Element.update` outside a frame is seen
through the render elements it rebuilds; a driver that reconciles only
other elements calls `RenderOwner.markAllChildrenDirty()`.

**D1a. What a render owner hears.** `RenderOwner.requestPaint(object)` means
that this object has to be painted: it said that what it shows changed, or
it joined the tree, the root included. An object that comes back to the tree
it left is not reported when it did not change while away and the tree had
no paint owed when it left. A children list that changes marks the tree for
paint and is reported to the object whose list it is, through
`RenderObject.childrenChanged`, and not through `requestPaint`.

**D2. A frame that throws still shows the tree.** Every step of a frame runs
even when an earlier one throws, and the first error is rethrown when the
frame is over. After a build that threw, every render tree collects all of
its children lists again, because the list of what was rebuilt is lost. A
`childrenChanged` that throws does not stop the other lists of that step.

**D3. A root that is out of the element tree is not shown.** While the
element of a render root is inactive, between the reconcile that dropped it
and its unmount, its owner is neither brought up to date nor painted. What
it owes stays owed, for a root that a `GlobalKey` takes back.

**D4. When a frame is scheduled.** A frame runs in one microtask. Outside a
frame, a mark the owner announces, a paint a render object asks for and a
children list that is marked each schedule one. Inside a frame none of them
schedules anything at once. When the frame is over the binding schedules
the next one if a build, a children list or a paint is still owed, if
`scheduleFrame` was called while it ran, or if the owner announced a mark
that no build step followed, since the owner announces once and then waits
for a flush. A painter or a build that marks its own tree in every frame
therefore runs frames without end; that is a program error and the binding
does not guard against it.

**D5. When a held mark runs.** `TreeBinding.deferMark` never runs the mark
inside the call. A mark that arrives during the build step runs when that
step is over. Any other mark runs in a microtask, or before or after the
build step of a frame that comes first.

**D6. What the binding refuses.** Each of these throws `StateError`: a
binding on an owner whose `onNeedsFlush` is claimed; `attachRoot` with a
root attached, or on an owner that holds a root of its own; `pump`,
`attachRoot`, `detachRoot` and `dispose` called while a frame runs, while
the root is being mounted, while the tree is being taken down, or while the
owner is building or unmounting outside a frame. A refusal changes nothing.
`dispose` finishes, and gives the callback back, even when taking the tree
down throws.

**D7. What makes a root.** A render element is the root of a render tree
when its `createRenderOwner()` returns an owner. A root needs a binding
above it and throws `StateError` without one. A render element that is not
a root and has no render element above it is in no render tree and shows
nothing; that is not an error. A render object attaches only under a parent
whose `acceptsChild` takes it, and a refusal throws `StateError` naming both
types.

**D8. Members the design did not name.** `RenderObject.children`,
`acceptsChild` and `childrenChanged`; `RenderElement.enclosingRenderObject`;
`RenderOwner.requestPaint`, `markAllChildrenDirty`, `needsFlush` and
`hasActiveRoot`; `TreeBinding.scheduleFrame`, `rootElement` and `deferMark`.
The binding provides itself to the tree under a private type, so a provider
of a `TreeBinding` in the tree is never taken for the binding of that tree.
`TreeBinding.maybeOf` registers a dependency that never notifies.

**D9. What the data vocabulary accepts.** A `Field` holds null, a `bool`, a
`num` or a `String`; the component also takes an enum and shows its name;
any other value throws `ArgumentError`. This is narrower than perception's
`Field`, which also takes a `Duration`, a `DateTime` and other objects. A
field is repainted when its new value is written differently, so `1.0`
replaces `1` and one NaN does not replace another. A `Report` whose child shows more than one datum throws
`StateError` when it paints, and one that shows none does not paint.

**D10. What the formatters write.**

* JSON: one line, `{root.name: value}`. A node with two children of one
  name, NaN and an infinity throw `StateError`.
* Markdown: a node writes its fields before its groups and lists, because a
  list item that followed a group would read as part of it. A sequence
  keeps its order. Names and values are written as they are, with three
  changes: a line break is `<br>`, a backslash and a pipe in a table cell
  are `\\` and `\|`, and a field name that starts with `[` is written with
  `\[`. Null is `null`. A sequence is a table when every child is a node
  that holds only fields, no child holds two fields of one name and at
  least one holds a field; otherwise its children are written one level
  deeper.
* XML: no declaration, no whitespace between elements. A name that is not an
  XML name throws `StateError`, and so does a value with a character XML
  cannot carry; nothing is written when it throws. A carriage return is
  written as `&#13;`.

### Consequences

* Good, because a reorder done by an update cascade is shown, which the
  design's rule missed.
* Good, because one failing build or painter does not blank the other
  renderers of the tree.
* Bad, because a render element collects its children on every rebuild, also
  when nothing beneath it moved. The walk stops at the nearest render
  elements, so its cost is the element's own fan-out.
* Bad, because a value perception shows today, such as a `Duration`, is
  refused by this `Field` until that question is ruled on.

### Confirmation

The tests in `packages/tree/test/`: `binding_test.dart`,
`render_tree_test.dart`, `data_renderer_test.dart`, `formatter_test.dart`,
`formatter_property_test.dart`, `render_layering_test.dart` and the
`*_regression_test.dart` files for the binding and the render tree.
