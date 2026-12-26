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
  slug: "genesis-perception-is-retired"
  surfaces:
    - "packages/tree/lib/data.dart"
    - "packages/*/test/**"
    - "docs/component-element-migration.md"
  obsoletes: []
  updates:
    - "the-data-renderer-ships-in-genesis-tree-with-sequence"
    - "a22-expression-row-tests-consume-genesis-perception-no-reinv"
    - "a15-perception-tree-domain-mapping-decisions-from-the-rebuil"
    - "a12-subclass-mechanics-perception-extends-the-tree-spine-dec"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-26p"
  legacy-id: null
---

# genesis_perception is retired: its vocabulary is the data renderer's, and a domain adds no names for spine types

Without this entry: A later change would bring the package or a compatibility library back, wrap the owner, context and elements of the tree in domain names again, or take test fixtures from a package that is gone.

## Context and Problem Statement

`genesis_perception` was the measurement domain, built by subclassing the
tree spine
(genesis#a12-subclass-mechanics-perception-extends-the-tree-spine-dec,
genesis#a15-perception-tree-domain-mapping-decisions-from-the-rebuil). Two
things made it redundant. The data renderer took its vocabulary, so `Node` and
`Field` were declared twice
(genesis#the-data-renderer-ships-in-genesis-tree-with-sequence D2). The rest
gave spine types a second name: an owner, a context, an element, a state. No
library code in this repository imported it. Three packages had it as a
development dependency, for test fixtures
(genesis#a22-expression-row-tests-consume-genesis-perception-no-reinv).

The owner ruled on it in the design of bead genesis-26p (Nico Spencer,
2026-12-25 and 2026-12-26): "retire genesis_perception". On the renamed types:
"Seems like we can just store preciption data in the context that genesis
tracks." On whether the one-call fold and the tree projection both go without
a replacement: "yes and yes."

## Decision Outcome

**D1. The package is retired.** `packages/perception` is deleted, and there is
no compatibility library. The four test cases that pinned something no other
test pinned are in `packages/tree/test`.

**D2. Its names have these replacements.**

| In the package | Replacement |
|---|---|
| `Node`, `Field` | the same names from `package:genesis_tree/data.dart`; `Field` takes null, a bool, a number, a string or an enum |
| `Perception`, `PerceptionElement`, `NodeElement`, `FieldElement` | none; the elements of the data renderer are private |
| `PerceptionOwner`, `flushHarvest`, `onNeedsHarvest` | `TreeBinding` |
| `PerceptionContext`, `perceptionId`, `markNeedsHarvest` | `BuildContext`, `elementId`, `markNeedsRebuild` |
| `StatelessPerception`, `StatefulPerception`, `PerceptionState`, `perceived`, `InheritedPerception` | `StatelessComponent`, `StatefulComponent`, `State`, `setState`, `InheritedComponent` |
| `serializePerceptionFragment` | a `Document` with a `JsonPainter` |
| `projectPerceptionTree` | none; `toStringDeep()` dumps an element tree as text |

**D3. A domain keeps its data in the context the tree has.** It provides a
value with an inherited component and reads it from `BuildContext`. It adds no
owner, context, element or state class that only gives a spine type another
name.

**D4. No function mounts a tree and folds it in one call.** Nothing replaces
`serializePerceptionFragment` as one. A caller that wants the data of a tree
attaches a `Document` to a `TreeBinding`, with a painter.

**D5. Fixtures come from `package:genesis_tree/data.dart`.** A test or a demo
takes `Node`, `Field` and `Sequence` from there. No package invents a data
vocabulary for its fixtures.

### What changes in the four entries this one updates

* genesis#the-data-renderer-ships-in-genesis-tree-with-sequence: in D5,
  `genesis_perception` lapses as the second source of `Node` and `Field`, and
  so does the consequence that two packages declare them. The rest stays, as
  amended before.
* genesis#a22-expression-row-tests-consume-genesis-perception-no-reinv: the
  source of fixtures lapses, and so does the one-directional import rule, which
  has no package left to name. These stay: no fixture vocabulary is invented,
  the library of `genesis_typesetting` knows no domain types, and the tests of
  the spine in `genesis_tree` keep a small `Node` of their own.
* genesis#a12-subclass-mechanics-perception-extends-the-tree-spine-dec: all of
  it lapses. There is no perception domain to subclass the spine, and D3 says
  what a domain does.
* genesis#a15-perception-tree-domain-mapping-decisions-from-the-rebuil: the
  mapping lapses, with every name in it. Two of its calls stay, because the
  data renderer makes them too: a component that only composes has no element of
  the artifact kind, and `Field` is not generic and holds null.

ADR-0001 Decisions 1 and 6 (genesis#adr-0001-foundations) and ADR-0004
Decision 5 (genesis#adr-0004-render-backends) also describe the package. What
they say of it is a record of what was. This entry has no edge to them: an
edge to a foundational entry is the owner's call.

### Which calls were the agent's

The owner ruled the design as a whole, D1 to D5 with it. These calls it left
open, and an agent made them in the build bead genesis-ubx or in its build:

* A test that needs a container inside a `Stage` uses a test-only component,
  `Group`, which carries no data and so is not a second vocabulary. A `Stage`
  does not accept data objects: an object attaches only under its own renderer
  (genesis#the-render-tree-is-a-third-tree-that-only-shows).
* The dialogue tests read names, values, nesting and order from a document, and
  identity, keys and mounting from elements. A document cannot show that an
  element is the same one.
* Which parts of the four entries lapse and which stay, as listed above.
* The entry has edges only to the four entries the owner was shown.

### Consequences

* Good, because `Node` and `Field` are declared once.
* Good, because a consumer learns one set of names for the tree.
* Bad, because every consumer of the package has to move, and nothing in the
  repository eases it but the table above.
* Bad, because a data `Node` is a render component. It cannot stand inside a
  `Stage`, and `visitChildren` of its element does not give its children
  directly, so a fixture that relied on either had to change.

### Confirmation

`packages/tree/test/data_renderer_test.dart` and
`packages/tree/test/build_context_separation_test.dart` hold the four moved
cases. `docs/component-element-migration.md` holds the table for consumers.
