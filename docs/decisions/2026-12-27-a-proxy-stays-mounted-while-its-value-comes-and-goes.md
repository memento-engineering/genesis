---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-proxy-stays-mounted-while-its-value-comes-and-goes"
  surfaces:
    - "packages/tree/lib/src/proxy_provider.dart"
    - "packages/tree/lib/src/inherited_provider.dart"
  obsoletes: []
  updates:
    - "watch-nullability-follows-the-type-argument"
    - "a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal"
  obsoleted-by: null
  updated-by:
    - a-providers-value-outlives-what-was-moved-away-from-it
  bead: "genesis-edx"
  legacy-id: null
---

# A proxy provider stays mounted while its value comes and goes

Without this entry: A later change would unmount a proxy together with its value again, give Provider an update, or dispose a value that went absent before the states that kept it.

## Context and Problem Statement

A proxy provider derives its value from what other providers hold. While an
input it needs was absent it left its place in the tree bare, so everything
beneath it was unmounted and mounted again each time the value came or went.
There was also no provider with an update and no declared input, which is what
a service needs that exists only while a configuration allows it.

The owner asked for providers whose value may be absent (Nico Spencer,
2026-12-24): “They can be nullable and the concept of "service availablility"
should be honored meaning graceful fallbacks for unavailable services.”

He ruled on the design on 2026-12-26, on bead genesis-mcx:

* On question 6, which provider carries an update when it has no input, he
  chose the option “ProxyProvider0 (Recommended)”. The other provider keeps
  its creation and its disposal.
* On question 8, when a value that goes absent is disposed, he chose the
  option “End of that flush (Recommended)”.
* On the whole design: “approved”. The rules for the creation, D7 and D8
  below, rest on this approval, because no single ruling names them.

## Decision Outcome

**D1. A proxy stands on the public provider base.** It is one element, and it
stays mounted while its value comes and goes. What is beneath it stays too.

**D2. The provider with an update and no input is `ProxyProvider0`.**
`Provider` keeps its creation and its disposal and gets no update.

**D3. A value that goes absent is disposed when that flush ends.** It goes
after the states that the flush dropped, like a value that was replaced. A
value that is provided again before then stays.

**D4. An update runs once in a rebuild that owes one, and in no other.** It is
owed at mount, after a watched value or the configuration changed, and after a
move by a global key of a proxy that had watched something. The inputs are not
compared to skip it. One that threw is still owed.

**D5. A required input gates the update, and an optional one does not.** While
a required input is absent the update is not called and the proxy holds no
value. An optional input that is absent is passed as null. An update that
returns null leaves the proxy with no value.

**D6. Every value that takes the place of another is announced.** The old one
is about to be disposed, so whoever kept it has to be told, also when the two
are equal. An identical one changes nothing.

**D7. What the creation made is given to the first update and is not provided
itself.** When that update returns something else, it is disposed at once.
When the proxy ends before any update took it, it is disposed then.

**D8. The creation runs again exactly when a held value was lost with a
required input.** It runs once the input is back, and it may not bind to a
provider the second time either. So where there is a creation, an update
receives nothing only after the creation or the update itself returned
nothing.

**D9. The helper that runs the second creation in its lifecycle phase stays
inside the package.** The public base offers no member for it, because a
member would let every custom provider enter a phase.

### Which calls were the agent's

The specification of this change added calls that the design does not name:

* The second creation is the one of the configuration the proxy has then,
  because one from an old configuration would read old data. The disposal is
  the one of the configuration it was mounted with.
* A second created value whose update threw is kept for the retry. The
  creation does not run a third time for it.
* A second creation may return the very value that was lost, before that value
  is disposed. Then D3 goes before D7: when the update returns something else,
  the value is disposed once, when the flush ends, because a state may have
  kept it.

### What it amends

* genesis#watch-nullability-follows-the-type-argument: under its D3 a proxy
  that lacked a required input left its place bare. It now stays mounted and
  holds no value. Which inputs are required does not change.
* genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal: its
  D5 names a value that was replaced. It now holds for a value that goes
  absent too.

### Relation to other entries

* genesis#a-provider-is-one-inherited-element-on-a-public-base stands. The
  proxies are built on its base and add nothing to it.
* genesis#a-failed-build-leaves-no-element-unheld-and-is-finished stands. An
  update or a creation that throws fails that build, and what the tree then
  does is not changed.
* genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico stands.
  The element base gains nothing.
* genesis#lifecycle-phase-guard-is-public-tree-api stands. The guard stays
  public for other element kinds, drivers and test doubles, and the helper
  goes through it. D9 is about the helper and limits no use of the guard.

### What falsifies it

A proxy that remounts its subtree when its value comes or goes, a value that
is disposed while a state that kept it is still to be disposed, or an update
that receives nothing after a lost input although there is a creation that
made something.

### Consequences

* Good, because a service can come and go while the work beneath its provider
  stays mounted.
* Bad, because the old and the new value are both alive for a moment when an
  input is lost and found again in one flush.

### Confirmation

`packages/tree/test/proxy_provider_test.dart` pins D1 to D8, and
`packages/tree/test/provider_lifecycle_regression_test.dart` pins D3 for an
input that is lost and found again in one flush.
`packages/tree/test/inherited_provider_test.dart` pins D9.
