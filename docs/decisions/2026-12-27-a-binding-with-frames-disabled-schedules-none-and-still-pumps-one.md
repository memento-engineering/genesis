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
  slug: "a-binding-with-frames-disabled-schedules-none-and-still-pumps-one"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
  obsoletes: []
  updates:
    - "render-tree-and-binding-build-calls-made-without-the-owner"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-4fg"
  legacy-id: null
---

# A binding with frames disabled schedules none and still pumps one

Without this entry: a later change would let a disabled binding run a frame it had already scheduled, refuse a frame that a caller asks for, or lose the work that is owed

## Context and Problem Statement

A binding schedules a frame by itself for every change. An artifact that is
read only now and then was therefore built and painted for each change in
between, and nobody read those paints. The binding had no way to be told that
nobody is looking.

Nico Spencer approved the design that asks for the switch on 2026-12-27. Asked
whether the three additions of that design go into genesis or stay with the
consumer, he ruled the same day:

> yes, and all three go into genesis

## Decision Outcome

**D1. A binding can be told that nobody is looking.** While it is told so it
schedules no frame by itself, and every request for one leaves a frame owed.
Frames are enabled unless the consumer says otherwise, and only the consumer
says it.

**D2. A scheduled frame is withdrawn.** A frame that was already scheduled when
frames are disabled does not run, and is owed. From that moment the only frames
that run are the ones a caller asks for by calling.

**D3. A frame that is called for still runs.** That holds for the first frame
of a mounted root too, so a renderer has painted once when the mount returns.

**D4. Enabling frames serves what is owed.** It schedules one frame when work is
owed, and none otherwise. From inside a frame it adds none, because that frame
schedules the next for what it leaves.

**D5. A held mark keeps its moment.** A mark is not a frame, so elements become
dirty as changes arrive, with frames disabled too. Holding marks for the next
frame would add state and gain nothing.

**D6. A frame that reports an error while frames are disabled buys no
follow-up.** What was marked during it stays owed, and the next frame is an
ordinary one. A follow-up that is withdrawn stays a follow-up, so the switch
does not lift the bound on follow-ups. Where the bound grants no frame while
frames are enabled, a request leaves none owed while they are disabled: that is
so in a follow-up that reports an error too, and in a frame that throws.

### Which calls were the agent's

The clause of D4 on a frame that is running, and the last two sentences of D6.
The switch, its placement and the rest are the design the owner approved.

### Relation to existing entries

This entry updates one entry, in one ruling:

* genesis#render-tree-and-binding-build-calls-made-without-the-owner. Its D4
  holds while frames are enabled, which is the default. While they are
  disabled, each of its triggers leaves a frame owed and schedules none. The
  rest of that entry stands, as amended before.

These are cited and not updated:

* genesis#typesetting-split-build-calls-made-without-the-owner. Its D8 says that
  the binding schedules the frame for a stage's owed work itself. That rests on
  the same D4, so it holds while frames are enabled, as amended before. While
  they are disabled, a stage's owed work leaves a frame owed.
* genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary.
  The binding stays the one driver of the frame.
* genesis#a-step-that-throws-is-reported-and-buys-one-follow-up-frame. Its bound
  is on the frames a binding schedules by itself, and a binding with frames
  disabled schedules none.
* genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over. It is
  unchanged while frames are enabled.

### Consequences

* Good, because a consumer that reads now and then pays for one frame for each
  read, however many changes came before it.
* Bad, because a consumer that disables frames, and neither calls for one nor
  enables them again, sees an artifact that never changes.

### Confirmation

`packages/tree/test/binding_frames_enabled_test.dart`. The entry is falsified by
a frame that runs while frames are disabled and nobody called for it, or by owed
work that neither the next frame that is called for nor enabling frames serves.
