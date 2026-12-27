---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "consumer-takes-one-value-with-the-builder-signature-of-provider"
  surfaces:
    - "packages/tree/lib/src/consumer.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-3is"
  legacy-id: null
---

# Consumer takes one value, with the builder signature of provider

Without this entry: A later change would add the forms of Consumer for several values or the Selector family, give the builder other parameters than provider has, or make a consumer without a child an error.

## Context and Problem Statement

Flutter's package `provider` has a component that takes a value and hands it
to a builder. With it a component can use the value of a provider that the
same build mounts, and can keep a subtree out of the rebuild that a changed
value causes. The tree package had no such component.

The package `provider` also has forms of it for two to six values, and a
second family that hands on a selected part of a value. The owner ruled on
what genesis takes in question 1 of bead genesis-mcx (Nico Spencer,
2026-12-26), by choosing this option:

> select, Consumer, Provider.of

This entry records the part of that option about the component. The part
about the static lookup is in
genesis#provider-of-is-the-lookup-that-watch-and-read-are-defined-by. Bead
genesis-3is built it.

## Decision Outcome

**D1. genesis takes `Consumer` with the builder signature it has in
`provider`.** The builder receives the context, the value and an optional
child, in that order. A consumer that stands alone without a child is
correct, and its builder receives null.

**D2. It is a way to write a lookup and adds no rule of its own.** The value
is the one the listening static lookup gives at that place. What happens when
there is none follows the type argument, as everywhere else. It depends on
the whole value.

**D3. The forms of `Consumer` for several values are not taken.** A component
that needs more than one value looks them up in its build, or nests one
consumer in another.

**D4. The `Selector` family is not taken.** The same ruling chose a lookup
verb for a part of a value, so a component for it would be a second way to do
one thing.

### Relation to other entries

This entry applies D4 of
genesis#state-notifier-is-the-reactive-primitive-of-genesis and amends no
entry. D1 and D2 of genesis#watch-nullability-follows-the-type-argument hold
for the component too. D3 of that entry rules on the providers that derive a
value from others. They provide a value and are no form of `Consumer`, so this
entry leaves them as they are.
genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico stands,
because the component is in the composition layer and the element base gains
nothing.

### What falsifies it

A builder whose parameters differ from those in `provider`, a consumer that
answers differently from the listening lookup at the same place, a form of
`Consumer` that takes several values, or a component of the `Selector` family.

### Consequences

* Good, because code written from knowledge of Flutter's package compiles
  here.
* Good, because a component can use a provider it mounts itself without a
  component class of its own for the part beneath.
* Bad, because a reader who looks for the forms of `Consumer` for several
  values finds none.

### Confirmation

`packages/tree/test/consumer_test.dart` pins D1 and D2.
