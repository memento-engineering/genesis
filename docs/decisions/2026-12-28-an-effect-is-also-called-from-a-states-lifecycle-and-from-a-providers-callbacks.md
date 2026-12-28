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
  slug: "an-effect-is-also-called-from-a-states-lifecycle-and-from-a-providers-callbacks"
  surfaces:
    - "packages/lint/lib/src/rules/effects_only_in_leaves.dart"
    - "packages/lint/README.md"
  obsoletes: []
  updates:
    - "tree-shape-lint-rules-scope-and-marker-annotations"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-lmj"
  legacy-id: null
---

# An effect is also called from a State's lifecycle and from a provider's callbacks, and the leaf stays a site

Without this entry: A later change would narrow effects_only_in_leaves back to the leaf, add a mark for a service class, or let a lifecycle reach a build.

## Context and Problem Statement

`effects_only_in_leaves` accepts a call of an `@effect` member from two kinds
of site: an `@effect` declaration, and the `startOrAdopt`, `update` and
`dispose` of an `@effectLeaf` class with the members they reach
(genesis#tree-shape-lint-rules-scope-and-marker-annotations). It was written
when an effect belonged to a leaf whose Element owns the artifact.

A consumer now also owns a live thing in a service that a provider holds.
Two kinds of code then call an `@effect` member from outside a leaf, and the
rule reports both:

* a component that calls a service in the lifecycle of its `State`, as
  `genesis_tree` tells a component to do with a handle it took with `watch`
  and kept (genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal);
* the callback a provider is given to create, update or dispose what it
  holds.

A notifier that mixes in the locator and acts in its own marked members is
not reported, because an `@effect` declaration may call other effects
(genesis#a-notifier-reaches-its-dependencies-through-the-locator).

Asked on 2026-12-28 in a question dialog what the rule should accept, the
owner chose “Add sites, keep leaves (Recommended)” (Nico Spencer). Bead
genesis-lmj builds it.

## Considered Options

* Accept the lifecycle of a `State` and the callbacks of a provider, and keep
  accepting the leaf.
* The same sites, with a mark for a service class, so that only a marked
  class holds a timer or a subscription. Not chosen: one more annotation to
  define and to apply to every service.
* Retire the rule. Not chosen: nothing would then say that an effect is
  reached only from a lifecycle.

## Decision Outcome

**D1. The lifecycle of a `State` is a sanctioned site.** The rule accepts a
call of an `@effect` member from the `initState`, `didChangeDependencies` and
`dispose` of a `genesis_tree` `State`, and from the members those reach. The
reach is the one the rule already walks for a leaf.

**D2. A callback that a provider is given for the life of what it holds is a
sanctioned site.** The rule accepts the call inside a function written in
place as the `create`, `update` or `dispose` argument of a provider that
`genesis_tree` declares.

**D3. The leaf stays a sanctioned site.** An `@effectLeaf` class keeps its
three methods and what they reach.

**D4. An acting member is marked by itself.** A service gets no mark of its
own: each of its members that acts is `@effect`, and an `@effect`
declaration may call other effects, as before.

**D5. A build stays outside every site.** No lifecycle reaches a build, and
`no_effects_in_build` is unchanged.

### What it amends

* genesis#tree-shape-lint-rules-scope-and-marker-annotations: the boundary of
  `effects_only_in_leaves` names the leaf's three methods as the only site
  inside a class. D1 and D2 add two. The rest of that boundary stands: a
  constructor, a field initializer and an unreached member are rejected, and
  a base class in another file is not followed.

### Calls made without the owner

The agent that recorded the ruling made three calls. A provider is known by
the package and the type that declare it, as a read is
(genesis#the-lint-knows-the-locator-provider-of-and-a-provider-state D4). A
callback given by name and not written in place is not followed, because the
rule cannot see where else it is called; it is accepted when it is itself
`@effect`. The rule keeps its name, and its message names the sites of D1 to
D3.

### What falsifies it

A warning on an `@effect` call in the `initState`, `didChangeDependencies` or
`dispose` of a `State`, or in a function written in place as a provider's
`create`, `update` or `dispose`; or no warning on one in a build, in a
constructor, in a field initializer, or in a member of a `State` that none of
its three methods reaches.

### Consequences

* Good, because a component that acts in its `State`'s lifecycle and a
  provider that creates and disposes a service analyze clean with no ignore.
* Good, because a consumer that still declares leaves changes nothing.
* Bad, because the rule's name no longer says where an effect may run.
* Bad, because a `State` may now start an artifact that nothing ends: the
  rule checks where an effect is called from, and not that a `dispose`
  answers an `initState`.
