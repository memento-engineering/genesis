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
  slug: "a-step-that-throws-is-reported-and-buys-one-follow-up-frame"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/render_tree.dart"
    - "packages/typesetting/lib/src/stage_render_owner.dart"
  obsoletes: []
  updates:
    - "typesetting-split-build-calls-made-without-the-owner"
    - "in-pass-frame-requests-buy-one-follow-up-for-work-left-over"
    - "a-document-tells-its-painter-what-changed"
    - "a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary"
    - "build-owner-entry-points-refuse-re-entry-and-announce-once"
    - "render-tree-and-binding-build-calls-made-without-the-owner"
    - "typesetting-is-a-renderer-on-the-shared-render-tree"
    - "consumers-of-the-tree-follow-the-element-lifecycle"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
  bead: "genesis-3jo"
  legacy-id: null
---

# A step that throws is reported and buys one follow-up frame

Without this entry: a later change would throw a renderer's error out of the frame again, or let a renderer that fails every time run frames without end

## Context and Problem Statement

A frame of `genesis_tree` kept the first error that a renderer or a held mark
threw, and threw it when the frame was over. The caller of a frame is seldom
the one who can act on an error of a renderer, and one renderer that failed
made the whole frame look failed. The tree has since gained a way to report an
error to its owner.

Nico Spencer ruled on 2026-12-26:

* "Right, i'd rather an error bork the subtree and get an diagnostics report,
  as flutter does."
* "Ok", to Q5 of genesis-h23: a render step or a paint step that throws is
  reported, the other renderers get their turn, and nothing is drawn in its
  place.
* "i approve your recommendations and the doc", which changed the bound from no
  further frame to one.

## Decision Outcome

**D1. A step that throws is reported.** A render step or a paint step that
throws is reported to the owner of the tree. The other renderers get their
turn, and nothing is drawn in its place.

**D2. A held mark that throws is reported.** The marks after it run. In a
frame its report goes out with the frame's others. Outside a frame it goes out
when every held mark has run.

When a frame throws or reports, the marks that wait then run in that frame.
This holds also when the frame first fails while its reports go out, and for a
mark that a report handler defers. A delivery always follows them, so a frame
never ends with a report undelivered.

A mark that a held mark defers runs in the frame once. A longer chain waits
for its microtask.

**D3. One follow-up frame.** A frame that reported an error schedules at most
one more, and only for what was marked during it. A frame scheduled that way
that reports an error schedules none. What a failed step left owed asks for no
frame, also where it was marked earlier in the same frame, before that step
began. An explicit request for a frame counts as a mark.

**D4. What a frame still throws.** A frame throws what its build throws, a key
left at two places, a refusal of a call at the wrong time, and the error of a
report handler. Such a frame schedules none. The error of a disposal is not
among these. It is a report, so the bound of D3 holds for its frame, and that
of D5 for its flush.

**D5. An owner without a binding keeps the same bound.** A flush that reported
announces once for what was marked during it. The next flush, when it reports
too, announces nothing. The bound lasts until a flush reports nothing or a
mark is made outside a flush. What was held back stays visible as owed.

### Which calls were not the owner's

The owner ruled that an error is reported, and that a frame which reported
buys at most one more. The agent made these calls:

* An explicit request for a frame counts as a mark. It exists for a change the
  binding cannot see, so dropping it would lose that change.
* A mark on a render tree is told from owed work by when it was made. It
  counts when the step of that renderer that would serve it had begun. So a
  mark that the running step still serves may buy a frame that finds nothing
  to do, and a mark made earlier, which the failed step then left, buys none.
* A frame that threw or reported runs the marks still waiting, and delivers
  again after them. A mark left to its microtask would ask for an ordinary
  frame, outside the bound.
* How long the bound of an owner without a binding lasts.

### Relation to existing entries

How each entry this one updates is read from now on:

* genesis#typesetting-split-build-calls-made-without-the-owner. D1 is replaced
  for the render step, the paint step and held marks. It stands for what a
  frame still throws, and D4 stands for the same. In D7, a stage that stands
  inside another stage still fails the render step of every frame, and that is
  a report in each frame and no longer a throw. In D8, "schedules that frame
  itself unless the frame before threw" is read with the new bound. After a
  frame that reported, a stage's owed work gets a frame by itself only when no
  step of that stage failed, or when it was marked after the step that would
  serve it had begun. It never gets one after a follow-up that reported.
* genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over. D3
  becomes a report and one follow-up, for what was marked during the pass. The
  last sentence of D1, "A request raised during the follow-up is treated the
  same way.", is limited: a request raised during a follow-up that reports an
  error buys no frame, and its work stays owed. The rest of D1, and D2, stand.
* genesis#a-document-tells-its-painter-what-changed. Only the clause of D6 that
  the error leaves the frame is replaced: it is reported.
* genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary.
  The description of a frame in D1 gains the report: a renderer that throws is
  reported, and the frame goes on.
* genesis#build-owner-entry-points-refuse-re-entry-and-announce-once. D3 gains
  the case of D5 here. Its D4 and D6 stand.
* genesis#render-tree-and-binding-build-calls-made-without-the-owner. D4 stands
  for a frame that reported nothing. After one that reported, a children list
  or a paint that a failed step left owed schedules nothing by itself. After a
  follow-up that reports too, neither owed work, nor a request for a frame, nor
  an announced mark schedules one. Its sentence that the binding does not guard
  against a painter that marks its tree in every frame stands for a painter
  that does not throw. One that also throws is stopped by the bound. Its D6
  stands.
* genesis#typesetting-is-a-renderer-on-the-shared-render-tree. The clause of D6
  "when a frame fails as well as when it does not" is replaced for a frame that
  reported an error. A stage may then take one follow-up frame, with its bytes
  and its record, that the library before the split did not take. A frame that
  does not fail writes and records what it did.
* genesis#consumers-of-the-tree-follow-the-element-lifecycle. In D4, "A pass
  that throws still schedules no follow-up" holds for a frame that throws. A
  sink or a frame observer that throws is now a report, and such a frame may
  buy the one follow-up. That a stage is called for the next mark stands for
  both.

genesis#a-caught-tree-error-is-reported-to-the-owner-at-the-end-of-the-call is
not amended. Its D4, D7 and D8 are kept.

genesis#an-error-at-unmount-is-reported-and-every-unmount-still-runs is not
amended either. It rules that the error of a disposal is reported, and this
entry rules what a frame or a flush with a report schedules.

### Consequences

* Good, because an error of one renderer reaches whoever listens for errors,
  and the other renderers and the caller of the frame go on.
* Good, because a change marked in a frame that failed is shown without a
  second request.
* Bad, because a caller that caught the error of a renderer around a frame now
  has to override the report of the owner.
* Bad, because a renderer that marks and fails every time runs twice for each
  request.

### Confirmation

`packages/tree/test/binding_error_reports_test.dart` and
`packages/tree/test/error_reports_test.dart`. The entry is falsified by a
painter that marks its tree and throws in every paint and runs more than two
frames for one ask.
