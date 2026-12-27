---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "an-inherited-element-is-found-by-the-type-it-provides"
  surfaces:
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/inherited.dart"
    - "packages/tree/lib/src/build_context.dart"
  obsoletes: []
  updates:
    - "watch-nullability-follows-the-type-argument"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-sa5"
  legacy-id: null
---

# An inherited element is found by the type it provides, and it may hold no value

Without this entry: A later change would make the lookup skip an inherited element that holds null again, and a provider could not stay mounted without a value.

## Context and Problem Statement

The inherited lookup found an ancestor by asking it for a non-null value. An
inherited element that held null was passed over, and nothing depended on it.
A provider that had no value for a time therefore had to leave the tree.

The owner ruled on this in question 7 of bead genesis-mcx (Nico Spencer,
2026-12-26): "👍". The ruling is that a provider's inherited element stays
mounted with no value. Bead genesis-sa5 built the lookup that this needs.

## Decision Outcome

**D1. An inherited element is found by the type it provides.** The match is
exact, as before. Whether the element holds a value plays no part in it.

**D2. An inherited element may hold no value.** A lookup that finds one
returns null. A lookup that binds depends on it all the same, so the element
that asked is rebuilt when a value arrives.

**D3. The nearest one answers.** "No value" is an answer: an inner inherited
element that holds none hides an outer one of the same type that holds one.

### What it amends

* genesis#watch-nullability-follows-the-type-argument: the mechanism behind
  its D2. A provider still registers under the nullable spelling of its type,
  and every verb still asks for that spelling. A null result no longer proves
  that no provider stands above.

### Relation to other entries

* genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico and
  Decision 3 of genesis#adr-0001-foundations stand. The change stays inside
  inherited-value propagation, and the element base gains no state.

### What falsifies it

A lookup that passes an inherited element of the type it asks for, or one
that finds such an element and does not depend on it when it should bind.

### Consequences

* Good, because a provider can lose its value and keep its subtree's
  dependencies.
* Bad, because a null result alone does not tell an absent ancestor from one
  that holds no value.

### Confirmation

`packages/tree/test/inherited_test.dart` pins D1 to D3.
