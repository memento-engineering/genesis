---
status: accepted
date: 2026-12-27
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-refusal-in-provider-dart-keeps-to-the-held-build-rule"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
  obsoletes: []
  updates:
    - "a-build-that-throws-is-held-at-its-element"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-3nh"
  legacy-id: null
---

# The refusal of a changed kind in provider.dart keeps to the rule on held builds

Without this entry: A later change that touches only provider.dart would move the refusal into the provider's own build and not learn that D9 rules on it, and a reader would expect the failed hook of a dropped provider to run again.

## Context and Problem Statement

A `Provider` that created its value refuses to be updated into one that
adopts a value, and the other way round. It throws that refusal in
`packages/tree/lib/src/provider.dart`. D9 of
genesis#a-build-that-throws-is-held-at-its-element rules what becomes of
such a refusal, but the surfaces of that entry do not hold this file. A
change that touches only this file would not be led to D9.

An accepted entry is not edited to add a surface. This entry carries the
missing one.

## Decision Outcome

D9 of the entry this one updates governs the refusal in `provider.dart`,
which is `Provider`'s refusal of a changed kind, as D9 already rules.

A change that moves or reshapes that refusal must keep to D9.

This entry points to D9, and says how one call of an earlier entry is read.
It adds no ruling and changes none.

D9 says that the refusal is thrown from a lifecycle hook and so leaves the
provider, that the holder above drops the provider, and that the next
ordinary rebuild of that holder mounts a new one. Were the refusal thrown
while the provider describes its child, it would be an error of the
provider's own build. By D1 of the same entry the provider would then hold
it, and would be neither dropped nor made fresh.

### When a failed hook still runs again

One call of genesis#a-provider-is-one-inherited-element-on-a-public-base,
among those it lists as the agent's, says that a hook that failed runs again
on the retry, with the configuration the state saw last. The entry this one
updates already bounds that call, and it is read like this:

* When the error of a hook rises to a holder, the provider is dropped and
  made fresh. The new provider has a new state, so
  the failed hook of the dropped state never runs again.
  There is one exception: a parent takes the provider, or a dropped element
  that contains it, by its `GlobalKey` before the tree is finalized, as by D5
  the parent that lost it to a failed move does. The provider then keeps its
  state, and the hook runs again on it.
* The call still holds, also when there is a holder above, for
  a hook that threw when the provider was rebuilt from the dirty queue.
  By D4 that error is reported, and the provider stays.
* The call holds too for
  a direct update that no holder catches.
* The hook that initialises the state is never retried. It runs only at a
  mount, and a provider whose mount failed is not kept.
* Describing the child is not one of these hooks. What `buildWithChild` throws
  is an error of the provider's own build, so by D1 the provider holds it,
  also when there is a holder above. The provider stays with its state and
  its value, and describes the child again at its next ordinary rebuild.

### Relation to existing entries

* genesis#a-build-that-throws-is-held-at-its-element: every rule of it
  stands as written. This entry adds a surface that leads to its D9.
* genesis#a-provider-is-one-inherited-element-on-a-public-base: its D12,
  which fixes the kind of a mounted provider, stands. Its call on a hook that
  failed stays as written and is read as above. This entry does not update
  it.

### What falsifies it

A `Provider` beneath a holder that is given the other kind, holds its own
refusal and stays mounted, or a failed hook that runs again on the state of a
provider that a holder dropped, when no parent took that provider, or a dropped
element that contains it, by its `GlobalKey` before the tree was finalized.

### Confirmation

`packages/tree/test/provider_test.dart` pins that the refusal is reported
and that the holder above drops the provider.
`packages/tree/test/inherited_provider_test.dart` pins which failed hooks run
again, and `packages/tree/test/held_build_test.dart` pins that a provider
holds an error of its own build. `packages/tree/test/proxy_provider_test.dart`
pins that such a provider stays beneath a holder and describes its child again
at its next rebuild. `packages/tree/test/held_keys_test.dart` pins that a
parent takes a keyed child back with its state.
