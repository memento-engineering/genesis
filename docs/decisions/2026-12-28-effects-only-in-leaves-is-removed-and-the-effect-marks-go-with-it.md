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
  slug: "effects-only-in-leaves-is-removed-and-the-effect-marks-go-with-it"
  surfaces:
    - "packages/lint/lib/src/rules/**"
    - "packages/lint/lib/main.dart"
    - "packages/lint/README.md"
    - "packages/foundation/lib/src/annotations.dart"
    - "packages/foundation/README.md"
  obsoletes: []
  updates:
    - "tree-shape-lint-rules-scope-and-marker-annotations"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-lmj"
  legacy-id: null
---

# effects_only_in_leaves is removed, and the effect and effectLeaf marks go with it

Without this entry: A later change would add effects_only_in_leaves back, or write a rule that reads a mark saying a member is an effect.

## Context and Problem Statement

`genesis_lint` has a rule, `effects_only_in_leaves`. It accepts a call of an
`@effect` member only from another `@effect` declaration, or from the
`startOrAdopt`, `update` and `dispose` of an `@effectLeaf` class and the
members they reach
(genesis#tree-shape-lint-rules-scope-and-marker-annotations). It holds a
consumer to a model in which a leaf's Element owns each live artifact. It is
the only rule that reads either mark.

That is not the model `genesis_tree` gives. A component acts in the lifecycle
of its `State`, with a handle it took with `watch` and kept
(genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal). A
provider creates and disposes what it holds. A notifier reaches its
dependencies through the locator
(genesis#a-notifier-reaches-its-dependencies-through-the-locator). The rule
reports the first two. The consumer the rule was written for has withdrawn
the leaf model, and moves each live thing to a service that a provider holds.

The marks cost that consumer 1045 `@effect` annotations in 102 files, and
tests that list each marked member. `genesis` marks nothing in its own
packages.

The owner ruled on 2026-12-28, in question dialogs (Nico Spencer):

* Asked what the rule should accept, he chose “Add sites, keep leaves
  (Recommended)”.
* Later that day he asked whether the rule was being retired, “since that's
  not how genesis works and was a fundamental flaw”. Asked what should become
  of the rule, he chose “Retire it now (Recommended)”.
* That question said that `no_effects_in_build` already reports a call of an
  `@effect` member in a build. It does not, and he was told so. He asked:
  “shouldn't we be removing those annotations? why do we need them?”
* Asked what should happen to the annotations, and told what is lost, he
  chose “Remove both annotations (Recommended)”.

Bead genesis-lmj removes the rule.

## Considered Options

* Remove the rule and both marks.
* Remove the rule and `@effectLeaf`, and have `no_effects_in_build` report a
  call of an `@effect` member in a build. Not chosen: the consumer keeps
  every mark and its lists, and a member nobody marked is a gap nothing
  shows.
* Keep the rule, with the lifecycle of a `State` and the callbacks of a
  provider added and the leaf kept. Chosen first and withdrawn the same day:
  it keeps a lint for a model the tree does not have.

## Decision Outcome

**D1. `effects_only_in_leaves` is removed.** `genesis_lint` no longer declares
or registers the rule. Its tests and its README section go with it.

**D2. No rule reads a mark that says a member is an effect.**
`no_effects_in_build` is unchanged. It reports what the types and the syntax
show: a call that returns a `Future` or a `FutureOr`, a `Timer`,
`scheduleMicrotask`, `Stream.listen`, `setState`, an `await`, and a write that
outlives the build.

**D3. `@effect` and `@effectLeaf` are removed from `genesis_foundation` once
no consumer uses them.** Until then the foundation keeps declaring both, so
that a consumer that still marks a member compiles.

### What it amends

* genesis#tree-shape-lint-rules-scope-and-marker-annotations: of its six
  rules, five stand. The boundary it gives `effects_only_in_leaves` is
  withdrawn. Of its three markers, `deriveOnly` stands, with where it lives
  and how a rule matches it; `effect` and `effectLeaf` are withdrawn.

### Calls made without the owner

The agent that recorded the ruling made one call. Neither mark is deprecated
while it waits to be removed: a deprecation is reported in a consumer's
analysis, and the consumer removes its marks by its own plan.

### Consequences

* Good, because a component that acts in its `State`'s lifecycle and a
  provider that creates and disposes a service analyze clean, with no ignore
  and no new site to teach a rule.
* Good, because the lint no longer states a model the tree does not have, and
  a consumer marks nothing.
* Bad, because no lint reports an effect that the types do not show when it
  is called in a build: a synchronous call that starts or stops something.
  Review and tests hold that.
* Bad, because nothing reports an effect called from a constructor, a field
  initializer or a plain method.
* Neutral, because a consumer whose own tests expect the rule's reports drops
  those expectations when it takes the release.
