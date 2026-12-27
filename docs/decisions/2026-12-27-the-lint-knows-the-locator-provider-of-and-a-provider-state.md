---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-lint-knows-the-locator-provider-of-and-a-provider-state"
  surfaces:
    - "packages/lint/lib/src/tree_types.dart"
    - "packages/lint/README.md"
  obsoletes: []
  updates:
    - "a-value-from-read-is-not-stored"
    - "tree-shape-lint-rules-scope-and-marker-annotations"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-uj9"
  legacy-id: null
---

# The lint knows a notifier's read, a lookup that does not listen, and the build of a provider state

Without this entry: A later change would let a notifier store what it read without a warning, treat the static lookup as something other than a read, or let one rule that looks into the body of a build have a narrower idea of a build than another.

## Context and Problem Statement

Two rules judge a read that registers nothing: one reports a result that is
stored, and one reports the read inside a build. They knew one spelling of
that read. The provider cluster has since gained two more, and a provider
whose state has a build method of its own.

The owner approved the design of the provider cluster, which names this
change of the lint (Nico Spencer, 2026-12-26, on bead genesis-mcx):
“approved”. Bead genesis-uj9 built it.

## Decision Outcome

**D1. A notifier's read through its locator is a provider read.** The lint
judges it as it judges a read through the context. The package that declares
the locator is not the tree's, but the tree drives it, and a handle stored
from it goes stale in the same way.

**D2. The static lookup that is told not to listen is a provider read.** It
counts only where the call says so with a literal. A flag whose value the
rule cannot see is left alone, because a rule that cannot tell stays silent.

**D3. The method in which a provider's state describes its child is a
build.** This holds for every rule that looks into the body of a build, also
for one written later, and those rules share one definition of a build. A
rule that judges something else, and only has to know which member is a
build, is not bound by this and keeps its own test.

**D4. A read is known by the package and the type that declare it.** A
member of the same name declared anywhere else is no provider read.

### What it amends

* genesis#a-value-from-read-is-not-stored: its Confirmation counts a report
  on a `read` declared outside `genesis_tree` as falsifying. A report on the
  `read` of the locator no longer is. One on any other such `read` still is.
* genesis#tree-shape-lint-rules-scope-and-marker-annotations: its first rule
  boundary names the component and the state as the owners of a build. The
  state of a provider is a third, for the rules that look into the body of a
  build: `no_effects_in_build` and `watch_not_read_in_build` today. The rest
  of that entry stands, with what it says of `effects_only_in_leaves`, which
  knows a build by the name of the method.

### Calls made without the owner

The agent that specified the change made three calls. A notifier that
declares its own `read` in place of the locator's is not judged, by D4. A
locator read inside a build is reported there too, because both rules share
one definition of a read. The advice given with a stored read names the
notifier's update, because a notifier has no other place to watch.

### What falsifies it

A stored locator read or a stored lookup that says it does not listen, each
outside a test directory and not in a null-aware assignment, that draws no
warning; a warning on a lookup that listens; or a rule that looks into the
body of a build and skips the build method of a provider's state.

### Consequences

* Good, because a handle frozen in a notifier is reported where it is stored.
* Bad, because a null-aware assignment from a locator read is reported by
  neither rule: the rule for caches looks for a context, and there is none.

### Confirmation

`packages/lint/test/no_stored_read_test.dart` pins D1, D2 and D4,
`packages/lint/test/watch_not_read_in_build_test.dart` pins D1 to D4, and
`packages/lint/test/no_effects_in_build_test.dart` pins D3.
