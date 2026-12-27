---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-notifier-reaches-its-dependencies-through-the-locator"
  surfaces:
    - "packages/tree/lib/genesis_tree.dart"
    - "packages/tree/lib/src/state_notifier_provider.dart"
  obsoletes: []
  updates:
    - "state-notifier-is-the-reactive-primitive-of-genesis"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-786"
  legacy-id: null
---

# A notifier reaches its dependencies through the locator, and the provider that creates it drives it

Without this entry: A later change would let a notifier look something up at its disposal, run its update on every rebuild of the parent, or add a second way for a provided object to reach the tree.

## Context and Problem Statement

A notifier had no way to reach what is provided above it without the types of
the tree. `state_notifier` has an interface for that, the locator, and the
owner held it back on 2026-12-24 (Nico Spencer): “let's hide the locator
interface until we've designed it.”

In question 4 of bead genesis-mcx (Nico Spencer, 2026-12-26) the owner chose
this option:

> Export, and remove (Recommended)

The owner approved the design with the rules below the same day: “approved”.
This entry records the part of that option about the locator, which bead
genesis-786 built. The part that removes the earlier mechanism, by which a
provided object took part in the tree's lifecycle, is built by a later change.

## Decision Outcome

**D1. `LocatorMixin` is the way a provided object reaches its dependencies in
genesis.** The tree package exports it, and the provider that creates a
notifier drives it. A notifier that something else owns is not driven.

**D2. A driven notifier is initialised once and then told to update.** The
provider gives it its locator first. It tells it to update again when a value
that the update watched has changed, and not when only the parent rebuilt.
This last point departs from `flutter_state_notifier`, which updates at every
rebuild of the parent.

**D3. Reading registers nothing, and absence follows the type argument.** A
type argument that does not allow null makes absence an error, and one that
allows it gives null. A provider that holds no value counts as absent.

**D4. Reading during an update is refused in every build mode.** When the
update ends, the locator that was in force before it is in force again.

**D5. What an update watches binds the provider.** The means to watch is lent
for that one call. Using it later is refused in every build mode.

**D6. Nothing is looked up once the provider has left the tree.** So nothing
is looked up from the notifier's disposal. A notifier that must call something
then keeps what it watched, replaces it at each update, and calls what it kept.

### What it amends

genesis#state-notifier-is-the-reactive-primitive-of-genesis: its D3 held the
locator back until genesis had designed it. The locator is designed, so it is
exported, and a notifier that uses it is driven. The rest stands.

### Relation to other entries

* genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal
  stands, and D6 is its rule for a notifier.
* genesis#watch-nullability-follows-the-type-argument stands. The verbs of the
  context still throw as it says, and the locator throws the error that its own
  package documents.
* genesis#a-state-notifier-provider-is-two-providers-on-the-public-base stands.
  No element is added, and a created notifier that has a listener is still
  refused.

### Calls made without the owner

The agent that designed the change made two calls. A notifier whose own hook
fails at mount is disposed like any other that the provider created. A
dependency mocked before the provider sets the locator is replaced.

### What falsifies it

A lookup that succeeds from a notifier's disposal, an update that runs because
the parent rebuilt, a means to watch that works after its update, or a provider
that drives a notifier it did not create.

### Consequences

* Good, because a notifier is written as it is for Flutter and needs one
  import.
* Bad, because an update that relied on running at every rebuild of the parent
  does not run here.

### Confirmation

`packages/tree/test/state_notifier_provider_test.dart` pins D1 to D6, and
`packages/tree/test/release_invariants_test.dart` pins the refusals of D4, D5
and D6 with assertions off.
