---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "multi-provider-is-a-nest-of-providers-and-adds-nothing-to-it"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-17j"
  legacy-id: null
---

# MultiProvider is a Nest of providers and adds nothing to it

Without this entry: A later change would remove the name as a duplicate of the generic chain, give it behaviour of its own, or merge its providers into fewer elements without a measurement.

## Context and Problem Statement

Flutter's `provider` has a component for several providers, and a reader who
knows that package looks for its name. The tree package had only the generic
chain, and its documentation said that there was deliberately no dedicated
type.

The owner ruled on this in question 2 of bead genesis-mcx (Nico Spencer,
2026-12-26), by choosing this option:

> MultiProvider, by name (Recommended)

This entry records the part of that option about the component, and
genesis#value-constructors-of-the-provider-cluster-take-value-by-name records
the part about the value. Bead genesis-17j built it.

## Decision Outcome

**D1. The form for several providers has the name it has in Flutter's
package.** `MultiProvider` takes its providers, a child and a key, and nothing
else.

**D2. It is a `Nest` and adds nothing to it.** The same list mounts the same
elements in the same order under either name, with the first provider
outermost. Any single-child component may stand in the list. The generic chain
stays, for links that are not providers.

**D3. Merging the providers of one list into fewer elements is measured before
it is built.** Until a later entry rules on a measurement, every provider keeps
its own place in the chain.

### Relation to other entries

This entry applies D4 of
genesis#state-notifier-is-the-reactive-primitive-of-genesis and amends no
entry.
genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico stands,
because the component is in the composition layer and the element base gains
nothing. genesis#watch-nullability-follows-the-type-argument is untouched.

### What falsifies it

A list that mounts other elements under one name than under the other, or a
merge of providers that no recorded measurement supports.

### Consequences

* Good, because code written from knowledge of Flutter's package compiles here.
* Bad, because the package has two names for one chain.
* Neutral, because a chain of providers costs the elements it cost before.

### Confirmation

`packages/tree/test/provider_test.dart` pins D1 and D2.
