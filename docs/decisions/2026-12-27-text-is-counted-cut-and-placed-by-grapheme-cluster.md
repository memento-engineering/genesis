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
  slug: "text-is-counted-cut-and-placed-by-grapheme-cluster"
  surfaces:
    - "packages/typesetting/lib/src/cell.dart"
    - "packages/typesetting/lib/src/cell_grid.dart"
    - "packages/typesetting/lib/src/ansi_encoder.dart"
    - "packages/typesetting/lib/src/text.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-5r4"
  legacy-id: null
---

# Text is counted, cut and placed by grapheme cluster

Without this entry: a later change would count text by code unit or code point again and split an emoji

## Context and Problem Statement

The terminal renderer counted text in two ways, and neither agrees with what a
reader sees. A text and a box title were measured and cut by code unit, so a
cut could fall inside an emoji and leave half of it on the screen, and a text
that would have fitted was cut. Text was placed by code point, so a letter with
a combining accent took two cells.

Nico Spencer ruled on 2026-12-26 that one character as a reader sees it, a
grapheme cluster, is one character of text, counted with `package:characters`.

## Decision Outcome

**D1.** Text is counted, cut and placed by grapheme cluster. This is the
owner's ruling.

**D2.** One cluster takes one cell, whatever width a terminal shows. The width
of a character that a terminal shows two columns wide stays undone.

**D3.** A carriage return followed by a line feed is one cluster and follows
the rule like any other. Control characters get no treatment of their own: they
are not filtered, replaced or laid out as lines.

### How it was built

These calls are not the owner's.

* A cell holds the first code point of its cluster and the rest apart, and not
  one string, because the constructor of a cell is public and used as a
  constant. Every cell of one code point stays as it was. The governor decided
  this.
* Text is written to the grid one cluster to a cell.
* That the ruling covers a carriage return and line feed pair was the refiner's
  reading: the ruling names no exception, and the package it names keeps the
  pair as one cluster.

### What this changes for the render backends

The double buffer, the diff by value equality and the minimal payload of
genesis#adr-0004-render-backends stay. The value of a cell gains the rest of
its cluster, which equality compares, and combining characters leave the
backlog that entry lists. This entry has no edge to it, because
genesis#genesis-perception-is-retired leaves an edge to a foundational entry to
the owner.

### Consequences

* Good, because no character is split, whatever the width.
* Bad, because a character that a terminal shows two columns wide still moves
  what the terminal shows after it.

### Confirmation

`packages/typesetting/test/cell_grid_test.dart` and
`packages/typesetting/test/render_region_test.dart` pin the rule. This entry is
falsified by a cell that holds part of a cluster, or by a text or a title that
is cut inside one.
