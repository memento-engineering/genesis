---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-provider-is-one-inherited-element-on-a-public-base"
  surfaces:
    - "packages/tree/lib/src/inherited_provider.dart"
    - "packages/tree/lib/src/provider.dart"
  obsoletes: []
  updates:
    - "a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal"
    - "state-notifier-is-the-reactive-primitive-of-genesis"
  obsoleted-by: null
  updated-by:
    - a-providers-value-outlives-what-was-moved-away-from-it
    - a-state-notifier-provider-is-two-providers-on-the-public-base
  bead: "genesis-4ib"
  legacy-id: null
---

# A provider is one inherited element on a public base whose state has protected hooks

Without this entry: A later change would split a provider into two elements again, put a callback constructor on the base, deliver a change of a value inside the call that made it, or dispose a value before the states that kept it.

## Context and Problem Statement

No provider could be written against the provider cluster of the tree package.
What its providers shared was private, and a provider was two elements with a
state between them. Its type argument was bounded, so it could not hold a
value that is absent.

The owner asked for a public base (Nico Spencer, 2026-12-24): “We should have
an InheritedProvider to allow custom providers although we can also composite
providers to achieve this. Customs are more effecient on the tree.”

He ruled on the design on 2026-12-26, on bead genesis-mcx:

* On the spelling of a provider whose value may be absent, which is a nullable
  type argument: “Sure i was just trying to convey nullable in that
  conversation.”
* On a base that is an abstract component with a public state class that has
  protected hooks, and with no callback constructor: “Sounds good.”
* On the whole design, which holds the rules below that no single ruling
  names: “approved”.

That a provider stays mounted with no value was ruled on the same day and is
recorded already: genesis#an-inherited-element-is-found-by-the-type-it-provides,
D2 for a lookup that finds one and D3 for what it hides. This entry builds on
it and does not record it again.

## Decision Outcome

**D1. A provider is one inherited element.** One element stands between the
parent of a provider and its child. It is found under the nullable spelling of
the type it provides.

**D2. A provider that may have no value is spelled with a nullable type
argument.** There is no second provider type and no flag for it.

**D3. The public base is a component with a state that has protected hooks.**
There is no callback constructor on the base. A custom provider extends the
component and the state, and never the element.

**D4. Null is absence.** A provider holds no value until its state sets one,
and again after the state clears it. Setting null is clearing. To those who
watch, a provider that holds none and one that holds null are the same, and
null is never given to a disposal.

**D5. The hooks run in one order.** At mount the state is initialised, then
told of its dependencies, then asked what to build, and then the child mounts.
In a later rebuild it is told of a new configuration first, then of changed
dependencies, and it is asked what to build every time. At unmount, after the
whole subtree, the state is disposed and then its value. A provider that a
global key moves keeps its state and its value.

**D6. A change made in the provider's own hooks takes effect at once.** Those
who watch are told before the child is reconciled. What decides is whether the
hooks of this provider are running, and not the phase of the whole owner.

**D7. A change made at any other time waits.** The call that makes it marks
nothing. It is delivered later as a rebuild of the provider, and until it is
taken the provider answers with the value last taken. A rebuild of the
provider that comes first takes the waiting change before it runs any hook,
also inside a running flush.

**D8. The later change wins.** Changes made before the delivery arrive as one,
with the last value. A change that asks for what is held already discards the
one that waits. A change made in a hook replaces the value the same rebuild
has just taken, and those who watch rebuild once.

**D9. A change is refused at disposal.** From the start of the state's
disposal on, setting or clearing the value throws in every build mode and
takes nothing.

**D10. The state decides who is told when one value replaces another.** An
identical value changes nothing. A value that arrives where none was held, and
one that is cleared, are always told. A value the state chose not to announce
is held all the same. A state that disposes its values announces every one,
because a dependent that is not told keeps a value that is about to be
disposed.

**D11. A value is disposed when nobody can hold it any more.** One that was
held and then replaced goes when the flush has ended, after the states that
flush dropped. One that waited and was superseded before a rebuild took it
goes at once. At unmount the value held goes first and one that still waits
goes after it, each once. A value that is held or waiting again when its
disposal is due is left alone. When a flush throws, the disposals it owes wait
for the next one that finishes.

**D12. The kind of a provider is fixed while it is mounted.** One that created
its value is never updated into one that adopts a value, or back. The attempt
throws in every build mode, also when the adopted value is null.

### Which calls were the agent's

The owner approved the design. The specification of this change added three
calls that the design does not name:

* An error that a state throws at unmount is reported to the owner of the
  tree, one report for each, and the other calls owed there still run.
* A hook that failed runs again on the retry, with the configuration the state
  saw last.
* A superseded value that is already owed a disposal at the end of the flush
  waits for it, because a state that the flush dropped may have kept it.

### What it amends

* genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal: its
  D5 now holds for every provider through the base, also for a value that
  still waits at unmount.
* genesis#state-notifier-is-the-reactive-primitive-of-genesis: the base brings
  the delivery of its D5 to every provider, with one difference. D5 says that
  a change reaches the tree after the running flush and never inside it. A
  rebuild of a provider on the base takes a waiting change first, so the
  change may reach the dependents earlier than its delivery, and inside a
  running flush. The reason is that the element that is building is then the
  provider, and it marks only elements beneath it, which
  genesis#mid-flush-dirty-must-target-a-descendant allows. The call that makes
  the change still marks nothing. The provider of a state notifier keeps its
  own delivery, and D5 as written, until a later change moves it onto the
  base. The difference applies to it from then on.

### Relation to other entries

* genesis#watch-nullability-follows-the-type-argument stands. The verbs do not
  change, and the proxy providers keep their gating.
* genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico stands.
  The base is in the composition layer, and the element base gains nothing.
* genesis#an-error-at-unmount-is-reported-and-every-unmount-still-runs stands.
  The first of the agent's calls applies it to each call owed to one state.

### What falsifies it

A provider that takes two elements, a callback constructor on the base, a
change that marks the tree inside the call that made it from outside the
hooks, or a value that is disposed while a state that kept it is still to be
disposed.

### Consequences

* Good, because a provider can be written outside the package, at the cost of
  one element.
* Good, because a provider can lose its value and keep its subtree.
* Bad, because a change made outside the hooks is not visible to the caller
  until it is delivered.
* Neutral, because the proxy providers keep a private base of their own until
  a later change moves them.

### Confirmation

`packages/tree/test/inherited_provider_test.dart` pins D3 to D11 and the
agent's calls. `packages/tree/test/provider_test.dart` pins D1 and D12, and
`packages/tree/test/watch_nullability_test.dart` pins D2.
