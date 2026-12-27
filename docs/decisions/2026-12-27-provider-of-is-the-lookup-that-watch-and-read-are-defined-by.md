---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "provider-of-is-the-lookup-that-watch-and-read-are-defined-by"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-9fp"
  legacy-id: null
---

# Provider.of is the lookup that watch and read are defined by

Without this entry: A later change would give the static lookup another name or signature than provider has, let watch or read answer differently from it, or add a check that refuses a listening call outside a build.

## Context and Problem Statement

Flutter's package `provider` has one static way to take a value from the
context, and defines its two verbs by it. `genesis_tree` had the two verbs,
each with a lookup of its own, and not the static.

The owner's standing rule for the provider cluster (Nico Spencer, 2026-12-24)
is that the same thing gets the same name and signature as in `provider`. He
ruled on this lookup in question 1 of bead genesis-mcx (2026-12-26), by
choosing this option:

> select, Consumer, Provider.of

This entry records the part of that option about the static lookup. He
approved the design that leaves out the build check on the same day:
“approved”. Bead genesis-9fp built it.

## Decision Outcome

**D1. genesis takes `Provider.of` with the signature it has in `provider`.**
It takes the context, and it listens unless the caller says otherwise. What it
answers when there is no value follows the type argument, as for the verbs.

**D2. The two verbs are defined by it.** `watch` is the call that listens and
`read` is the call that does not. There is one lookup and one rule for
absence, so the static and the verbs cannot come to disagree.

**D3. No check is added that a listening call is made in a build.** The
package `provider` asserts this, and genesis departs from it here. A listening
call from an event handler of a stateless component registers a dependency, as
it did before. A state and a provider are held to their phases as before.

### Relation to other entries

This entry applies D4 of
genesis#state-notifier-is-the-reactive-primitive-of-genesis and amends no
entry. D1 and D2 of genesis#watch-nullability-follows-the-type-argument hold
for the static too. A call that does not listen is a `read`, so its result is
not stored, as genesis#a-value-from-read-is-not-stored and D3 of
genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal rule.

### What falsifies it

A verb that answers differently from the static for the same type argument, a
signature that differs from the one in `provider`, or a check of the build
phase that the static makes itself.

### Consequences

* Good, because a call written from knowledge of Flutter's package is right
  here too.
* Bad, because a listening call from an event handler of a stateless component
  is still not reported.

### Confirmation

`packages/tree/test/provider_test.dart` pins D1 and D2.
