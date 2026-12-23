---
status: accepted
date: 2026-12-23
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "genesis-moves-to-flutter-3-50-3-with-its-ci-and-its-format"
  surfaces:
    - ".fvmrc"
    - ".github/workflows/ci.yml"
  obsoletes: []
  updates:
    - "genesis-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-ouf"
  legacy-id: null
---

# genesis moves to Flutter 3.50.3 with its CI and its format

## Context and Problem Statement

genesis was pinned to Flutter 3.44.8, the version it ran on when the pin
was made. Under that version's Dart, a Dart program killed on macOS while it
starts a child process leaves that child stuck for good; from Dart 3.14.0 it
does not (grid#grid-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart). The
grid and lunar repositories run on Flutter 3.50.3, and Nico Spencer ruled on
2026-12-23 that the repositories move to it one at a time.

## Decision Outcome

**D1. genesis is built, checked and formatted with Flutter 3.50.3, whose
Dart is 3.14.3.** This replaces the version that D1 of
genesis#genesis-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart names. The
rest of that entry stands, and this move follows its D2: the pin, CI's
version and the tree's format change together.

**D2. The move raises no package's SDK floor and changes no public API.** A
floor says what a package needs, and the pin says what genesis is built
with. A failure that only a public API change could fix is reported to a
person and not worked around.

### Consequences

* Good, because a build killed on macOS while it starts a child no longer
  leaves that child behind.
* Good, because genesis, grid and lunar are built with one SDK.
* Bad, because a station without Flutter 3.50.3 installed under fvm cannot
  build genesis until its operator installs it.
* Neutral, because the reformat touches code whose behaviour does not change.

### Confirmation

This entry is falsified if the pin or CI names another version with no later
entry recording it, or if the move raised a package's SDK floor or changed a
public API.
