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
  slug: "a-json-patch-removes-before-it-adds-and-leaves-out-order-in-a-group"
  surfaces:
    - "packages/tree/lib/src/json_patch_formatter.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-26p"
  legacy-id: null
---

# A JSON Patch of a document writes a rename as a remove and an add, and leaves out a group's order

Without this entry: A later change would write a group's operations in the order of the entries, write a renamed datum as it is and then apply its changes twice, or take an empty patch for a fault when only an order or a list item's name changed.

## Context and Problem Statement

`ChangePainter` says what changed in a document as Dart values
(genesis#the-painter-that-records-changes-keeps-a-copy). A reader in another
process needs a standard format. The owner ruled on the design in bead
genesis-26p (Nico Spencer, 2026-12-25 and 2026-12-26): an entry is addressed
by a JSON Pointer, and "replay as the proof, ship the json patch formatter
separately".

A JSON Patch (RFC 6902) has no operation for a rename that keeps what is
inside, and a JSON object has no order. The entries of a `DocumentChanges`
are applied by id, and part way two children of a group can have one name. A
patch goes by path, so it cannot follow the entries of a group as they stand.

## Decision Outcome

**D1. A patch turns the document before into the document after.** The
document is `{}` when it shows nothing and `{root.name: value}` otherwise, as
`JsonPainter` writes it
(genesis#render-tree-and-binding-build-calls-made-without-the-owner D10). So
the first patch a reader gets applies to `{}`.

**D2. It is a formatter and not a painter.** `JsonPatchFormatter` reads a
`DocumentChanges` at any time and never the render tree, since one patch can
span many frames.

**D3. A datum renamed in a group is a remove and an add.** It is added as it
was, and what changed inside it follows as operations of its own under the
new name. So nothing is applied twice.

**D4. In a group every remove comes before every add.** Otherwise a child
that joins under a name its sibling gives up in the same patch is written and
then removed.

**D5. A patch leaves out what the JSON document does not hold.** The order of
a group's children and the names of a list's items are not written. Changes
that are not empty can therefore give an empty patch. The old values are not
written either.

**D6. NaN and the infinities throw `StateError`**, as they do for
`JsonPainter`, and nothing is written on the sink then.

### Which calls were the agent's

The owner ruled D1 to D6 with the design. These were left open, and an agent
made them in the build bead genesis-ibf:

* The order inside a group's operations: the children that left, the old
  names of the renamed, their new names, the children that joined. Any order
  inside each half gives the same document. A fixed one lets a test compare
  whole patches.
* The kind of a parent, and where a changed field stands, are looked up in
  the document after.
* Only what a patch writes is checked for NaN and the infinities. A check of
  the whole document would make each patch cost as much as the document.
* An add at the end of a list has its index and never `-`. A patch is one
  line with no trailing newline, and one with no operation is `[]`.

### Consequences

* Good, because any reader that applies JSON Patch can follow a document.
* Good, because one `DocumentChanges` can be written for many frames at once.
* Bad, because a renamed group is sent whole.
* Bad, because a reader who needs an old value, or the order within a group,
  has to read the entries.

### Confirmation

`packages/tree/test/json_patch_formatter_test.dart` applies the patches of
random histories with a strict applier and pins each case.
