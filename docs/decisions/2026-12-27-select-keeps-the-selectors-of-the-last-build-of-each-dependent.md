---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "select-keeps-the-selectors-of-the-last-build-of-each-dependent"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
    - "packages/tree/lib/src/inherited_provider.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/buildable_element.dart"
  obsoletes: []
  updates:
    - "a31-branch-purity-invariant-lazy-dependent-set-decider-nico"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-1i0"
  legacy-id: null
---

# select keeps the selectors of the last build of each dependent

Without this entry: A later change would keep selectors of an earlier build, clear them by a microtask, allow select outside a build, or refuse the spine its one call.

## Context and Problem Statement

An element that needs one part of a provided value took the whole value and
was rebuilt at every change of it. Flutter's package `provider` has a lookup
for a part of a value. The owner ruled on what genesis takes in question 1 of
bead genesis-mcx (Nico Spencer, 2026-12-26), by choosing this option:

> select, Consumer, Provider.of

This entry records the part of that option about `select`. The other parts are
recorded in genesis#provider-of-is-the-lookup-that-watch-and-read-are-defined-by
and genesis#consumer-takes-one-value-with-the-builder-signature-of-provider, and
the second of these also records that the `Selector` family is refused.

A selector belongs to one build of the element that asks. The provider
therefore has to learn when that element begins to build again, and the element
base had no call for it. The package `provider` clears its selectors with a
microtask. That does not work here, because several flushes can run with no
microtask between them. The owner approved the change to the element base with
the design of the same bead (Nico Spencer, 2026-12-26): "approved". Bead
genesis-1i0 built it.

## Decision Outcome

**D1. genesis takes the lookup of a part of a value from `provider`.** It has
the name and the signature it has there.

**D2. An element that begins a rebuild tells the inherited elements it depends
on.** It does so before its build runs. The element base gains that one call
and no field.

**D3. The selectors held for a dependent are those of its last build.** A
dependent that asked for no part in its last build, and does not take the whole
value, is not told of a change. That holds when a value arrives too.

**D4. A part is selected from a build only.** The provider refuses it anywhere
else, in every build mode. In the one-time initialisation of a state the rule
is the one of genesis#lifecycle-phase-guard-is-public-tree-api, which this entry
follows and does not change.

**D5. A dependent on the whole value stays one.** Selecting a part never
narrows it. It is told of every change that the provider announces, also when it
waits for a rebuild already.

**D6. A dependent whose last build threw is always told.** That build may not
have reached all its lookups. A selection that has no result counts as changed,
and the dependency stands also when the selector throws.

**D7. Results are compared by the contents of their collections, as `provider`
compares them.** The comparison is the one of the package `collection`, which
the owner approved as a dependency with the design.

**D8. When one value replaces another, the first part that differs rebuilds the
dependent.** A selector that throws then does the same, and the build that
follows meets the error. A dependent that holds only selectors and waits for a
rebuild already is passed over, because it rebuilds anyway.

**D9. A value that arrives where none was held, and one that goes absent,
rebuild every dependent that holds a selector.** No selector is asked. For an
arrival this follows D10 of
genesis#a-provider-is-one-inherited-element-on-a-public-base: a dependent that
holds a selector is one of those who watch. The dependent of D3 that asked for
nothing is not one of them.

**D10. Absence follows the type argument.** The rule is the one of
genesis#watch-nullability-follows-the-type-argument. Where the type allows
absence, the selector is given null.

**D11. A part is selected from a provider only.** Any other inherited element
refuses the selector, as it refuses every aspect it does not know.

### What it amends

genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico keeps the
element base to identity, reconcile, dirtiness and one rebuild hook, and
sanctions inherited-value propagation as an exception. That exception gains the
one call of D2. The rest of that entry stands.

### Relation to other entries

The entries cited above stand. Decision 3 of genesis#adr-0001-foundations stands
too, because the exception it sanctions stays bounded.

What a provider announces when one value replaces another does not change. D6 of
genesis#a-proxy-stays-mounted-while-its-value-comes-and-goes and D10 of
genesis#a-provider-is-one-inherited-element-on-a-public-base stand: a provider
that disposes its values still announces every replacement, also by an equal
value, and a dependent on the whole value is told of each.

Selecting then passes over a dependent whose selected part is equal. A selected
part is therefore data and not a kept handle. A state that keeps an object the
provider disposes takes it with `watch`, as D1 of
genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal rules.

### A call made by the agent

The ruling does not say how a dependent is told because of a selector. It takes
the same path as one that watches, so a state is told that its dependencies
changed.

### What falsifies it

A dependent that is rebuilt for a part only an earlier build selected, or one
that is not rebuilt at the next change after a build that threw.

### Consequences

* Good, because an element that uses one part of a value is not rebuilt for the
  others.
* Good, because code written from knowledge of Flutter's package compiles here.
* Bad, because a selector that returns an object the provider disposes may keep
  the old one when the new one is equal to it.

### Confirmation

`packages/tree/test/select_test.dart` pins the rules a caller can observe.
