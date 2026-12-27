---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "value-constructors-of-the-provider-cluster-take-value-by-name"
  surfaces:
    - "packages/tree/lib/src/provider.dart"
    - "packages/tree/lib/src/state_notifier_provider.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-1hr"
  legacy-id: null
---

# The value constructors of the provider cluster take their value by name

Without this entry: A later change would give a provider a positional value again, and a reader who knows Flutter's provider would write a call that does not compile.

## Context and Problem Statement

A provider that adopts a value took it as a positional argument. The packages
`provider` and `flutter_state_notifier`, which the provider cluster is modelled
on, take it by name.

D4 of genesis#state-notifier-is-the-reactive-primitive-of-genesis rules that
the reactive API aligns with those packages. It did not say whether that
reaches the shape of an argument.

The owner ruled on this in question 2 of bead genesis-mcx (Nico Spencer,
2026-12-26), by choosing this option:

> MultiProvider, by name (Recommended)

This entry records the part of that option about the value. Bead genesis-1hr
built it.

## Decision Outcome

**D1. A provider that adopts a value takes it by name.** The parameter is
called `value` and is required, as in the two packages it follows. This holds
for `Provider` and `StateNotifierProvider`.

**D2. No positional form is kept beside it.** A caller that passes the value by
position fails to compile, so the change is breaking and nothing is aliased.

**D3. `LifecycleProvider` is outside this ruling.** It keeps its positional
value, because the approved design removes the class instead of changing it.

### Relation to other entries

This entry applies D4 of
genesis#state-notifier-is-the-reactive-primitive-of-genesis and amends no
entry. What a lookup returns, as
genesis#watch-nullability-follows-the-type-argument rules it, is untouched.

### What falsifies it

`Provider` or `StateNotifierProvider` taking an adopted value by position.

### Consequences

* Good, because a call written from knowledge of Flutter's packages is right
  here too.
* Bad, because every consumer has to change every call that adopts a value.
