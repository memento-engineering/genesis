---
status: accepted
date: 2026-12-25
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: a-value-from-read-is-not-stored
  surfaces:
    - "packages/lint/lib/src/rules/no_stored_read.dart"
    - "packages/lint/README.md"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by:
    - the-lint-knows-the-locator-provider-of-and-a-provider-state
  bead: genesis-0vd
  legacy-id: null
---

# A value from read is not stored

## Context and Problem Statement

Nico Spencer ruled on 2026-12-24 that a handle taken from the context and
kept is watched, so that it is replaced when its provider changes, and that
`read` is for a call made now, whose result is not kept. No lint rule
reported the other way of writing it. This entry records how the lint rule
enforces the ruling: what it counts as stored, how it meets the neighbouring
rules, and where it stays silent.

## Decision Outcome

**D1.** Storing the result of a provider read where it outlives the function
is a fault of its own, reported at warning severity by its own rule. The rule
for a null-aware cache is not widened, because its contract covers any value
taken through a context. Every null-aware assignment is left to that rule, and
this one stays silent there, even where that rule does not see the read.

**D2.** What counts as stored is the line the package already draws between a
durable and a local write. An initializer of a field or a top-level variable
stores as an assignment does, in a constructor's initializer list too.

**D3.** A read stored during a build is reported as stored and also as a read
in a build. The two reports name different faults, and neither rule looks for
the other.

**D4.** The rule follows no value through a local variable, so a handle that
reaches a field that way is not reported. It judges only the value stored
directly, seen through parentheses, a cast or a null assertion.

**D5.** The rule is a tree-shape rule and is silent in test directories as
they are. The reach of the callback-chain rule into test code is untouched.

### Consequences

* Good, because a handle frozen at its first provider is reported where it is
  stored.
* Bad, because a handle stored through a local, a cascade, a conditional or
  another snapshot lookup is missed.
* Bad, because a null-aware assignment from a read with no written receiver,
  inside an extension on the context, is reported by neither rule.

### Confirmation

This entry is falsified by any of: a report on a watched value, on a local,
or on a `read` declared outside `genesis_tree`; a stored provider read that
D2 covers, that is not a null-aware assignment, and that draws no warning
outside a test directory.
