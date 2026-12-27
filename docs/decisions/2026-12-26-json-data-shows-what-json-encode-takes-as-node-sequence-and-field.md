---
status: accepted
date: 2026-12-26
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "json-data-shows-what-json-encode-takes-as-node-sequence-and-field"
  surfaces:
    - "packages/tree/lib/data.dart"
    - "packages/tree/lib/src/json_data.dart"
  obsoletes: []
  updates:
    - "the-data-renderer-ships-in-genesis-tree-with-sequence"
  obsoleted-by: null
  updated-by:
    - json-data-builds-its-whole-tree-from-one-element
  bead: "genesis-26p"
  legacy-id: null
---

# JsonData shows what jsonEncode takes as Node, Sequence and Field

Without this entry: A later change would widen Field to hold structures, show an enum's name over its toJson, follow a toJson that returns another, or key a map entry so that it answers to a wire id.

## Context and Problem Statement

A `Field` holds a scalar and refuses anything else
(genesis#render-tree-and-binding-build-calls-made-without-the-owner D9). A
program that holds a decoded JSON structure, or an object with a `toJson`
method, had to write its own walk that turned maps into `Node`, lists into
`Sequence` and the rest into `Field`. lenny, the first consumer, puts whole
JSON structures inside one field of `genesis_perception`, which is to be
retired.

The owner ruled on the design in bead genesis-26p (Nico Spencer, 2026-12-25
and 2026-12-26). The data `Field` stays a scalar, and a component expands
such a value. On an enum with a `toJson`: "yes, match jsonEncode for the enum
with toJson". On a `toJson` that returns another object with one: "match
jsonEncode for the nested toJson too".

This amends D2 of
genesis#the-data-renderer-ships-in-genesis-tree-with-sequence: the vocabulary
gains `JsonData`.

## Decision Outcome

**D1. `JsonData(name, value)` shows a value as `Node`, `Sequence` and
`Field`.** It is exported by `package:genesis_tree/data.dart`. It is a
stateless component that composes the other three. It has no render object of
its own, and it does not widen what a `Field` holds. It is not called `Json`,
which would clash with the `typedef Json = Map<String, dynamic>` that many
programs declare.

**D2. It takes what `jsonEncode` takes, but for three rare forms of `toJson`,
and an enum that declares no `toJson` besides.** Null, a bool, a
number and a string are a `Field`, and so is an enum that declares no
`toJson`. A map whose keys are all strings is a `Node`, and a list is a
`Sequence` of data named `item`. Any other object, an enum included, is shown
by what its `toJson` returns. Everything else is refused with an
`ArgumentError` that names the type and the name it was given under.

**D3. `toJson` is called once for a value, in every build.** What it returns
has to be a scalar, an enum that declares no `toJson`, a map or a list; an
object with a `toJson` of its own is refused there. The items of a returned
map or list are values in their own right. An error that `toJson` throws is
not changed.

**D4. A value that contains itself is refused with an `ArgumentError`.** A
value that stands at two places, neither inside the other, is not.

**D5. A map's entries are matched by name and a list's items by position.** A
list whose items have an identity is written as a `Sequence` of components
with keys, or as a `Node` whose children are named by id.

**D6. An entry's key is of a private type.** An entry named like a wire id
must not answer to it
(genesis#a38-domain-authoring-rule-a-component-s-build-must-not-key-a,
genesis#a33-render-scope-wrapper-must-not-shadow-the-child-s-key-one).

### Which calls were the agent's

The owner ruled D1, D2, D3, D5 and that a value containing itself is refused.
These calls were left open, and an agent made them in the build bead
genesis-did or in its build:

* The private key type of D6. The design said "keyed by the entry's key".
* A `toJson` is read as a method first and called second, so that a
  `NoSuchMethodError` thrown inside it is not taken for a missing method.
* A `toJson` that needs an argument counts as none. An object with one is
  refused, and an enum with one is shown by its name.
* Three forms of `toJson` that `jsonEncode` calls count as none too, because
  reading them does not give an `Object? Function()`: a generic `toJson<T>()`,
  a getter that returns an object with a `call` method, and one that only
  `noSuchMethod` answers.
* An error does not carry the value, which may be a whole document.
* `JsonData` compares nothing and defines no equality, so a map changed in
  place is read again when the component above builds a new `JsonData`.

### Consequences

* Good, because a program shows a decoded value without a walk of its own.
* Good, because a value that both take is written as `jsonEncode` writes it.
* Bad, because an item inserted at the front of a list reads as a change to
  every item after it.
* Bad, because a `toJson` whose map or list holds a new object with a `toJson`
  in every call has no end and is not guarded against, as in `jsonEncode`.

### Confirmation

`packages/tree/test/json_data_test.dart` and
`packages/tree/test/render_layering_test.dart`.
