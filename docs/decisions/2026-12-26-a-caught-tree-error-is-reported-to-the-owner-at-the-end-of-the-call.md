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
  slug: "a-caught-tree-error-is-reported-to-the-owner-at-the-end-of-the-call"
  surfaces:
    - "packages/tree/lib/src/error_details.dart"
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/binding.dart"
    - "apps/console/lib/src/console_build_owner.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-pv2"
  legacy-id: null
---

# A caught tree error is reported to the owner at the end of the call

Without this entry: A later change would report a caught error through a static handler or a callback, deliver it in the middle of a reconcile, or drop it because the call that caught it also threw.

## Context and Problem Statement

The tree package had no type that describes an error the tree caught, and no
place to report one to. Every error from author code was thrown out of the
flush or the frame, and cost the whole of it. The design of bead genesis-h23
stops that, one kind of error at a time. This entry rules what such an error
is reported with, where, and when; it changes nothing about what is thrown.

Flutter reports through one static handler for the whole process, at the
place where it catches the error.

Nico Spencer ruled on 2026-12-26. On the direction:

> Right, i'd rather an error bork the subtree and get an diagnostics report, as flutter does.

On the place, a method of the owner that a subclass overrides, with a default
that hands the error to the zone as uncaught:

> "Ok" to Q2 of genesis-h23

On the shape, the counterpart of Flutter's error details, built on the typed
diagnostics properties genesis has:

> "Ok" to Q9 of genesis-h23

On the design document, which says when a report is delivered:

> i approve your recommendations and the doc

## Decision Outcome

**D1. A tree reports an error it caught to its owner**, through a method that
a subclass overrides. There is no static handler and no callback, because one
isolate holds several owners.

**D2. The default hands the error to the current zone as uncaught.** The
library prints nothing.

**D3. A report is a typed value** built on the diagnostics properties of the
foundation package. What it carries is what the report class declares and
documents. It takes over no stack filter, no information collector and no
silent flag from Flutter.

**D4. A report is delivered when the outermost running call has done its work
and is about to return or to rethrow.** Under a binding that call is the
binding's. It is not delivered where the error is caught, because author code
would then run in the middle of a reconcile.

**D5. Whether a call that throws delivers depends on whether it did its
work.**

* A call that did its work delivers before it rethrows the error it held.
* A root mount that unwinds drops what was filed during it, because the tree
  those reports describe is gone.
* A refused call delivers nothing and drops nothing.
* A root mount on an owner alone whose delivery throws is a root mount that
  throws. When the last report is delivered its tree is taken down, the error
  leaves, and the owner accepts a new root. Under a binding the delivery
  belongs to the first frame and not to the mount, so the root stays attached.

**D6. Nothing is building during a delivery.** A mark made then is owed to the
next flush or frame, and a nested flush or frame is refused.

**D7. An override that throws keeps no other report from being delivered.**
One error leaves the call: the one the call held, otherwise the first an
override threw. A frame that throws an override's error schedules no frame.

**D8. A report filed during a delivery is delivered by the same one.**

Four of these calls are the agent's: D8, the take-down in D5 of a mount whose
delivery throws, the refusal of a nested flush during the delivery of every
entry point, and that the console gives the model one tool result for all the
errors of a round. The rest is the owner's ruling or the design he approved.

A mount whose delivery throws is taken down because a caller on an owner alone
learns that a root is mounted only from the call returning. A root kept behind
a throw would be mounted twice or never unmounted.

### Relation to existing entries

No entry is amended.

* genesis#build-owner-entry-points-refuse-re-entry-and-announce-once: delivery
  is part of the running call, so its D1 applies as written.
* genesis#typesetting-split-build-calls-made-without-the-owner: its D1 and D4
  are kept. An override's error in the first frame is an error of that frame.
* genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico: nothing
  is added to the element base. The report goes to the owner.
* genesis#failed-root-mount-unwinds-what-it-mounted: "A root mount that throws
  leaves the owner holding nothing" is applied to a mount whose delivery
  throws, and "A teardown error during the unwind is dropped" to the errors of
  that take-down.

### Consequences

* Good, because one error that is thrown no longer hides another that was
  caught, and author code that hears of an error never runs inside a
  reconcile.
* Good, because two trees in one isolate report to two places.
* Bad, because the default ends a process whose zones handle no errors, so a
  long-running consumer needs an owner of its own.
* Bad, because a report arrives later than the error happened: what the tree
  shows when it arrives is what the whole call left.

### Confirmation

`packages/tree/test/error_reports_test.dart` and
`packages/tree/test/binding_error_reports_test.dart` pin D1, D2 and D4 to D8.

This entry is falsified by a report that is delivered while an element builds,
delivered twice, or lost because another error was thrown; by a root mount on
an owner alone that throws and leaves a root behind; or by a print in the
library.
