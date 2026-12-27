---
status: accepted
date: 2026-12-27
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "text-with-longer-grapheme-clusters-is-outside-the-same-bytes-promise"
  surfaces:
    - "packages/typesetting/lib/src/ansi_encoder.dart"
    - "packages/typesetting/lib/src/text.dart"
  obsoletes: []
  updates:
    - "typesetting-is-a-renderer-on-the-shared-render-tree"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-f9z"
  legacy-id: null
---

# Text with longer grapheme clusters is outside the same-bytes promise of the typesetting split

Without this entry: a reader of D6 would hold the renderer to the bytes from before the split for an emoji or a letter with a combining accent, and bring back counting by code unit

## Context and Problem Statement

D6 of genesis#typesetting-is-a-renderer-on-the-shared-render-tree says that a
stage writes the same bytes for a given tree as before the split, and that the
few exceptions are listed in D7 of
genesis#typesetting-split-build-calls-made-without-the-owner.

A later ruling of the owner (Nico Spencer, 2026-12-26),
genesis#text-is-counted-cut-and-placed-by-grapheme-cluster, replaced counting
and cutting by code unit. It has no edge to the entry that holds D6 and does
not name it, so a reader of D6 found the old promise in force for all text.

## Decision Outcome

This entry adds no ruling. It says how D6 is read since that later one.

* D6 is read with its earlier amendment for frames that reported an error,
  genesis#a-step-that-throws-is-reported-and-buys-one-follow-up-frame.
  This entry neither changes that amendment nor restores the clause it
  replaced.
* So read, D6 still holds for text and box titles in which
  every grapheme cluster is one code unit.
* For text or a box title with any longer cluster, the bytes can differ,
  in placement or in where it is cut, by
  genesis#text-is-counted-cut-and-placed-by-grapheme-cluster.
  A longer cluster is one of more than one code unit. It is a cluster of
  several code points, or a single code point of two code units, such as the
  plain emoji U+1F600.
* The clusters of a box title are those of the title as it is drawn, with a
  space on each side. A title that begins with a combining accent forms a
  longer cluster with the space before it, and so does one that ends with a
  character that joins the next, such as U+0600, with the space after it.

The list in D7 stays as it is. It names what the split changed, and this
difference came from a ruling made after it.

### Consequences

* Good, because a reader of D6 is led to the ruling that changed it.
* Bad, because D6 is now read with one more entry beside it.

### Confirmation

The tests that genesis#text-is-counted-cut-and-placed-by-grapheme-cluster names
pin the ruling. This entry is falsified by a text, or a box title as it is
drawn, of clusters of one code unit each whose bytes differ from those before
the split, for a reason that neither D7 nor an amendment of D6 gives.
