---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-renderer-says-what-stands-in-place-of-a-failed-subtree"
  surfaces:
    - "packages/tree/lib/src/render_tree.dart"
    - "packages/tree/lib/src/holding_element.dart"
    - "packages/tree/lib/src/error_component.dart"
    - "packages/tree/lib/src/data_renderer.dart"
    - "packages/typesetting/lib/src/stage_render_owner.dart"
  obsoletes: []
  updates:
    - "a-build-that-throws-is-held-at-its-element"
    - "a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary"
  obsoleted-by: null
  updated-by:
    - a-stand-in-belongs-to-the-renderer-the-failed-part-stands-under
  bead: "genesis-w75"
  legacy-id: null
---

# The renderer says what stands in place of a failed subtree

Without this entry: a later change would show a failed part as an empty one again, let a callback choose what stands in its place, or ask a renderer without end for a stand-in that fails

## Context and Problem Statement

A subtree whose build threw was replaced by an empty component under every
renderer. A reader of a document or of a terminal could not tell a part that
is in error from a part that is empty. Flutter has one static builder for what
stands there. One owner here serves several renderers, each with a vocabulary
of its own, so one builder cannot answer for all of them.

Nico Spencer ruled on 2026-12-26, with "Ok" to Q3 of genesis-h23. The text it
answered is: "the nearest render root above says what stands there, through a
protected hook on the renderer, not a callback. Typesetting shows the message
as text; the data renderer shows a node that says the subtree is in error, so a
reader of a destination can tell. With no renderer above, an empty component."

## Decision Outcome

**D1. The renderer above a failed subtree says what stands in its place.** It
answers through a protected method that a renderer overrides, and not through a
callback. With no renderer above, or with one that says nothing of its own, an
empty component stands there.

**D2. What stands there says that the part is in error.** A document shows a
node that says so, and a reader can tell it from an empty part. A stage shows
the message as text. Neither shows the stack, which is in the report.

**D3. A stand-in is an ordinary part of what is shown, for as long as it
stands.** A painter reads it like any other datum. It is dropped when the
failed part builds again, and is never updated in place, so nothing of it lives
on in what replaces it.

**D4. The error of a renderer's own answer is not held by the element that
asked.** It rises like the error of a hook, and the next holder above asks in
its turn. Nothing guards against an answer that always throws.

**D5. A stand-in that fails is not answered by the renderer again.** An empty
component stands beneath it. The nesting ends there, and a flush always
finishes.

**D6. Choosing the stand-in of a failed subtree is the one place where the
engine asks a render owner what to mount.** The owner answers from the report,
and no render object is read for the answer.

### Which calls were the agent's

* The drop of the stand-in before the next reconcile, in D3.
* The empty component beneath a stand-in, in D5.
* That a document and a stage name an exception by its type when asking for its
  text throws. Their own answer then does not fail. The engine still guards no
  renderer's answer, as D4 says.
* That the holding element imports the render tree. The base element and the
  build owner still import nothing of it.

### Relation to existing entries

* genesis#a-build-that-throws-is-held-at-its-element. Of its rulings this entry
  changes only the clause of D1 that names `ErrorComponent` as the stand-in.
  That clause now holds only where no renderer is above, where the renderer
  does not override the method, or beneath a stand-in. The rest of that
  entry's rulings stands, D4 among them.
* The same entry has the consequence that a component that fails costs its own
  part of the tree and the rest is painted in the same frame. This entry bounds
  it. Where a component fails beside the one datum at the top of a document,
  its error node is a second datum there. The paint of that one document is
  refused and reported until the component builds again.
* genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary.
  Each renderer's vocabulary gains its stand-in.
* genesis#the-render-tree-is-a-third-tree-that-only-shows. Its D3, "nothing
  reads it to decide what runs", stands. The owner's ruling has a render owner
  asked, and not the tree it holds.

### Accepted limits

* A name that the author chose can clash with the name of a stand-in. The
  painter then refuses two siblings of one name, as it does for any two.
* The refused paint of a document with a failed component beside its top datum.
* An item of a list has no name in JSON, so only its two fields tell a stand-in
  there.

### Consequences

* Good, because a reader of any destination sees which part failed and why.
* Good, because each renderer answers in its own vocabulary, and a new one that
  says nothing still works.
* Bad, because the text of an exception now reaches whoever reads a document or
  a terminal, in every build mode.

### Confirmation

`packages/tree/test/error_stand_in_test.dart` and
`packages/typesetting/test/error_stand_in_test.dart`.

This entry is falsified by a failed part beneath a document that a reader
cannot tell from an empty one, by a callback that chooses the stand-in, or by a
stand-in whose failure keeps a flush from finishing.
