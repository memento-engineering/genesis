---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-failed-build-leaves-no-element-unheld-and-is-finished"
  surfaces:
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/build_owner.dart"
    - "{packages/tree/lib/src/provider.dart,packages/tree/lib/src/inherited_provider.dart,packages/tree/lib/src/proxy_provider.dart}"
    - "packages/tree/lib/src/state_notifier_provider.dart"
  obsoletes: []
  updates:
    - "failed-root-mount-unwinds-what-it-mounted"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
  bead: "genesis-ztf"
  legacy-id: null
---

# A failed build leaves no element unheld, and is finished when what failed builds again

Without this entry: A later change would leave what a throwing build attached in the tree with no parent, let a parent keep a child it dropped, skip an element whose build threw because its component is identical, or settle a GlobalKey that moved while a build above it is unfinished.

## Context and Problem Statement

A build can throw while its parent is half way through a reconcile. Before the
lifecycle of genesis#element-takes-flutters-inactive-lifecycle, what the
reconcile had attached by then was left as it was: an element that no parent
held, mounted and never unmounted, and a parent still holding a child it had
dropped. genesis#failed-root-mount-unwinds-what-it-mounted fixed this for a
root mount alone, and ruled in its D5 that "a rebuild that throws during a
flush keeps its current behaviour".

With global keys that behaviour stops being a leak and becomes corruption. An
element that no parent holds is still found by its key, so a retry takes it
half initialised, or two parents come to hold one element and the first to
drop it unmounts it under the second. Adversarial reviews of the
lifecycle change on bead genesis-ztf reproduced each of these with a failing
test.

## Decision Outcome

**D1. Nothing stays in the tree that no parent holds.** When a mount throws,
the element that was mounting is let go: it and what it had attached are
deactivated and handed to the owner, which unmounts them when a flush next
ends. This replaces D5 of genesis#failed-root-mount-unwinds-what-it-mounted;
a root mount still unwinds at once, as that entry rules.

**D2. A mount that threw is not found by its key.** Its `GlobalKey` is
unregistered, so a retry makes a new element, and an element of another type
that held the key before holds it again. An element that was taken by its key
and whose update then threw is let go with its state and its key, and the
next flush may take it.

**D3. A parent holds no child it dropped.** When a reconcile throws after it
dropped a child and before the parent replaced its reference, `forgetChild`
is called for that child. `forgetChild` therefore serves two callers: a take
by `GlobalKey`, and a failed reconcile.

**D4. A throwing `deactivate` does not keep an element in the tree.** The
whole dropped subtree leaves the tree, and the first error is rethrown once it
has.

**D5. A flush that throws does not finalize.** What its build pass dropped
stays inactive, and what it did not reach stays dirty, until the next flush.
A key that is half way through a move is then still found by the place it
moves to. A driver that catches the error flushes again.

**D6. A build that failed is finished.** An element whose build threw holds
the component it was given without having built it, so reconcile never skips
it for carrying an identical component. The elements above it that were
replacing their own component when it threw are rebuilt once its build
returns, wherever it returns: under them, or under a parent that has taken it
by its key since. They build next, in a pass of their own, before anything
else that is dirty: parents still build before children, and what an
unfinished build held is not built when it is about to leave the tree. No
part of the tree stays on a component its parent was replacing, and nothing
is rebuilt while the build still fails. Beneath a build that has not been
finished, a key that two parents place in one pass is not refused at once:
one of the two places may be on its way out, so the key moves and the
finalize that follows the finished build decides. A place beneath the
element that made the first is still refused at once.

**D7. A failure does not decide a key.** What the owner recorded about a key
that moved is not settled while a build above the place it moved from has
failed and is not finished. A failure therefore neither reports a move that
was only interrupted nor hides a key that really is at two places.

**D8. A parent gets back the child a failed move took.** When the place that
took a keyed child lets it go again, the parent it was taken from is rebuilt:
in the next flush when the pass threw, so that it takes the child back with
its state, and otherwise after the finalize that found it without one. No
parent is left for good without a child its component declares. Such a
rebuild starts no chain: when it takes a child from another parent, two
parents declare one key, and that parent is given a child again only after
the tree has changed for another reason.

**D9. A key at two places is named once per place.** Every such key a flush
finds is named in one error, and only when that error is the one thrown. The
owner keeps what it knows about the two places until one of them stops using
the key, so the element that held the key first holds it again when the
other goes, and a move takes that element even while one of another type is
registered under the key.

### Consequences

* Good, because after any failure every element is either held by one parent
  and active, or inactive and owed an unmount, so every `State.dispose` that
  is owed runs once.
* Good, because the provider layer needs no unwind of its own for a mount that
  fails beneath it.
* Bad, because a value that a failed mount created inside a flush is disposed
  when a flush next ends, and no longer at the failure.
* Bad, because an element that overrides `forgetChild` must expect the call
  for a child nobody took.

### Confirmation

`packages/tree/test/lifecycle_regression_test.dart`,
`packages/tree/test/global_key_regression_test.dart`,
`packages/tree/test/after_failure_regression_test.dart`,
`packages/tree/test/moved_key_regression_test.dart` and
`packages/tree/test/failed_build_retry_regression_test.dart` pin D1 to D9, and
`packages/tree/test/lifecycle_property_test.dart` checks them over generated
trees.
