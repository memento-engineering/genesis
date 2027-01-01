---
status: accepted
date: 2026-12-31
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-providers-value-outlives-what-was-moved-away-from-it"
  surfaces:
    - "packages/tree/lib/src/inherited_provider.dart"
    - "packages/tree/lib/src/build_owner.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/owed_disposal.dart"
  obsoletes: []
  updates:
    - "a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal"
    - "a-provider-is-one-inherited-element-on-a-public-base"
    - "a-proxy-stays-mounted-while-its-value-comes-and-goes"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-0yi"
  legacy-id: null
---

# A provider's value outlives what was moved away from it

Without this entry: A later change would dispose a provider's value at its unmount or at the end of the flush again, while a state or another provider's value that a global key moved away can still call it, or would order dropped subtrees by depth to the same end.

## Context and Problem Statement

A state keeps a handle that it watched and calls it when it is disposed. A
provider disposed its value at its own unmount, or at the end of the flush that
replaced the value. That was after the states beneath the provider, and not
after one that a global key had moved away from it. Such a state followed the
rule for kept handles and still called a service that was closed already, when
it was dropped before its next rebuild, when the tree was taken down right after
the move, and when its refresh threw.

A value of a provider can be in the same place. One that was made from another
provider's value may call it as it closes.

## Considered Options

* Order the dropped subtrees by the depth they had before the move. It mends
  only the state that is dropped in the flush that follows the move. It does not
  help when the tree is taken down while the state is dirty, nor when the
  refresh threw, because the old provider is then finalized in another call or
  from another root.
* Let the value wait for those who may still call it. This is chosen.

## Decision Outcome

**D1. A value outlives a state that was moved away from its provider.** It
waits until that state has taken its new handles, or has been disposed. This
holds for every element that depended on the provider. The new handles are taken
when the element's own rebuild has returned without an error. An error of its own
build is one also when the element holds it.

**D2. A value outlives the value of a provider that was moved away.** What such
a provider still has to dispose, at the moment it has rebuilt or has unmounted,
is disposed first: the value it held, and each that it replaced or lost.

**D3. An outer value waits for the inner ones that wait.** The inner one may
have been made from it with no dependency to show that. Which value is an inner
one is judged by where its provider stood when it got the value, and not by where
it stands when the value is replaced. A value that was replaced or went absent,
or was still held by a provider that had been moved since, stays an inner one of
the providers it was got beneath, wherever its provider is moved afterwards. This
is decided for each value: providers that have stood beneath each other in turn
may have values of either order. Where each of two values was got beneath the
other's provider, one is inner only if it was got while the other was still
held. An outer provider that is dropped also disposes its value after the inner
ones that were replaced or went absent before the drop, whether anything keeps
those or not. Otherwise the depth of whoever kept the inner one would decide the
order. Where D2 says that the outer value goes first, D2 decides. A value that is
an inner one only by where its provider stands now gives way to an order that D2
and those earlier relations already set. In that order a value leads to another
only if it was got while that one was still held: one that cannot have been made
from another takes no wait away.

**D4. Nothing else waits.** A value that nobody keeps is disposed when it was
before. The state of a provider is disposed at its unmount, whether its values
wait or not. A disposal that waits asks for no flush until it can run, or a
driver would run frames without end.

**D5. No value waits for ever.** Values that only each other keep waiting are
disposed in the order they began to wait, whatever else still waits. Taking the
tree down leaves nothing waiting. A disposal that throws has run, for whatever
waits for it.

### What it amends

* genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal: its D5
  says that the value is disposed after the subtree, and a replaced one when
  the flush ends. It now covers a state that is no longer in the subtree, by D1.
* genesis#a-provider-is-one-inherited-element-on-a-public-base: its D5 puts the
  disposal of the value at unmount, and its D11 puts that of a replaced value at
  the end of the flush. Both now hold only when nothing keeps the value
  waiting. The state is still disposed at unmount, and the rest stands.
* genesis#a-proxy-stays-mounted-while-its-value-comes-and-goes: its D3 puts the
  disposal of a value that goes absent at the end of that flush. That time now
  holds only when nothing keeps the value waiting. The value still goes the way
  of one that was replaced, and one that is provided again before then stays.

### Relation to other entries

* genesis#an-error-at-unmount-is-reported-and-every-unmount-still-runs stands.
  A disposal that waited and throws is one report, and the others run.
* genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico stands.
  The element base remembers which providers it was moved away from, which is
  part of the inherited-value propagation that entry allows, and it knows
  nothing of values.

### What falsifies it

A value that is disposed while a state that was moved away from its provider may
still call it, one that is disposed before a value that a moved or an inner
provider owed, other than in a circle, or a disposal that still waits after the
tree was taken down.

### Consequences

* Good, because a state can call the handle it kept wherever a key has moved it.
* Bad, because a state whose refresh fails at every build keeps the old value
  alive until the state is dropped.
* Bad, because values that wait for each other in a circle cannot all go in the
  right order.

### Confirmation

`packages/tree/test/provider_lifecycle_regression_test.dart` pins D1 to D5.
