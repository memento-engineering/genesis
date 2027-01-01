---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal"
  surfaces:
    - "{packages/tree/lib/src/provider.dart,packages/tree/lib/src/inherited_provider.dart,packages/tree/lib/src/proxy_provider.dart}"
    - "packages/tree/lib/src/stateful.dart"
    - "packages/tree/lib/src/element.dart"
    - "packages/tree/lib/src/build_context.dart"
    - "packages/tree/lib/src/tree_lifecycle_phase.dart"
  obsoletes: []
  updates:
    - "lifecycle-phase-guard-is-public-tree-api"
    - "release-mode-tree-invariants-throw-in-release"
  obsoleted-by: null
  updated-by:
    - a-provider-is-one-inherited-element-on-a-public-base
    - a-providers-value-outlives-what-was-moved-away-from-it
    - a-proxy-stays-mounted-while-its-value-comes-and-goes
  bead: "genesis-ztf"
  legacy-id: null
---

# A handle kept from the context is watched, and nothing is looked up at disposal

Without this entry: A later change would read the context from State.dispose again, store the result of read, or dispose a provider's value before the states that kept it; or it would make the refusal owner-wide and stop a live element from reading while another is disposed.

## Context and Problem Statement

A `State` often has to call something when it is disposed: leave a listener,
end a process, release a lease. `genesis_tree` endorsed finding that thing at
disposal with a context read, and disposed a provider's value only after its
subtree so that such a read saw a live value. Under
genesis#element-takes-flutters-inactive-lifecycle an element that is disposed
has already left the tree, and one that moved has other ancestors than it had
when it started the work it now has to end.

Nico Spencer ruled on 2026-12-24, in the design session of bead genesis-l71:
"it's appropriate for a listener to cache it's handle to the producer so that
it can be called during it's disposal", "if it is cached from context, it
should be watched", and "the pattern you described is the only correct
solution under this architecture". He asked that it be recorded "as like a
principle pattern in genesis as it is in flutter". Bead genesis-ztf builds it.

## Decision Outcome

**D1. A handle that is kept is watched.** A `State` that keeps something it
found through the context takes it with `watch` in `didChangeDependencies`,
and replaces what it stored when that runs again.

**D2. Disposal calls the stored handle.** `dispose` looks nothing up. It
calls the handle the state stored.

**D3. `read` is for a call made now.** Its result is used and not stored.

**D4. An element that has left the tree looks nothing up.** `watch`, `read`
and both inherited-value lookups throw a `StateError` on an inactive element,
in every build mode, and the element whose `State.dispose` runs is one. This
amends genesis#lifecycle-phase-guard-is-public-tree-api, under which
registering a dependency from `dispose` was a debug assertion and a
dependency-free read from `dispose` was allowed, and it adds a guard to those
of genesis#release-mode-tree-invariants-throw-in-release. An element that is
still in the tree may read while another element's state is disposed.

**D5. A provider's value outlives the states that kept it.** A value a
provider owns is disposed after its subtree is unmounted. A value a provider
replaced is disposed when the flush that replaced it ends, after the states
that flush dropped. A state can therefore call the handle it kept from
`didChangeDependencies`, when the handle is replaced, and from `dispose`.

### Consequences

* Good, because a state ends the work on the producer it started it on, even
  after a move put another producer above it.
* Good, because the mistake fails loudly in release instead of reading a
  neighbour's value or null.
* Bad, because code that read at disposal breaks and must keep a handle.

### Confirmation

`packages/tree/test/tree_lifecycle_phase_test.dart` pins D4, and
`packages/tree/test/release_invariants_test.dart` pins it with assertions off.
