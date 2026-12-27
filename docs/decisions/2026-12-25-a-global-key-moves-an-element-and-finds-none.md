---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-global-key-moves-an-element-and-finds-none"
  surfaces:
    - "packages/tree/lib/src/key.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/build_owner.dart"
  obsoletes: []
  updates:
    - "a40-first-class-key-type-on-the-spine-seed-key-typed-key-del"
    - "release-mode-tree-invariants-throw-in-release"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
  bead: "genesis-ztf"
  legacy-id: null
---

# A global key moves an element and finds none

Without this entry: A later change would add a lookup through a key (a current state, context or element getter), make the registry public or scoped by a component, or let one key name two places; or it would cite the old refusal of GlobalKey to remove the move.

## Context and Problem Statement

genesis#a40-first-class-key-type-on-the-spine-seed-key-typed-key-del gave the
spine a typed `Key` and ruled "No `GlobalKey`": cross-tree lookup was refused,
and a future need was to be "a separate, explicit, opt-in mechanism". Without
one, a component that moves to another parent is a new element, and the state
it held ends.

Nico Spencer ruled on 2026-12-24, in the design session of bead genesis-l71,
that genesis has global keys, and on the two questions that shape them. On a
scope component for the registry: "yes, drop GlobalKeyScope and put the
registry on BuildOwner". He approved the design, which offers no lookup
through a key, the same day. Bead genesis-ztf builds it, on the lifecycle of
genesis#element-takes-flutters-inactive-lifecycle.

## Decision Outcome

**D1. A global key moves an element.** A component that carries a `GlobalKey`
and leaves one parent for another in the same flush keeps its `Element`, its
`State` and its subtree. One that nobody takes by the end of the flush is
unmounted like any other. This replaces the "No `GlobalKey`" clause of
genesis#a40-first-class-key-type-on-the-spine-seed-key-typed-key-del.

**D2. A global key finds nothing.** A key has no member that returns the
element, the context or the state it names, and the registry is not public.
This keeps the part of that clause that mattered: an element is reached by
walking from a root, and a value by an inherited lookup.

**D3. The registry belongs to the `BuildOwner`.** One owner is one namespace.
There is no scope component.

**D4. One key names one place.** A key used at two places in the tree at once
throws a `StateError` in every build mode. This adds a guard to the three of
genesis#release-mode-tree-invariants-throw-in-release. A legitimate move never
throws.

**D5. Three kinds.** `GlobalKey` is equal only to itself. `GlobalValueKey<T>`
is equal by type and value, and `GlobalObjectKey` by identity; both extend
`GlobalKey`. Any component may carry one.

### Consequences

* Good, because state survives a move without any consumer writing a host or a
  portal for it.
* Good, because the tree stays one-way: nothing is reachable through a key.
* Bad, because a moved subtree sees new ancestors, so every element in it that
  watched something rebuilds.
* Bad, because a `GlobalKey()` created in a `build` never matches; it must be
  kept, or be a `GlobalValueKey`.

### Confirmation

`packages/tree/test/global_key_test.dart` pins D1 and D4, and
`packages/tree/test/release_invariants_test.dart` pins D4 with assertions off.
