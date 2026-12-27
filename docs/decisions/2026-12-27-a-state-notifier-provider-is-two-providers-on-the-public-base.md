---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-state-notifier-provider-is-two-providers-on-the-public-base"
  surfaces:
    - "packages/tree/lib/src/state_notifier_provider.dart"
  obsoletes: []
  updates:
    - "a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary"
    - "a-provider-is-one-inherited-element-on-a-public-base"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-5ad"
  legacy-id: null
---

# The provider of a state notifier is two providers on the public base

Without this entry: A later change would give the notifier provider a delivery of its own again, put a third element into it, or let a created notifier that something else provides be disposed twice.

## Context and Problem Statement

The provider of a state notifier was put together from three public pieces.
It took more elements and states than what it provides needs, and it carried
a delivery of its own beside the one that
genesis#a-provider-is-one-inherited-element-on-a-public-base gave to every
provider.

The owner said on 2026-12-24 (Nico Spencer): “Customs are more effecient on
the tree.” On 2026-12-26 the owner approved the design that gives this
provider its shape, on bead genesis-mcx: “approved”. Section 7.1 of that
design says of this provider: “It is two elements. The provider itself
provides `Controller`. Its state's `buildWithChild` returns a private
`InheritedProvider<Value>` over the child”.

D1 of the entry on the public base says that a provider is one inherited
element, and calls a provider that takes two a falsifier. It was written for
the base alone. Read literally, it forbids what the same design approved.

## Decision Outcome

**D1. The provider of a state notifier is a provider on the public base, and
it is two elements.** It provides two values, the notifier and its state.
The first element provides the notifier, and the one directly beneath it
provides the state. Nothing else stands between its parent and its child.

**D2. A provider takes one element for each value it provides.** A provider
of one value is one element. A provider of two values is two. No provider
takes an element that provides nothing.

**D3. A change of a notifier is delivered by the base.** The provider of a
state notifier has no delivery of its own. What the base rules for every
provider holds for it: the change waits, a rebuild that comes first takes it,
and the last of several changes wins.

**D4. A created notifier that already has a listener is refused.** Something
else provides it, and it would be disposed twice. The mount fails in every
build mode, and the tree does not dispose the notifier it refused.

### What it amends

* genesis#a-provider-is-one-inherited-element-on-a-public-base: its D1 is
  read as D2 above, one element for each value provided. Its falsifier “A
  provider that takes two elements” becomes: a provider that takes more
  elements than the values it provides. The rest stands.
* genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary:
  its D5 names the notifier provider as one that delivers through the binding.
  That delivery belongs to the base, and so to every provider on it. A change
  that arrives during the build is still held until the step is over.

### Relation to other entries

* genesis#state-notifier-is-the-reactive-primitive-of-genesis stands. The
  entry on the public base amended its D5 already, and kept the notifier
  provider out until a later change moved it onto the base. This is that
  change.
* genesis#watch-nullability-follows-the-type-argument stands. A null state is
  no value, and the notifier and its state are each found under the nullable
  spelling of their type.

### What falsifies it

A provider that takes more elements than the values it provides, a delivery
that belongs to the notifier provider alone, or a created notifier that is
accepted while something else listens to it.

### Consequences

* Good, because one delivery serves every provider, and a fault in it is
  fixed once.
* Good, because a state that may be null can be provided.
* Bad, because a notifier that listens to itself before it is returned is
  refused, and has to be provided as one that something else owns.

### Confirmation

`packages/tree/test/state_notifier_provider_test.dart` pins D1, D3 and D4,
and `packages/tree/test/provider_test.dart` pins D2 for a provider of one
value.
