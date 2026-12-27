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
  slug: "fragment-is-the-one-concrete-multi-child-component"
  surfaces:
    - "packages/tree/lib/src/multi_child.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-ggr"
  legacy-id: null
---

# Fragment is the one concrete multi-child component, and it means nothing of its own

Without this entry: A later change would give the fragment data or a subclass, export a second container without a meaning, or move it into the vocabulary of one renderer.

## Context and Problem Statement

A build returns one component. To show nothing, or several things, under a
parent it does not know, a consumer had to write a container class of its own,
because the package exported only the abstract base of
genesis#a41-multichildseed-multichildbranch-a-multi-child-container. The testing
harness lenny needs both forms.

Nico Spencer approved the design that asks for it (lenny-3hn26) on 2026-12-27.
Asked whether the three additions it needs go into genesis or stay in lenny, he
ruled the same day:

> yes, and all three go into genesis

Bead genesis-ggr built this one.

## Decision Outcome

**D1. The tree package exports one concrete multi-child component,
`Fragment`.** It is for children that have no container of their own. It shows
what they show, and nothing when it has none.

**D2. It means nothing else.** It carries no data and no option, and it is
closed to subclassing. A container kind that means something is still a subclass
of the abstract base, so that two kinds never reconcile into one another.

**D3. It belongs to the composition layer and to no renderer.** It adds no
object to a render tree, so it may stand under any renderer. What a parent
refuses from its children it also refuses from a fragment's children.

### Which calls were the agent's

The owner ruled that the addition goes into genesis, and approved the design
that names it. The agent decided that the class is closed to subclassing, and
that it stands beside the abstract base and not among the data components.

### Relation to other entries

This entry applies
genesis#a41-multichildseed-multichildbranch-a-multi-child-container and amends
no entry. The base stays abstract, and the fragment is one more kind.
genesis#the-render-tree-is-a-third-tree-that-only-shows and
genesis#a-render-element-finds-its-render-parent-by-walking-up stand as they
are.

### What falsifies it

A fragment that carries data or can be subclassed, a second exported container
without a meaning, or a fragment that adds an object to a render tree.

### Consequences

* Good, because a build can show nothing, or several things, without a container
  class of its own.
* Bad, because the name is a general one, and a consumer that imports another
  class of that name has to hide one of the two.
* Neutral, because a fragment directly under a document can still show too much,
  and the document refuses it when it paints.

### Confirmation

`packages/tree/test/fragment_test.dart` pins what D1 and D3 say, and that a
fragment and another kind replace one another.
