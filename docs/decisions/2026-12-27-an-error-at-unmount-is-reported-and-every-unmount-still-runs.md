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
  slug: "an-error-at-unmount-is-reported-and-every-unmount-still-runs"
  surfaces:
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/hook_component.dart"
    - "packages/tree/lib/src/binding.dart"
    - "packages/dialogue/lib/src/surface.dart"
    - "packages/consent/lib/src/router.dart"
  obsoletes: []
  updates:
    - "render-tree-and-binding-build-calls-made-without-the-owner"
    - "a29-sprout-a-hooks-style-stateful-primitive-in-tree-s-compos"
    - "consumers-of-the-tree-follow-the-element-lifecycle"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
  bead: "genesis-2pc"
  legacy-id: null
---

# An error at unmount is reported, and every unmount still runs

Without this entry: A later change would throw the error of a disposal out of a flush or a take-down again, stop at the first disposal that throws, report only one of several errors, or report a deactivation that throws in a reconcile.

## Context and Problem Statement

When a disposal threw, the finalize at the end of the flush ran every unmount
that was owed, kept the first error and threw it. Taking the tree down did the
same, and so did a hook component for the disposals of its hooks. One
disposal that threw cost the whole frame, and every error after the first was
lost.

genesis#a-caught-tree-error-is-reported-to-the-owner-at-the-end-of-the-call
gave the tree a place to report a caught error to. This entry rules which
errors of an unmount go there.

Flutter catches once around its whole unmount pass and reports, so the first
disposal that throws ends the pass. Here the rest still runs.

Nico Spencer ruled on 2026-12-26. On the direction:

> Right, i'd rather an error bork the subtree and get an diagnostics report, as flutter does.

On a disposal or a deactivation that throws, "every unmount that is owed still
runs, as today, and each error is reported":

> "Ok" to Q6 of genesis-h23

## Decision Outcome

**D1. An error at unmount is reported and not thrown.** This holds for an
error thrown while an element is unmounted, by a disposal deferred to the end
of the flush, or by a deactivation while the root is taken down. Each error is
one report to the owner, and the call that met it returns.

**D2. Every unmount that is owed still runs**, in the order it always had.
The disposals of one hook component keep their reverse order, and one that
throws keeps no other from running.

**D3. A deactivation that throws during a reconcile is still thrown**, the
first error when there are several, and it is not reported.

**D4. An error at unmount hides no other error.** A key left at two places is
thrown by the call that finds it, also when a disposal threw in that call.

**D5. A root mount that only met an error at unmount has succeeded.** The root
stays mounted and the error is reported. A root mount that fails still drops
the errors of its unwind, those of hooks included, and throws its own.

D1 and D2 are the owner's ruling. D3 keeps what stood: the design he approved
leaves it to later work. D4 and D5 are the agent's calls. They follow from
D1, because a call that no longer throws such an error has nothing to put in
place of another, and no reason to undo a mount.

### Relation to existing entries

One clause is replaced in each of three entries. The rest of each stands.

* genesis#render-tree-and-binding-build-calls-made-without-the-owner: the
  clause of its D6 by which taking the tree down throws. It now reports and
  returns. A binding that is disposed still finishes and still gives the
  callback back, and every refusal in D6 stands.
* genesis#a29-sprout-a-hooks-style-stateful-primitive-in-tree-s-compos: the
  clause by which the first error is rethrown after all teardowns. Each error
  is reported and none is rethrown. The reverse order of the teardowns and
  the guard around each one stand.
* genesis#consumers-of-the-tree-follow-the-element-lifecycle: the consequence
  that an apply can throw from a disposal after the tree took the message. It
  returns, and the owner has the report. Its D2, which says what message the
  tree holds and what the router records, stands.

A fourth entry is bounded, and not amended.

* genesis#a-failed-build-leaves-no-element-unheld-and-is-finished: its D4
  states that the first error of a throwing deactivation is rethrown, and does
  not say where. That D4 stands for every reconcile, where the first error is
  rethrown. The whole subtree still leaves the tree in every case. While the
  root is taken down, each such error is reported and none is rethrown. The
  rest of that entry stands.

### Consequences

* Good, because a frame in which only a disposal threw still renders and
  paints.
* Good, because no error of a disposal is lost behind another.
* Bad, because a caller that caught the error of a disposal around a flush or
  a take-down no longer sees it there: it has to take the report from the
  owner.
* Bad, because the default owner hands each report to the zone as uncaught, so
  a throwing disposal ends a process whose zones handle no errors.

### Confirmation

`packages/tree/test/unmount_error_reports_test.dart` pins D1, D2, D3 and D5,
and `packages/tree/test/moved_key_regression_test.dart` pins D4.

This entry is falsified by an error at unmount that leaves a call, by an owed
unmount that does not run, or by two errors in one report.
