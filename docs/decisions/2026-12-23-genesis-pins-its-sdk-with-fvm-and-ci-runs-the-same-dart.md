---
status: accepted
date: 2026-12-23
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "genesis-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart"
  surfaces:
    - ".fvmrc"
    - ".github/workflows/ci.yml"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by:
    - genesis-moves-to-flutter-3-50-3-with-its-ci-and-its-format
  bead: "genesis-m8y"
  legacy-id: null
---

# genesis pins its SDK with fvm and CI runs the same Dart

## Context and Problem Statement

Nothing in genesis pinned the SDK a host builds it with, so a grid station
built and validated it on whatever Dart and Flutter came first on that host's
PATH. On 2026-12-23 the gate of a sibling repository, butane_flutter, failed
in package resolution on a host whose first `dart` and `flutter` were of two
Flutters. CI already named Dart 3.12.2, the Dart of Flutter 3.44.8.

A station runs a repository's builds and validation plans on the Flutter its
root pin names
(grid#a-substations-build-and-validation-plans-run-on-the-dart-sdk-its-fvmrc-pins).
Nico Spencer ruled on 2026-12-21 that the repositories pin their SDK with fvm
(grid#grid-pins-its-sdk-with-fvm-and-ci-runs-the-same-dart), and on 2026-12-23
that genesis pins the version it runs on today before any upgrade.

## Decision Outcome

**D1. genesis pins its SDK with fvm.** The pin sits at the repository root and
names Flutter 3.44.8, whose Dart is 3.12.2, because that is the version
genesis runs on today and a pin that upgrades nothing changes no code.

**D2. CI runs the Dart of the pin.** A change that moves the pin moves CI's
version and the tree's format with it, because a tree formatted by one Dart
can fail another's format check.

This entry amends no entry and obsoletes none.

### Consequences

* Good, because the station, CI and a developer who uses fvm run genesis on
  one SDK.
* Bad, because a station without Flutter 3.44.8 installed under fvm cannot
  build genesis until its operator installs it.
* Neutral, because every package's `sdk` constraint stays as it is: the floor
  says what the package needs, and the pin what it is built with.

### Confirmation

This entry is falsified if CI names a Dart other than the one the pinned
Flutter carries, or if a change moves the pin and leaves CI's version or the
tree's format behind.
