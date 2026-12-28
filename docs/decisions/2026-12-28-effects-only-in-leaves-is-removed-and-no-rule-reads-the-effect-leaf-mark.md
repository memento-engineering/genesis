---
status: accepted
date: 2026-12-28
decision-makers:
  - "Nico Spencer"
consulted:
  - "Claude (grid-foundation session)"
informed: []
register:
  spec: 1
  slug: "effects-only-in-leaves-is-removed-and-no-rule-reads-the-effect-leaf-mark"
  surfaces:
    - "packages/lint/lib/src/rules/**"
    - "packages/lint/lib/main.dart"
    - "packages/lint/README.md"
    - "packages/foundation/lib/src/annotations.dart"
  obsoletes: []
  updates:
    - "tree-shape-lint-rules-scope-and-marker-annotations"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-lmj"
  legacy-id: null
---

# effects_only_in_leaves is removed, and no rule reads the effectLeaf mark

Without this entry: A later change would add effects_only_in_leaves back, or write a new rule that reads the @effectLeaf mark.

## Context and Problem Statement

`genesis_lint` has a rule, `effects_only_in_leaves`. It accepts a call of an
`@effect` member only from another `@effect` declaration, or from the
`startOrAdopt`, `update` and `dispose` of an `@effectLeaf` class and the
members they reach
(genesis#tree-shape-lint-rules-scope-and-marker-annotations). It holds a
consumer to a model in which a leaf's Element owns each live artifact.

That is not the model `genesis_tree` gives. A component acts in the lifecycle
of its `State`, with a handle it took with `watch` and kept
(genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal). A
provider creates and disposes what it holds. A notifier reaches its
dependencies through the locator
(genesis#a-notifier-reaches-its-dependencies-through-the-locator). The rule
reports the first two. The consumer the rule was written for has withdrawn
the leaf model, and moves each live thing to a service that a provider holds.

On 2026-12-28 the owner was asked in a question dialog what the rule should
accept, and chose “Add sites, keep leaves (Recommended)”. Later that day he
asked whether the rule was being retired, “since that's not how genesis works
and was a fundamental flaw”. Asked again what should become of the rule, he
chose “Retire it now (Recommended)” (Nico Spencer). Bead genesis-lmj builds
it.

## Considered Options

* Remove the rule now.
* Remove it when the last consumer leaf is gone, and until then also accept
  the lifecycle of a `State` and the callbacks of a provider. Not chosen: the
  two sites would be built only to be deleted.
* Keep the rule, with those two sites added and the leaf kept. Chosen first
  and withdrawn the same day: it keeps a lint for a model the tree does not
  have.

## Decision Outcome

**D1. `effects_only_in_leaves` is removed.** `genesis_lint` no longer declares
or registers the rule. Its tests and its README section go with it.

**D2. A build's purity is held by `no_effects_in_build`.** That rule is
unchanged. It reports a call of an `@effect` member in a build, and `@effect`
stays the mark it reads.

**D3. No rule reads `@effectLeaf`, and the mark is removed once no consumer
uses it.** Until then `genesis_foundation` keeps declaring it, so that a
consumer that still marks a class compiles.

### What it amends

* genesis#tree-shape-lint-rules-scope-and-marker-annotations: of its six
  rules, five stand. The boundary it gives `effects_only_in_leaves` is
  withdrawn, and `effectLeaf` is no longer a marker a rule reads. `deriveOnly`
  and `effect` stand, and so does where the markers live.

### Calls made without the owner

The agent that recorded the ruling made one call. `@effectLeaf` is not
deprecated while it waits to be removed: a deprecation is reported in a
consumer's analysis, and the consumer's leaves are removed by its own plan.

### Consequences

* Good, because a component that acts in its `State`'s lifecycle and a
  provider that creates and disposes a service analyze clean, with no ignore
  and no new site to teach a rule.
* Good, because the lint no longer states a model the tree does not have.
* Bad, because nothing reports an effect called from a constructor, a field
  initializer or a plain method outside a build.
* Bad, because a consumer that still declares leaves loses the check on them
  until they are gone.
* Neutral, because a consumer whose own tests expect the rule's reports drops
  those expectations when it takes the release.
