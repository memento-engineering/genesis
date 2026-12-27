---
status: accepted
date: 2026-12-26
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-stage-keeps-only-its-last-frame-record"
  surfaces:
    - "packages/typesetting/lib/src/stage_render_owner.dart"
    - "packages/typesetting/lib/src/stage.dart"
    - "packages/typesetting/lib/src/frame_record.dart"
  obsoletes: []
  updates:
    - "typesetting-split-build-calls-made-without-the-owner"
    - "adr-0004-render-backends"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-ncr"
  legacy-id: null
---

# A stage keeps only its last frame record

Without this entry: a later change would keep a history of frames in the stage again, or add a switch for it

## Context and Problem Statement

A stage of `genesis_typesetting` kept the record of every frame it had
painted, in a list that was never trimmed. So its memory grew with each frame,
and it kept elements alive that had since been unmounted.

Nico Spencer ruled on 2026-12-26 that a stage keeps only its last frame,
unless a test asks for more.

## Decision Outcome

**D1.** A stage keeps the record of its last frame and no earlier one. What a
stage holds does not grow with the number of frames.

**D2.** A test that wants more records asks through the observer that a stage
already takes, `Stage.onFrame`, and keeps them in a list of its own. The stage
gets no second switch, so the memory is with the one who wants the records.

**D3.** The observer still does not hear of a frame whose sink threw. The
record of that frame is read from the stage, until the next frame is recorded,
and it has used its number.

### What changes in the two entries this one updates

* In D6 of genesis#typesetting-split-build-calls-made-without-the-owner, the
  clause that a consumer reads `frames` from `StageElement`.
* In Decision 2 of genesis#adr-0004-render-backends, the clause that every
  record is reachable from `StageBranch.frames`.

In both, `lastFrame` and `Stage.onFrame` replace `frames`. The rest of both
entries stays in force.

### Which calls were not the owner's

The owner's ruling is D1. Two calls were made without the owner:

* That `onFrame` is how a test asks (D2): the governor, because it exists and
  leaves the memory with the one who wants the records.
* That the order of the sink write and `onFrame` stays (D3): the refiner,
  because what a frame that throws does was out of scope.

The `updates` edge to genesis#adr-0004-render-backends, a foundational entry, follows from the owner's ruling and was specified in the refinement of bead genesis-ncr; the owner did not rule on the edge itself.

### Consequences

* Good, because a stage that runs for long holds one record.
* Bad, because a consumer that read the history now collects it, and has to
  read the record of a frame whose sink threw before the next frame.

### Confirmation

`packages/typesetting/test/stage_render_owner_test.dart`. The entry is
falsified by a stage that holds a record earlier than its last.
