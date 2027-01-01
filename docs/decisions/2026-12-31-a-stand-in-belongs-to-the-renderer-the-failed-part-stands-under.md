---
status: accepted
date: 2026-12-31
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-stand-in-belongs-to-the-renderer-the-failed-part-stands-under"
  surfaces:
    - "packages/tree/lib/src/holding_element.dart"
    - "packages/tree/lib/src/render_tree.dart"
    - "packages/tree/lib/src/element.dart"
  obsoletes: []
  updates:
    - "the-renderer-says-what-stands-in-place-of-a-failed-subtree"
    - "a-build-that-throws-is-held-at-its-element"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-aqx"
  legacy-id: null
---

# A stand-in belongs to the renderer the failed part stands under

Without this entry: a later change would let a moved failed part carry the stand-in of its old renderer into another one, or build the part again to get a new one

## Context and Problem Statement

A failed part keeps the stand-in that the renderer above it gave. An element
without a state that a global key moves is not built again when its component
is the same one, so a failed part took the stand-in of its old renderer along. In another
document that stand-in could have the name of one already there, and the paint
was refused. On a stage it was a part of another vocabulary, and the refusal
cost healthy parts beside it.

genesis#the-renderer-says-what-stands-in-place-of-a-failed-subtree rules who
answers for a failed part, and drops a stand-in only when the part builds
again. It does not say what becomes of one whose part moves.

## Decision Outcome

**D1. A stand-in belongs to the renderer that gave it.** When a move brings a
failed part under another renderer, its stand-in is dropped and the renderer it
stands under now says what stands there. With no renderer above, or beneath
another stand-in, an empty component stands there. A part that stays under its
renderer keeps its stand-in.

**D2. The new answer is made from the first report.** Nothing is built and
nothing is reported for the sake of a stand-in. Some parts are built again at
every move, whether they failed or not, as a state is. For those the build
answers: the renderer is not asked with the first report, and a build that
fails there is a new error with a report of its own.

**D3. A stand-in that is dropped by a move is never active in the new place.**
It leaves with its old place and is unmounted when the flush ends. So no
renderer ever meets the vocabulary of another one through a stand-in.

**D4. Only the outermost stand-in is replaced.** What stands beneath it goes
with it. A failure under a renderer that moves along keeps its stand-in.

**D5. An error of the new answer rises from the move.** The part is then
without a stand-in, and the next place that takes it asks for one, the old
place included.

### Which calls were the agent's

All of them. The rejected way was to have the moved part built again at its new
place. That runs the failed build a second time only because it failed.

### Relation to existing entries

* genesis#the-renderer-says-what-stands-in-place-of-a-failed-subtree. Its D3
  gains a second moment at which a stand-in is dropped. Its D4 and D5 hold for
  an answer that a move asks for, as for any other.
* genesis#a-build-that-throws-is-held-at-its-element. The sentence of its D3 on
  when a stand-in is replaced gains the same moment. Its rule that nothing is
  built again because it failed stands, and is the reason for D2.
* genesis#element-takes-flutters-inactive-lifecycle. Its D3 stands, and so does
  genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico. The base
  element gains no member, callback or override point. The step in the move is
  declared beside it, and only an element that holds errors has it.

### Consequences

* Good, because a failed part can move between renderers at the cost of itself
  alone.
* Good, because each renderer keeps the names of its stand-ins apart without
  knowing of another renderer.
* Bad, because a renderer may be asked about a failure that was reported long
  before the part came to it.
* Bad, because a part that is built again at its move shows nothing when one of
  its hooks throws there, until it is built again.

### Confirmation

`packages/tree/test/error_stand_in_test.dart` and
`packages/typesetting/test/error_stand_in_test.dart`.

This entry is falsified by a failed part that shows the stand-in of a renderer
it no longer stands under, or by a part that is built again, or an error that
is reported again, only to get a stand-in.
