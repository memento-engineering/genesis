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
  slug: "a-build-that-throws-is-held-at-its-element"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/buildable_element.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/error_component.dart"
    - "packages/tree/lib/src/holding_element.dart"
    - "packages/tree/lib/src/hook_component.dart"
    - "packages/tree/lib/src/inherited.dart"
    - "packages/tree/lib/src/inherited_provider.dart"
    - "packages/tree/lib/src/state_notifier_provider.dart"
    - "packages/tree/lib/src/single_child.dart"
    - "packages/tree/lib/src/stateful.dart"
  obsoletes: []
  updates:
    - "a-failed-build-leaves-no-element-unheld-and-is-finished"
    - "a-global-key-moves-an-element-and-finds-none"
    - "an-error-at-unmount-is-reported-and-every-unmount-still-runs"
    - "a-step-that-throws-is-reported-and-buys-one-follow-up-frame"
    - "typesetting-split-build-calls-made-without-the-owner"
    - "build-owner-entry-points-refuse-re-entry-and-announce-once"
    - "release-mode-tree-invariants-throw-in-release"
    - "a-document-tells-its-painter-what-changed"
  obsoleted-by: null
  updated-by:
    - a-stand-in-belongs-to-the-renderer-the-failed-part-stands-under
    - the-refusal-in-provider-dart-keeps-to-the-held-build-rule
    - the-renderer-says-what-stands-in-place-of-a-failed-subtree
  bead: "genesis-te0"
  legacy-id: null
---

# A build that throws is held at its element

Without this entry: a later change would let the error of a build leave a flush again, retry a build because it failed, give a hook or a multi-child element a try of its own, or repeat the pass that gives a robbed parent its child back

## Context and Problem Statement

An error that a component's build threw left the flush and the frame. Nothing
was rendered or painted in that frame, the flush did not finalize, and the
next flush built the failed element again, with rules for which elements above
it were owed a build. One component that failed every time stopped the whole
tree from being shown.

The tree has a place to report a caught error to
(genesis#a-caught-tree-error-is-reported-to-the-owner-at-the-end-of-the-call).
Disposals and the steps of a renderer already report there. This entry rules
what becomes of the error of a build, and of the part of the tree it leaves
unfinished.

Nico Spencer ruled on 2026-12-26, on the questions of genesis-h23:

* "The flutter route", for where an error is held.
* "Ok" to no retry.
* "Ok" to the framework's own refusals taking the same route.
* "Ok" to a root that fails to mount still throwing.
* "i approve your recommendations and the doc", for the design as a whole.

## Decision Outcome

**D1. The nearest element with exactly one child that shows nothing itself
holds the error.** It holds an error of its own build, and one that rises to it
from beneath while its child is reconciled. A stand-in, `ErrorComponent`,
replaces that whole child, and the error is one report. Nothing above the
holder hears of it, and the siblings of the holder keep their state. A
refusal of the framework inside a build takes the same route. An element with
a list of children or with something to show does not hold, so an error that
passes it costs all of its children.

**D2. An error of a lifecycle hook is not held by the element it belongs to.**
It rises to the nearest holder above. A hook therefore gets no try of its
own.

**D3. Nothing is built again because it failed.** The stand-in is replaced at
the next ordinary rebuild of the holder, and what was beneath it is mounted
fresh.

**D4. A flush always finishes, and what nobody held is reported.** An error
that no element held on its way out of a dirty element is reported, nothing is
put in place, and the next dirty element is built. The flush finalizes and
returns, and its frame renders and paints.

**D5. A parent that a failed move robbed gets its child back in the same
flush.** After the build pass, each parent that lost a keyed child to a place
that has let it go again is built once, and takes the child back with its
state. This is one pass and is not repeated. A reconcile made outside a flush
gets the same pass when it is finalized, also while another element is still
dirty.

**D6. A key found at two places when the tree is finalized is reported once
and not thrown.** It is not reported again while it stays at those places. A
second place that a reconcile meets is still refused there, and that refusal
is held like any other.

**D7. A root fails to mount when an error reaches it with no holder on the
way.** The mount throws and nothing stays mounted. The wrapper that a binding
puts around its root holds nothing, so it cannot hide such an error. A root
that holds stays mounted, with a stand-in beneath it.

**D8. A keyed element on its way to a place whose build threw first loses its
state.** Its old parent has let it go, and nobody takes it before the flush
ends.

**D9. A provider that is given a kind it refuses is dropped by the holder
above it and made fresh.** The refusal is thrown from a lifecycle hook of the
provider, so by D2 it leaves the provider and does not count as an error of
the provider's own build. The next ordinary rebuild of that holder mounts a
new provider.

### Which calls were the agent's

* One report for all the duplicate keys of one finalize.
* The pass of D5 in a root mount.
* The three readings under "Three readings beyond the approved list".
* The reading of the entry on selected parts, below.

The bound of one pass in D5 has a reason. A prototype with no bound never
ended a flush for two parents that each declare a key and are each robbed by
the failing subtree of the other. With one pass it ends.

### Relation to existing entries

How each entry this one updates is read from now on:

* genesis#a-failed-build-leaves-no-element-unheld-and-is-finished. D1 to D4
  and D7 stand, but for the last sentence of D2, which the first reading below
  bounds. D5 is replaced: a flush that met an error of a build finalizes. D6
  is replaced, because nothing is finished later, but for its rule that
  beneath an unfinished build a key placed twice is not refused at once. D8 is
  kept in one pass of the same flush. D9 is a report and no longer a throw.
* genesis#a-global-key-moves-an-element-and-finds-none. One key still names one
  place. The clause of D4 that a key at two places throws is replaced for a
  key found when the tree is finalized. It stands for a second place found
  while a parent reconciles.
* genesis#an-error-at-unmount-is-reported-and-every-unmount-still-runs. The
  clause of D4 that a key left at two places is thrown is replaced: it is a
  report beside those of the disposals. That no error hides another stands.
  D3 is bounded by the second reading below.
* genesis#a-step-that-throws-is-reported-and-buys-one-follow-up-frame. In D4, a
  frame no longer throws what its build throws, nor a key left at two places.
  It still throws a refusal of a call at the wrong time and the error of a
  report handler, and such a frame schedules none. D3 and D5 now cover a frame
  and a flush in which a build failed.
* genesis#typesetting-split-build-calls-made-without-the-owner. The first
  bullet of D1, by which nothing is rendered or painted when the build step
  throws, is replaced for an error of a build. It stands for a flush that
  itself throws. That every children list is made again after a failed build
  stands, now in the same frame.
* genesis#build-owner-entry-points-refuse-re-entry-and-announce-once. In D2,
  "While an element is still dirty it does nothing" is replaced: the finalize
  then runs the pass of D5 and unmounts nothing. The flush that builds the
  dirty element still unmounts what was dropped.
* genesis#release-mode-tree-invariants-throw-in-release. The guards still throw
  in every build mode. "No degrade-and-flare, no recovery path" is replaced for
  a guard thrown inside a build, which is held like any other error.
* genesis#a-document-tells-its-painter-what-changed. Two of its consequences no
  longer arise: that a build that throws costs every document on the binding
  its paint, and that render objects are kept while builds keep throwing. The
  clause of D7 on the old painter is bounded by the third reading below.

One entry that landed beside this change stands, and is read with it. D6 of
genesis#select-keeps-the-selectors-of-the-last-build-of-each-dependent tells a
dependent whose last build threw of every change. A build whose error its
element holds has thrown too, so that dependent is told. That is an ordinary
rebuild for a changed value, and D3 above is not touched by it. An error that
rose from beneath does not count, because the dependent's own build returned
and made all its lookups.

### Three readings beyond the approved list

D1 and D4 bring these about, and the approved design does not list them.

* The last sentence of D2 of the failed-build entry says that the next flush
  may take an element that was taken by its key and whose update then threw.
  It now holds only for a reconcile made outside a flush, and only until that
  reconcile is finalized. A flush finalizes, so such an element is unmounted
  at its end, unless the parent it was taken from takes it back in the one
  pass.
* D3 of the entry on errors at unmount says that a deactivation that throws
  during a reconcile is still thrown and is not reported. It is replaced for
  one that throws beneath a holder or in a flush: that one is held or caught,
  and is one report with the first error. It stands for a reconcile that no
  holder and no flush catches, such as a direct update. That entry kept D3
  only because the approved design left it to later work.
* D7 of the entry on the document's painter says that the old painter stays
  when `shouldRepaint` throws, and the agent's call beside it that the child
  of that update stays unreconciled until the document is rebuilt. Both now
  hold only for an update that no holder catches. Beneath a holder the
  document is dropped with its painter, and the next good build mounts a fresh
  one that is painted whole. That such an error is an error of the build
  stands.

### Consequences

* Good, because one component that fails costs its own part of the tree, and
  the rest is built, rendered and painted in the same frame.
* Good, because a build that fails every time runs only when something asks
  for it.
* Bad, because the state beneath a holder is lost when an error reaches it, also
  that of components which did not fail.
* Bad, because a caller that caught the error of a build around a flush, a
  frame or a mount has to take the report from the owner.
* Bad, because two parents that declare the same key, each robbed by the
  other's failing subtree, may be left without the child until they are built
  again.

### Confirmation

`packages/tree/test/held_build_test.dart`,
`packages/tree/test/held_frame_test.dart`,
`packages/tree/test/held_keys_test.dart` and
`packages/dialogue/test/surface_held_build_test.dart`.

This entry is falsified by a flush that throws the error of a build, by an
element that is built again only because it failed, or by a second pass in one
flush.
