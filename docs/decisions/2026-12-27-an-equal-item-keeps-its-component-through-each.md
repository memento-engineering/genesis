---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "an-equal-item-keeps-its-component-through-each"
  surfaces:
    - "packages/tree/lib/src/each.dart"
    - "packages/tree/lib/src/element.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-c70"
  legacy-id: null
---

# An equal item keeps its component through Each, and the reconcile compares by identity only

Without this entry: A later change would add an equality check to the reconcile to make lists cheap, give the list component a comparison option, or drop what it keeps whenever its functions are new.

## Context and Problem Statement

The reconcile skips a child only when it is handed the identical component,
as genesis#a18-port-the-identical-config-fast-path-into-branch-reconcil rules.
A build that makes a new component for each item of a list therefore has every
child built again, although most items did not change. Nothing in the package
kept the component of an item that is equal.

Nico Spencer approved the design that asks for it (lenny-3hn26) on 2026-12-27.
Asked whether the three additions it needs go into genesis or stay in lenny, he
ruled the same day:

> yes, and all three go into genesis

Bead genesis-c70 built this one.

## Decision Outcome

**D1. An equal item keeps its component through `Each`.** Equality is that of
the item itself. Whoever wants another notion of equality gives items that have
it. There is no option for it.

**D2. The reconcile compares by identity only.** A component that is equal and
not identical is still an update. No list helper is a reason to change that.

**D3. What is built for an item depends on that item alone.** A new function
therefore drops nothing that is kept. A caller who must change what is built for
equal items gives the component a new key. The reason is that a function written
in a build is new in every build, so the other choice would defeat the component
nearly everywhere.

**D4. The component makes the keys of its children itself.** Two authors then
cannot key one list in two ways. It refuses two items with one identity.

**D5. It keeps something only for the items of its last build that returned.**
A build that threw changes nothing of what is kept.

### Which calls were the agent's

The owner ruled that the addition goes into genesis, and approved the design
that names the component. The agent decided the rest, the treatment of a build
that threw in D5 among it.

### Relation to other entries

This entry applies
genesis#a18-port-the-identical-config-fast-path-into-branch-reconcil and
genesis#fragment-is-the-one-concrete-multi-child-component, and amends neither.

### What falsifies it

A comparison other than identity in the reconcile, an equal item that is built
again in a rebuild with the same key on the component, also when a build that
threw came between, or an option for equality.

### Consequences

* Good, because a change of one item in a long list builds one child, with no
  care taken by the author of the list.
* Bad, because a function that reads something besides its item shows an old
  value, and nothing reports it.
* Bad, because an item that is changed in place is equal to itself, and its
  child is not built again.
* Neutral, because every item still gets a child: this is no lazy list.

### Confirmation

`packages/tree/test/each_test.dart` pins what D1, D3, D4 and D5 say. Its tests of
a failed build between two good ones confirm D5.
`packages/tree/test/identical_component_fast_path_test.dart` pins D2.
