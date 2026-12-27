---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-watch-that-finds-no-provider-does-only-the-spine-lookup"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
  obsoletes: []
  updates:
    - "watch-nullability-follows-the-type-argument"
    - "a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-4xu"
  legacy-id: null
---

# A watch that finds no provider does only the lookup of the spine, and ProviderScope and AvailabilityRegistry are removed

Without this entry: A later change would bring back a component at the root of the tree that wakes an element whose watch found no provider, though the wake can give it nothing.

## Context and Problem Statement

`genesis_tree` had a scope near the root of the tree, with a registry of the
elements whose `watch` had found nothing. It existed so that such an element
was woken when a provider of that type mounted.

The wake reached nobody it could help. A lookup goes up through the
ancestors, so a provider that mounts beside a watcher is never found, and the
woken watcher read nothing again. An element that a `GlobalKey` moves beneath
a provider reads again by itself
(genesis#element-takes-flutters-inactive-lifecycle). In every other case in
which a provider comes to stand above a place, the watcher there is mounted
again and reads on its first build.

The owner ruled on this in question 7 of bead genesis-mcx (Nico Spencer,
2026-12-26): "👍". The ruling is that `ProviderScope` and
`AvailabilityRegistry` are removed. Bead genesis-4xu built it.

## Decision Outcome

**D1. `ProviderScope` and `AvailabilityRegistry` are removed, and nothing
takes their place.** An application mounts no scope at its root.

**D2. A `watch` that finds no provider does the lookup of the spine and
nothing else.** The answer to the miss follows the type argument, as before,
in every build mode. Nothing is kept of the miss outside the element that
missed.

**D3. A provider tells nobody that it arrived or left.** The elements beneath
it learn of it because they are built or moved there.

**D4. This removal is the first change of the provider design to be built.**
No later change of that design then has to keep the announcements alive.

### What it amends

* genesis#watch-nullability-follows-the-type-argument: its sentence that keeps
  the registry's watch by type ends. Its D1 and D2 stand.
* genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary
  D5: the provider registry goes. The notifier provider still delivers through
  the binding.

### What falsifies it

A watcher that stays mounted, is not moved, and yet could read a provider
that arrived later.

### Consequences

* Good, because a tree without a scope is a correct tree, and a miss behaves
  the same in debug and in release.
* Good, because a provider's element keeps no second record of its
  dependents.
* Bad, because an application that mounts the scope has to remove it when it
  takes this version.

### Confirmation

`packages/tree/test/provider_test.dart` pins D2 and D3.
