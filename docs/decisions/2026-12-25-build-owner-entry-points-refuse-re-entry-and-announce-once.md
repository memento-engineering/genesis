---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "build-owner-entry-points-refuse-re-entry-and-announce-once"
  surfaces:
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/element.dart"
  obsoletes: []
  updates:
    - "adr-0001-foundations"
    - "release-mode-tree-invariants-throw-in-release"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
  bead: "genesis-ztf"
  legacy-id: null
---

# The build owner's entry points refuse re-entry, finalizeTree waits, and onNeedsFlush announces once

Without this entry: A later change would let flush, finalizeTree or unmountRoot run inside a build or a disposal, make finalizeTree unmount while an element is still dirty, tie onNeedsFlush back to the edge of the dirty set, or leave a driver uncalled after it lost a flush.

## Context and Problem Statement

`BuildOwner.flush`, `finalizeTree` and `unmountRoot` each walk the tree and
assume nothing else is walking it. Under
genesis#element-takes-flutters-inactive-lifecycle a flush ends by running
every `State.dispose` it owes, which is user code, and a `dispose` could call
`flush` again. An adversarial review on bead genesis-ztf reproduced the
result: the inner flush took an element by its `GlobalKey` that the outer one
was about to unmount, and the outer one unmounted it while it was live. A
flush called from a build that a root mount was running left a `State` that
was never disposed.

The same lifecycle makes `finalizeTree` public, for a reconcile made outside a
flush, and makes that reconcile something a driver must be told about.
genesis#adr-0001-foundations tied `onNeedsFlush` to "the empty→non-empty edge
of the dirty set — exactly once when work first becomes available, again only
after a `flush()` drains the set". A driver that was called once and then
lost its flush, to a pass that threw or to being replaced, was never called
again, and the tree it drove stopped for good.

## Decision Outcome

**D1. The owner's entry points refuse re-entry.** `flush` and `unmountRoot`
throw a `StateError` when called while an element is building, a root mount
included, while a flush runs, or from a deactivation or a disposal the owner
is running, the unwind of a failed root mount included. `finalizeTree` throws
when called while an element is building or from a disposal. They throw in every build mode, which adds a guard to those
of genesis#release-mode-tree-invariants-throw-in-release.

**D2. `finalizeTree` ends a reconcile, so it waits for one that is not
over.** While an element is still dirty it does nothing, and the flush that
builds that element unmounts what was dropped. A rebuild that is owed may be
the one that takes a dropped element by its key, or the one that lets go of a
value a provider replaced.

**D3. `onNeedsFlush` says a flush is owed, once.** Outside a flush it is
called for the first mark, or the first element a reconcile dropped, and not
again until a flush has started or a finalize has left nothing owed. This
amends the sentence of genesis#adr-0001-foundations quoted above: the dirty
set is no longer the only thing a flush is owed for, and its edge is no
longer what is announced.

**D4. A driver that lost its flush is called again.** Assigning a callback
starts over, so the next mark is announced to it, and a mark on an element
that was dirty already is announced like any other. A driver that gives up a
flush it scheduled assigns its callback again.

**D5. A callback schedules.** It never calls `flush` itself.

**D6. `needsFlush` says whether a flush is owed.** `BuildOwner.needsFlush` is
true while an element in the tree is dirty or a dropped element waits to be
unmounted. A driver reads it after its own flush, to learn whether a disposal
left work for another, and when it attaches to a tree it did not watch.

### Consequences

* Good, because a disposal can no longer change the tree under the walk that
  is disposing it.
* Good, because a driver cannot be left uncalled while marks keep arriving.
* Bad, because a sequence that ran by accident, such as a flush inside a
  build, now throws.
* Bad, because work that was already owed when a driver attaches is not
  announced to it: it flushes once itself.

### Confirmation

`packages/tree/test/lifecycle_regression_test.dart` and
`packages/tree/test/build_owner_test.dart` pin D1 to D4.
