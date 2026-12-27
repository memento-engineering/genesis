---
status: accepted
date: 2026-12-24
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "state-notifier-is-the-reactive-primitive-of-genesis"
  surfaces:
    - "packages/**"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by:
    - a-notifier-reaches-its-dependencies-through-the-locator
    - a-provider-is-one-inherited-element-on-a-public-base
  bead: "genesis-oqz"
  legacy-id: null
---

# state_notifier is the reactive primitive of genesis

Without this entry: a later change would write a second notifier type, or export the locator interface before it is designed

## Context and Problem Statement

The tree package could provide only a value that a rebuild above the
provider changes. An object that holds a value and announces its changes had
no provider, and a consumer wrote its own. genesis#adr-0001-foundations
Decision 7 left the choice open: "any future genesis-level reactive helper
must pick a lane or stay Riverpod-agnostic".

Nico Spencer ruled on 2026-12-24:

> i think i'm comfortable with making state_notifier our reactive primitive
> like ChangeNotifier and ValueNotifier in flutter.

> We'll need our own so yes this name is appropriate [...] We should also
> make sure our APIs align with `provider` and `state_notifier` so agents
> have so familiarity if they're trained on flutter.

> let's hide the locator interface until we've designed it.

## Decision Outcome

**D1.** `state_notifier` is the reactive primitive of genesis. An object that
holds a value and announces its changes to listeners is a state notifier, and
genesis writes no second type for that purpose.

**D2.** The tree package depends on `state_notifier` and exports the notifier
type from its own library. A consumer needs one import and no dependency of
its own.

**D3.** The locator interface of `state_notifier` is not exported until
genesis has designed it. Until then a notifier that uses it gets no special
treatment from the tree.

**D4.** The reactive API of genesis aligns with Flutter's `provider` and with
`state_notifier`, so that a reader who knows them finds familiar names and
shapes.

**D5.** A notifier's change reaches the tree after the running flush and
never inside it. Changes made before that delivery arrive as one, with the
last value. The design of this change decided this clause; the owner's words
do not cover it. The reason is genesis#mid-flush-dirty-must-target-a-descendant:
a notifier can change during the build of any element, and a build may dirty
only what is beneath it.

D1 leaves `StateCell`, which
genesis#a29-sprout-a-hooks-style-stateful-primitive-in-tree-s-compos
ratifies, as it is: a cell is one element's own hook state, it has no
listeners, and setting it rebuilds that element only.

This entry picks the lane that Decision 7 of genesis#adr-0001-foundations asks
for and amends no entry. `state_notifier` does not depend on Riverpod, so
Riverpod stays a consumer's choice. The element base gains nothing, as
genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico requires.

### Consequences

* Good, because a consumer no longer writes its own element for a value that
  changes by itself.
* Bad, because the tree package gains a third-party dependency, and a
  breaking release of it reaches every consumer.
* Neutral, because a reader sees a change one flush after it was made.

### Confirmation

This entry is falsified by a second genesis type that holds a value and
announces its changes to listeners, by a locator name exported before an
entry designs it, or by a notifier's change that marks the tree dirty inside
the build that made it.
