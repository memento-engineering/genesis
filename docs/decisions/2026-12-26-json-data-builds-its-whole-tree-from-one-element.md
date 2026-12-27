---
status: accepted
date: 2026-12-26
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "json-data-builds-its-whole-tree-from-one-element"
  surfaces:
    - "packages/tree/lib/src/json_data.dart"
  obsoletes: []
  updates:
    - "json-data-shows-what-json-encode-takes-as-node-sequence-and-field"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-qqi"
  legacy-id: null
---

# JsonData builds its whole tree from one element

Without this entry: A later change would nest a JsonData for each value again, or drop the key from the component of a map's entry.

## Context and Problem Statement

`JsonData` mounted an element of its own for every value inside the value it
was given. Its build returned a `Node` or a `Sequence` whose children were
again `JsonData` components, so each JSON value cost a stateless element
beside the element of its `Field`, `Node` or `Sequence`. The nested components
did nothing but build one child each.

Measured on feature/render-tree at 3e6186a, on the desktop Dart VM: a list of
2,000 records with 15 JSON values each mounted 30,001 elements of `JsonData`.
The same data written by hand as `Node`, `Sequence` and `Field` mounts none.

Asked whether to make `JsonData` build its whole subtree from one element,
Nico Spencer ruled on 2026-12-26: "yes".

This amends
genesis#json-data-shows-what-json-encode-takes-as-node-sequence-and-field.
Every rule there about what is taken, how it is shown and what is refused
stays in force.

## Decision Outcome

**D1. One `JsonData` mounts one element of its own, whatever it is given.** Its
build returns the complete tree of `Node`, `Sequence` and `Field`. No
`JsonData` is created inside another.

**D2. The component built for a map's entry carries the entry's key itself.**
The key stays of the private type. The items of a list carry no key, and
neither does the component at the top: a key given to `JsonData` stays on
`JsonData`.

**D3. A value that is refused anywhere is refused by the build of the one
`JsonData`.** Nothing of that `JsonData` is built. Before, the element of the
nested value threw, after those above it were built. The frame throws either
way, with the same exception type and message. One rare map is an exception:
one that holds two equal string keys, as `Map.identity` can, and a refused
value besides. It threw the `StateError` for a duplicate child key, and now
throws the `ArgumentError` for the refused value.

A map or a list is copied before anything in it is shown. A `toJson` in it may
change it, and what is painted is what it held before, as it was when each
value had an element of its own.

### Which calls were the agent's

The owner ruled D1. The agent made D2 and D3 in the design of bead
genesis-qqi: D2 so that an entry keeps its render object when the map's order
changes, and D3 as an accepted effect of D1. The agent added the copy and named
the exception in D3 after a review of the change.

### Consequences

* Good, because the measured list mounts 1 element of `JsonData` in place of
  30,001.
* Good, because what is painted, what is refused and which render object
  answers to which entry do not change.
* Neutral, because every build still walks the whole value, as it did before.

### Confirmation

`packages/tree/test/json_data_test.dart`: "mounts one element of its own for a
whole value", "keeps the render object of each entry in another order", "keeps
the render object of each entry, whatever its kind", "keeps a key given to
JsonData on JsonData alone" and "may change the map or list it stands in, which
is read before".
