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
  slug: "the-painter-that-records-changes-keeps-a-copy"
  surfaces:
    - "packages/tree/lib/src/change_painter.dart"
    - "packages/tree/lib/src/iterable_changes.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-26p"
  legacy-id: null
---

# The painter that records changes keeps a copy of the document, and its entries are applied by id

Without this entry: A later change would have render objects record their own previous state, make an id a render object, or apply an entry by its pointer.

## Context and Problem Statement

A `Document` tells its painter which objects changed
(genesis#a-document-tells-its-painter-what-changed D4), and nothing used it. A
consumer that keeps its tree mounted and is asked now and then what changed
had to compare two written documents, and those cannot tell a datum that was
renamed from one that was removed while another was added.

Two designs were weighed in bead genesis-26p: a painter that keeps a plain
copy of the document, and render objects that each record their own previous
state. The owner ruled on 2026-12-26: "keep the copy" (Nico Spencer).

## Decision Outcome

**D1. The painter that records changes keeps a copy.** `ChangePainter` holds
the document as an immutable `DataSnapshot`. A paint copies again what is
dirty and what stands above it, and shares the rest. What changed is found by
comparing two copies, never by a record kept while the tree changes.

**D2. Render objects do not record their own previous state.** The render
tree only shows (genesis#the-render-tree-is-a-third-tree-that-only-shows D3).
The copy belongs to the painter, and no value flows from it into a build.

**D3. An id is a token.** The copies one painter makes of one render object
have one id, also after a whole paint and after a time outside the document.
The id is a plain object and never the render object, so a snapshot that is
kept holds no part of a tree.

**D4. Entries are applied by id.** An entry of `DocumentChanges` is for the
datum with its id under the parent with its parent id, in the order given.
The JSON Pointer it carries is for a reader and for a formatter: part way
through a group's entries, two children can hold one name.

**D5. The proof is a replay.** Entries applied to the document as it was give
the document as it is, over random histories. A change to the painter, to the
snapshot or to the entries keeps that test.

**D6. The copy may trail the tree by one paint.** That happens when something
changes the tree between the render step and the document's paint of the same
frame. The document asks for a paint in the next frame, and that paint repairs
the copy. When the painter's walk does not come past a datum that `dirty`
names, it copies the whole document, because no later paint need name that
datum again.

### Which calls were the agent's

The owner ruled D1 to D5 with the design. An agent made these calls
in the build bead genesis-wwe or in its build:

* An id survives a whole paint. Without that, the paint after one that threw
  would report every datum as removed and inserted.
* The parent id of the top datum is null, since the document is not a datum.
* An entry does not say whether its parent is a list or a group, and a value
  change does not say where its field stands. The document after holds both.
* D6, which follows from a limit that the review of the document found. The
  paint that is asked for and the whole copy were added after the review of
  the painter: without them the copy could stay wrong.

### Consequences

* Good, because there are three rules: copy what changed and what is above it,
  replace the document when the paint is done, compare two documents.
* Good, because every reader can keep the immutable document it was last sent,
  and a lost reply needs no step of its own.
* Good, because the copy can be compared with the tree. A missed record in
  render objects would be silent.
* Bad, because a document with a `ChangePainter` is held twice, as render
  objects and as the copy. The design measured the copy at about 7% on top of
  what 10,000 fields cost already.
* Bad, because one changed child in a group of n costs n in the paint and in
  the comparison.

### Confirmation

`packages/tree/test/change_painter_property_test.dart`, with
`packages/tree/test/change_painter_test.dart` and
`packages/tree/test/iterable_changes_test.dart`.
