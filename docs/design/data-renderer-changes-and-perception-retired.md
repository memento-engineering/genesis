# The data renderer reports what changed, and `genesis_perception` is retired

**Status:** every point is ruled by the owner, the last on 2026-12-26 (sections 1 and 13). Nothing is open.
**Bead:** genesis-26p, the design. The build beads are genesis-9ld, genesis-6ex, genesis-wwe,
genesis-ibf, genesis-did and genesis-ubx (section 15).
**Date:** 2026-12-25, changed on 2026-12-26.
**Author:** drafted by an AI with Nico Spencer in the design session of 2026-12-25. His rulings
from that session are listed in section 1. Section 2 lists where this design departs from what
was said in the session, and section 13 his answers to those departures.
**Read against:** the branch `feature/render-tree` at `bd18197`, and the lenny repository at its
commit `1640973`.
**Replaces:** in `docs/design/render-tree-and-global-keys.md` on the branch `design/genesis-l71`,
the formatter contract and the `Report` row of section 7.1, and all of section 7.3.
**Checked:** by nine agents before the owner read it. Section 14 says what they ran and what
changed because of it.

The sample code in this document is a sketch. The types it uses do not exist yet and none of it
has been compiled. Names marked *(name open)* were placeholders when the owner read them; section
13 says which he changed, and the others stand.

---

## 1. What is ruled

| # | Ruling | The owner's words |
|---|---|---|
| R1 | `genesis_perception` is retired. | "retire genesis_perception" |
| R2 | A consumer keeps its tree mounted and takes what changed from the render tree. A tree is not mounted to be read once. | "the point of reconcilliation trees and flutter is that lots of things change but the render tree is cheap... it's only cheap if we're not rebuilding it a bunch of times." |
| R3 | The data `Field` stays a scalar. One component expands a JSON-able value into `Node`, `Sequence` and `Field`. | "B." |
| R4 | `serializePerceptionFragment` is removed and no function that mounts and folds a tree in one call replaces it. `projectPerceptionTree` is dropped and not moved. | "yes and yes." |
| R5 | `PerceptionOwner`, `PerceptionContext`, `PerceptionElement` and the other renames of spine types are deleted. A domain keeps its data in the context genesis already has. | "Seems like we can just store preciption data in the context that genesis tracks." |
| R6 | An entry in a document is addressed by a JSON Pointer (RFC 6901). So two children with one name in a `Node` stay refused. | "Sure, like json schema pointers?" |
| R7 | A changed list is described by a general type that tracks iterable diffs: added, removed, moved. | "i'm fine with an `IterableChanges<T>` object or something that tracks iterable diffs." |
| R8 | What changed is recorded per frame, and the data library ships an accumulator that answers "what changed since I last asked". | "Sounds good." |
| R9 | The proof that the record is complete is a replay: the changes applied to a copy of the tree as it was give the tree as it is. A JSON Patch (RFC 6902) formatter ships separately. | "replay as the proof, ship the json patch formatter separately." |
| R10 | The root component of a data tree is `Document`, not `Report`. | "yes" |
| R11 | The root takes a painter object. There is no callback, and no convenience callback constructor is added. An extension point is an interface with protected lifecycle hooks. | "Only having a callback constructor instead of designing an interface and protected life-cycle hooks seems unprofessional... we should be focused on the APIs that provide clarity of how the system works first and then convenience second." |
| R12 | A painter may hold state, and holds what it writes on. The `Document` names no destination. This replaces the ruling of 2026-12-25, "yes stateless painter." (section 5.2) | 2026-12-26: "i looked at flutter's painters and i'm pretty sure they're stateful so we can retract that ruling." |
| R13 | Stock painters are one per output, not one per kind of render object. | session, not objected to |
| R14 | The spine's `RenderOwner` stops taking its painter as a constructor callback and gets a protected paint hook. It is part of this bead. | "yes" |
| R15 | lenny's move is a bead in lenny's store that follows the release. | "Sure. Maybe." |

Two ideas the owner raised for later are captured as deferred drafts and are not designed here:
checking a data tree against a JSON Schema (genesis-rw6), and a view of a data tree across time
(genesis-8k3).

## 2. Where this draft departs from the session

Four things were said in the session and are proposed differently here. Each is the owner's to
accept or send back.

**2.1 Render objects do not hold their own change.** In the session each render object was to
hold what changed in it since the last paint: a field its previous value, a node or sequence its
`IterableChanges`. The owner of the tree was to clear these after each paint.

This draft keeps the render objects as they are. The owner of the tree hands the painter the set
of objects that changed, and nothing more. The painter that records changes keeps a plain copy of
the document, and `IterableChanges` is computed between two copies (section 6).

The cost is memory: a document whose changes are recorded is held as render objects and again
as the plain copy. A document that is only written out whole pays nothing. The copy is a choice
made for this one painter. It is not a limit of the spine or of the data renderer.

The owner objected to that cost, and the first reason this draft gave for it was wrong. It said
that merging frames "needs a copy anyway". Merging needs only the earlier state of what changed
since the reader last asked. So the design that keeps no copy was built as a model on the real
spine and run against the copy (section 14). In it each render object records what it showed at
the last paint, and the painter keeps the earlier state of what changed since the last
`take`. What the check showed:

- **It can be made to give the same changes.** With eleven rules it agreed with the copy in
  540,000 random histories, and in 351,000 more from a reviewer's wider generator.
- **As it was said in the session it is wrong with two documents.** A datum that a `GlobalKey`
  moves to another document and that changes there is reported by the first document with the
  second's value: 5,142 of 40,000 histories. With one document it held.
- **The reviewer then broke the eleven rules four ways,** each run: a wrong report when another
  painter changes the tree between the render step and the paint; 200,000 removed fields held
  for a document of 10,000, because a record keeps a removed subtree alive; an unmounted
  document kept alive by one datum that had moved out of it; a record that comes back after a
  take. Fixes were reasoned for these and not run.
- **It takes things away.** There is no immutable document before and after, so several readers
  cannot each keep the one they were sent, and a lost reply needs a step of its own. lenny has
  both cases (section 11).
- **A missed record is silent.** The report is simply wrong, and every later property of a data
  object has to remember to record itself. The copy can be compared with the tree.
- **It saves little.** A document of 10,000 fields costs about 15.9 MB in components, elements
  and render objects. The copy adds about 1.04 MB to that, which is 7%. Without the copy the
  cost at rest is about 0.16 MB. With no `take` and data that join and leave, the design without
  a copy held more than the copy did: 38.8 MB against 21.4 MB in the reviewer's case.

So the copy stays, for these reasons:

- It is three rules: copy what changed and what is above it, replace the document when the paint
  is done, compare two documents.
- The render tree then only shows, which is the rule it was approved under.
- It gives every reader an immutable document to keep and compare.
- The memory worth saving is in the 1.6 KB that each field costs before any copy is made.

Flutter does the same for semantics. `SemanticsOwner` sends the nodes that are dirty, each with
its current state, and the receiver keeps its own copy and works out what was added or removed.

**2.2 `paint` takes one context object.** In the session it was
`paint(RenderData root, Set<RenderData> dirty, S out)`. Two cases do not fit that: a document
that shows nothing has no root, and a painter has to be told when it has to read all of the
document. So `paint` takes one context that carries the root, the dirty objects and that flag
(section 5.2). Since R12 changed, the context carries no destination: a painter writes on what
it holds.

**2.3 `IterableChanges` gives the operations in an order that can be applied.** In the session
the JSON Patch formatter was to turn "was at 2, is at 0" into operations that each see the list
as the earlier ones left it. Here `IterableChanges` does that itself (section 6.3), so the
formatter and the replay proof both read the same tested sequence.

**2.4 A paint that throws makes the next paint whole, when the document next changes.** In the
session it was "the next good frame hands it over again". Section 5.3 gives the reason for the
narrower rule.

## 3. What exists

On `feature/render-tree` at `bd18197`:

- `RenderOwner({required void Function(RenderObject root) onPaint})` keeps one flag for the whole
  tree and calls the callback in the paint step (`packages/tree/lib/src/render_tree.dart:403-600`).
  `StageRenderOwner` cannot name itself in a constructor argument, so it passes a static function
  that looks the owner up again from the root (`packages/typesetting/lib/src/stage_render_owner.dart:48-51`).
- The data renderer is `Node`, `Field`, `Sequence` and the root `Report({child, onPaint})`
  (`packages/tree/lib/src/data_renderer.dart`). `onPaint` receives the whole root in every frame
  in which the tree changed. Nothing says what changed.
- `Formatter.format(RenderData root, StringSink out)` has three implementations, for JSON,
  markdown and XML (`packages/tree/lib/src/data_formatters.dart`). The JSON document is
  `{root.name: value}`.
- `genesis_perception` is about 630 lines. All of it renames a spine type or is replaced by the
  data renderer, except `projectPerceptionTree` (section 10).

In lenny at `1640973`:

- Every observation mounts a perception tree, folds it into a map and unmounts it
  (`packages/leonard_flutter/lib/src/binding/leonard_binding.dart`,
  `packages/leonard_host/lib/src/exploration_host.dart`).
- What changed between two observations is worked out afterwards, on the agent's side, by
  comparing two whole observations (`packages/leonard_agent/lib/src/observation/observation_differ.dart`).
- Most of the payload is a whole JSON structure inside one `Field`: `semantics`, `routes`,
  `route_layers`, `errors` and `stability` in the core fragment, and the same in the dio, native,
  riverpod and router extensions.

## 4. The spine: `RenderOwner` has a paint hook

```dart
abstract class RenderOwner {
  RenderOwner();

  /// The paint step. The binding calls it when [needsPaint] is true.
  void paint();

  /// Paints the tree beneath [root]. Called by [paint].
  @protected
  void performPaint(RenderObject root);
}
```

- The constructor takes nothing. A renderer subclasses `RenderOwner` and overrides
  `performPaint`. The name follows `performRebuild` in the spine.
- `StageRenderOwner` overrides it and its static lookup goes. Nothing it does changes.
- `paint` behaves as it does today: it clears the mark, then calls the hook. A paint asked for
  while the tree paints is therefore still owed a frame, and a paint that throws is not asked
  for again by the spine.

Nothing else in the spine changes. Three gaps were noted in the session and are left alone,
because they matter only to a renderer of pixels: `TreeBinding` schedules a frame with
`scheduleMicrotask`, a frame cannot build during layout, and there is no animation clock.

## 5. `Document` and the painter

### 5.1 The root component

```dart
final changes = ChangePainter();

binding.attachRoot(
  Document(
    painter: changes,
    child: const StationView(),
  ),
);

// Later, whenever the reader asks:
final delta = changes.take();
```

```dart
/// The root of a data render tree: shows the one data tree beneath [child],
/// and has [painter] write it.
final class Document extends RenderComponent {
  const Document({
    required this.painter,
    required this.child,
    super.key,
  });

  final DataPainter painter;
  final Component child;
}
```

What holds of `Report` today holds of `Document`: it needs a `TreeBinding`, several may stand in
one tree, each with a data tree of its own, and one may stand beneath a component of another
renderer. Its child shows one datum at its top or none; two throw in the paint step.

A `Document` has one painter. A tree that is to be written two ways takes two documents today. A
painter that hands one paint to several others can be added later without a change to this
contract.

### 5.2 The painter

```dart
/// Writes a data render tree.
///
/// A painter may hold state: what it writes on, or what it has written.
/// One that does is made once and kept by whoever reads it, as a controller
/// is. It is not made in a build method.
abstract class DataPainter {
  const DataPainter();

  /// Called in the paint step of a frame in which the document changed.
  @protected
  void paint(DataPaintingContext context);

  /// Called when an update gives the document another painter of the same
  /// type: whether this one has to be given the whole document.
  @protected
  bool shouldRepaint(covariant DataPainter previous);
}

/// What one paint is handed.
final class DataPaintingContext {
  /// The datum at the top of the document, or null when it shows none.
  RenderData? get root;

  /// Whether the painter is to read all of the document from [root]:
  /// [dirty] does not say what changed.
  bool get isWhole;

  /// The objects that can be reached from [root] and changed since the last
  /// paint that returned, parents before children.
  List<RenderData> get dirty;
}
```

`DataPainter` and `DataPaintingContext` are *(name open)*.

**This follows Flutter's `CustomPainter`, with one difference.** Read from Flutter's source on
2026-12-26: `CustomPainter` is not marked immutable, its documentation offers a painter that is
itself a `ChangeNotifier`, and `shouldRepaint(oldDelegate)` is called when a new instance of the
same type arrives. Its `repaint` argument is an input: a `Listenable` that says when to paint
again without a build. A data painter needs no such argument, because a document paints when its
tree changed. The difference is the output. Flutter hands the canvas to every `paint`, because
the framework owns the screen. Here the output is the consumer's, so the painter holds it.

**When an update gives the document another painter:**

| The new painter is | The document |
|---|---|
| the same object | does nothing |
| of another type | paints whole |
| of the same type | asks `shouldRepaint(previous)`, and paints whole if it says true |

**What `dirty` holds.** An object is in it when it can be reached from the root and, since the
last paint that returned, one of these happened:

- it said that its name or its value changed;
- its list of children changed;
- it is new in the list of its parent, or it stands beneath an object that is. The whole of a
  subtree that joined a list is in `dirty`, not only its top.

The objects are ordered by depth, then by their order in the tree.

The third case is found by the data renderer itself, from the lists: when a list changes, each
child that was not in the list before is noted. The spine cannot be relied on for it. It
deliberately does not report an object that comes back unchanged to the tree it left, and such
an object can hold a child that changed while both were elsewhere. The top of the document
follows the same rule, so a datum that a `GlobalKey` moves to the top is in `dirty`.

The other rules:

- **A change to an object that cannot be reached yet is kept** for the paint in which it can. An
  object can join a document between the render step and the paint step of a frame; its parent
  lists it one frame later.
- **The first paint is whole.** `isWhole` is true in the first paint of a document, in the
  first paint after an update replaced the painter (as the table above says), and in the first
  paint after one that threw (section 5.3). `dirty` is empty then.
- **A painter does not change the tree it paints.** The doc comment of `paint` says so. A change
  made there is written with the paint it was made in, one paint early.
- **A document that comes to show nothing is painted once more,** with a null root. Today the
  callback is not called for it, so a reader never learns that the document emptied. A document
  that has shown nothing yet is not painted, as today.
- **Unmounting writes nothing.** The painter keeps what it was last given.
- **Only the document calls `paint`.** It is protected. A consumer reads what the painter
  offers, or what the painter was given to write on.

The lifecycle is the document's: it mounts, paints whole, paints each frame in which its tree
changed, and unmounts. A painter is not told of mounting or unmounting, so it has `paint` and
`shouldRepaint` and no other hook. If a later painter needs one, a hook with an empty body can be added to this base
class without breaking those that exist, which is the reason it is a class and not an interface.

### 5.3 A paint that throws

A paint that throws loses nothing, and the document keeps nothing for it. The next paint of
that document is whole: `isWhole` is true, `dirty` is empty, and the painter reads the document
from its root.

That next paint comes when the document's own tree next changes. It does not come in the very
next frame.

The first draft kept the objects it had handed over, to hand them over again. A check showed
that this has no limit (section 14): with 20 fields replaced in each of 1,000 frames and every
paint throwing, the document held 20,000 objects that its tree no longer showed. A whole paint
holds nothing between paints. For a `ChangePainter` it is a fresh copy of the tree, which the model
compared with the incremental copy at every paint. The rule itself is reasoned and was not run;
the build pins it with a test that a thousand paints that throw leave nothing held.

The alternative was to leave the paint owed, so that every frame tries again. It was checked
against the branch and set aside for three reasons:

- A painter with a lasting fault, such as a group with two children of one name under a
  `JsonPainter`, would then throw in every frame anybody asks for. A frame that throws schedules
  no frame, so other renderers on the same binding lose the follow-up frames they asked for.
- A paint asked for while the tree paints would be lost. Three of the tree's tests pin that it
  is not.
- `StageRenderOwner` counts a region whose paint threw as attempted and does not paint it again.
  A mark left set in the base would make it paint again when a `GlobalKey` moves the region.

The cost of the rule chosen: a painter that failed once, such as one whose sink could not be
written, is not offered the document again until the document changes.

### 5.4 A build that throws

This is how the spine is today, stated here because a reader of a painter has to know it.

- A build that throws costs the whole binding its frame: nothing is rendered or painted, for any
  document on it. The spine has no boundary that would hold an error to one part of a tree.
- The build is not tried again by itself. Every painter then holds the last document that
  was painted, and nothing marks it as old.

So a consumer that reads on demand marks what it reads and calls `pump()` in the same
synchronous turn, inside a `try`. A consumer whose parts must not take each other down gives
each part a binding of its own.

### 5.5 Why a painter is per output

Flutter has open kinds and one output: anybody adds a render object and everything draws on a
canvas, so each object paints itself. The data renderer has three kinds, closed, and open
outputs. `RenderData` is sealed, so a painter handles `RenderNode`, `RenderSequence` and
`RenderField` in one exhaustive `switch`, and the compiler names every painter that a new kind
would break.

### 5.6 The stock painters

| Painter | Made with | What it writes |
|---|---|---|
| `JsonPainter` | a `StringSink` | the whole document as one JSON object, in each paint |
| `MarkdownPainter` | a `StringSink` | the whole document as markdown, in each paint |
| `XmlPainter` | a `StringSink` | the whole document as XML, in each paint |
| `ChangePainter` | nothing | a copy of the document, which it keeps and compares (section 6) |

The first three are today's `JsonFormatter`, `MarkdownFormatter` and `XmlFormatter`, with their
output unchanged. They ignore `dirty` and `isWhole`, and their `shouldRepaint` is true when the
sink is another object. A `ChangePainter`'s is always true: another one has seen nothing. For a document that shows nothing,
`JsonPainter` writes `{}` and the other two write nothing. The `Formatter` interface goes: a
formatter could only ever be called from a paint, and the painter is that.

A test mounts a `Document` with `JsonPainter(buffer)`, and reads the buffer.

## 6. The painter that records changes

### 6.1 What it is

```dart
/// Keeps a document as plain values, and says what changed in it since a
/// reader last asked.
final class ChangePainter extends DataPainter {
  ChangePainter();

  /// The document as the last paint left it, or null when it shows nothing
  /// or has not been painted.
  DataSnapshot? get current;

  /// What changed since the last call, or since the painter was made. The
  /// next call starts from here.
  DocumentChanges take();
}
```

`ChangePainter`, `DataSnapshot` and `DocumentChanges` are *(name open)*. Until R12 changed this
was two classes, a stateless `ChangePainter` and a `ChangeLog` it wrote on.

A `DataSnapshot` is an immutable plain copy of one datum: a group, a list or a scalar, with its
name, its value or its children, and an `id`. Two snapshots have the same `id` when they are
copies of the same render object, so a datum that is kept, moved or renamed can be told from one
that was removed while another was added. `toJson()` gives the value `jsonEncode` writes.

`take` is for one reader. Several readers each keep the snapshot they were last sent and compare
it themselves, with `DocumentChanges.between` (section 6.4). A reader whose reply was lost or
cut short does not advance its snapshot.

### 6.2 How a paint updates it

- In a whole paint the painter copies the tree.
- In any other paint it makes a new copy of each object in `dirty` and of each object above one,
  and shares every other copy with the document it held before.
- It starts from `context.root` in every paint, so a top that is another object is seen.
- The painter finds the copy of a render object without keeping the object alive.
- A paint that throws leaves the copy as it was: the new document replaces the old one only when
  the paint is done.
- A group with two children of one name is refused with `StateError`, as `JsonPainter` refuses
  it: such a group has no pointer for either child.
- Two values are the same when they are written alike, which is the data renderer's own rule:
  `1` is not `1.0`, and one NaN is another.

So the work of a paint follows the objects that changed, and a `take` compares two documents
that share every part that did not change: it skips a shared part at once.

**A paint from another document replaces what the painter holds.** The context tells it which
document is painting, by a member that is internal to the library. A painter that two mounted
documents are given by mistake is overwritten by each in turn; nothing refuses it.

Frames merge without a rule of their own, because `take` compares where the reader last stood
with where the document stands now:

- A datum added in one frame and removed in the next does not appear.
- A value changed twice reports the first old value and the last new one.
- A value changed and changed back does not appear.

A datum that is unmounted and mounted again with the same content is another render object, so
it appears as a removal and an insertion.

### 6.3 `IterableChanges<T>`

```dart
/// What differs between two lists, by the identity of their items.
final class IterableChanges<T extends Object> {
  /// Compares [previous] with [current]. Items are the same when [idOf]
  /// gives the same id for both; by default, when they are identical.
  ///
  /// Throws [ArgumentError] when two items of one list have the same id.
  factory IterableChanges.between(
    List<T> previous,
    List<T> current, {
    Object Function(T item)? idOf,
  });

  bool get isEmpty;

  /// The items only [current] holds, each with its index there.
  List<ItemChange<T>> get added;

  /// The items only [previous] holds, each with its index there.
  List<ItemChange<T>> get removed;

  /// The items both hold that stand in another order, each with both
  /// indexes.
  List<ItemChange<T>> get moved;

  /// Removals, then moves, then insertions, that turn [previous] into
  /// [current] when they are applied in order.
  List<ListOperation<T>> get operations;
}
```

- **The indexes of an operation.** A removal's index and a move's `from` are positions in the
  list as the operations before left it. A move's `to` and an insertion's index are the
  positions the item has once the operation is done. This is how JSON Patch counts a `move`:
  the item is taken out, then put in.
- `moved` holds the fewest items: those that stay in their order relative to each other are not
  moved, however far an insertion or a removal shifted them. Where two choices are equally few,
  `moved` and `operations` name the same items.
- It is a general type and knows nothing of render objects. It lives in
  `package:genesis_tree/data.dart` until a second user appears.
- Its own test is a replay on plain lists: for random pairs, `operations` applied to `previous`
  gives `current`.

It is named after the type Angular has for the same job.

### 6.4 `DocumentChanges`

```dart
final class DocumentChanges {
  /// What differs between two documents the same painter held.
  factory DocumentChanges.between(DataSnapshot? before, DataSnapshot? after);

  DataSnapshot? get before;
  DataSnapshot? get after;

  bool get isEmpty;

  /// What turns [before] into [after], in an order that can be applied.
  List<DataChange> get entries;
}
```

`take` is `DocumentChanges.between` of where the painter's reader last stood and `current`.

**The document is treated as a group with no name that holds no child or one.** So the top datum
follows the rules of any child: a document that gains its first datum has one insertion, one
that empties has one removal, and a top that is renamed has one rename.

A `DataChange` is one of five:

| Entry | Says | Carries |
|---|---|---|
| inserted | a datum joined its parent | its index, and the datum as it is |
| removed | a datum left its parent | its index, and the datum as it last was |
| moved | a datum stands at another index in the same parent | both indexes |
| renamed | a datum has another name | both names, and the datum as it was |
| value changed | a field holds another value | both values |

Every entry also carries the `id` of its datum, the `id` of its parent, and the JSON Pointer of
its parent in `after`.

- **Entries are applied by id,** not by pointer: the datum with this id under the parent with
  that id. Part way through a group's entries two children can hold one name, as when two
  exchange names, and a name would then point at both.
- **A pointer is for a reader and for a formatter.** It is built while the two documents are
  walked down: by name through a group, by index through a list, with `~` written `~0` and `/`
  written `~1` as RFC 6901 requires. Nothing stores it.
- **The order.** For each parent: its removals, moves and insertions as `IterableChanges` gives
  them, then the renames of the children it kept, then the same for each child it kept. Parents
  come before children. Only a child that the same parent kept is gone into.
- **A datum that joins is one entry for its top,** with everything beneath it in that entry.
- **A datum that moves from one parent to another** is a removal and an insertion with the same
  `id`. Either can lie inside a larger entry: when the new parent is itself new, the datum is
  inside that parent's insertion. Part way through, one `id` can stand in two places.

### 6.5 What it costs

| | Cost |
|---|---|
| Memory | one plain copy of each document that has a `ChangePainter` |
| A paint | the number of children of each object that changed, and of each object above one |
| A `take` | the same, for the parts that differ between the two documents |
| A subtree that joins a list | copied whole, though it moved from elsewhere in the document |
| A document with a `JsonPainter` only | nothing new |

Measured on a model that runs the real spine, for one group of 10,000 fields (section 14):

- The document without a `ChangePainter` is about 15.9 MB: 1.6 KB a field for its component, its elements
  and its render object.
- The copy adds about 1.04 MB at rest, 104 bytes a field: a copy of 48 bytes and the table that
  finds it.
- One changed field costs about half a millisecond for the paint and as much for the `take`. In
  nested groups of 10 to 100 children each is about 10 microseconds.
- Removed data are let go: the id of a copy is a token and not the render object.

## 7. The JSON Patch formatter

```dart
final class JsonPatchFormatter {
  const JsonPatchFormatter();

  /// The JSON value of a document: `{}` when it shows nothing, and
  /// `{root.name: value}` otherwise.
  Map<String, Object?> document(DataSnapshot? root);

  /// The operations as values `jsonEncode` writes.
  List<Map<String, Object?>> encode(DocumentChanges changes);

  /// Writes the patch as one JSON array on [out].
  void format(DocumentChanges changes, StringSink out);
}
```

It is a formatter and not a painter: it reads a `DocumentChanges`, at any time, and never the
render tree. lenny's patch spans many frames, so it has to.

The patch turns `document(before)` into `document(after)`. So the first patch a reader gets
applies to `{}`.

| Entry | In a list | In a group |
|---|---|---|
| inserted | `add` at the index | `add` at the name |
| removed | `remove` at the index | `remove` at the name |
| moved | `move` | nothing: a JSON object has no order |
| renamed | nothing: a list does not write its items' names | `remove` at the old name, and `add` at the new name of the datum as it was |
| value changed | `replace` | `replace` |

**For a group, every `remove` is written before every `add`.** The removals are the children
that left and the old names of those renamed. The additions are the new names and the children
that joined. The formatter regroups a group's entries to do this. Without it a child that joins
under a name its sibling gives up in the same patch would be written and then removed.

A renamed datum is added as it was, and what changed inside it follows as operations of its
own. So nothing is applied twice.

An example. Before:

```json
{"station": {"steps": [
  {"name": "fetch", "status": "done"},
  {"name": "build", "status": "running"},
  {"name": "test",  "status": "waiting"}
]}}
```

After `fetch` is gone, `test` moved to the front, `build` finished and `deploy` was appended:

```json
[
  {"op": "remove",  "path": "/station/steps/0"},
  {"op": "move",    "from": "/station/steps/1", "path": "/station/steps/0"},
  {"op": "add",     "path": "/station/steps/2", "value": {"name": "deploy", "status": "waiting"}},
  {"op": "replace", "path": "/station/steps/1/status", "value": "done"}
]
```

A move towards the end shows how a `move` is counted: `[a, b, c]` to `[b, c, a]` is
`{"op": "move", "from": "/l/0", "path": "/l/2"}`, because `a` is taken out before it is put in.

What it does not carry:

- **Old values.** `replace` has only the new one. The entry has both, for a formatter that tells
  a reader "status: running, now done".
- **The order of a group's children.**
- **A document that JSON cannot hold.** NaN and the infinities throw `StateError`, as
  `JsonPainter` does.

## 8. The proof

Three properties, each tested with random trees and random changes:

1. **`IterableChanges`:** `operations` applied to `previous` gives `current` (section 6.3).
2. **The copy follows the tree.** After every paint, the document the painter holds equals a fresh
   whole copy of the render tree. The changes are random:
   - values and names;
   - keyed reorders, insertions and removals;
   - a `GlobalKey` move within a parent, between parents and between two documents;
   - a keyed subtree that stands outside every document for one or more paints, while one of its
     descendants is moved back in and changed;
   - the top datum wrapped in a group and unwrapped again under a `GlobalKey`;
   - a build that throws, and a paint that throws after the painter has copied part of the tree.
3. **The record is complete.** For two documents the painter held, `entries` applied by id to
   `before` gives `after`, order within a group included.

The JSON Patch formatter has its own test, apart from these: the patch applied to
`document(before)` gives `document(after)`, compared as JSON values. Its random names include
the empty name, `/` and `~`. Three cases are pinned by name: a child that joins under a name its
sibling gives up, a renamed child that also changed inside, and a move towards the end of a
list.

## 9. A component for a JSON-able value

```dart
/// Shows a value as data: null, a bool, a number, a string, an enum, a
/// list of these, a map from strings to these, or an object whose
/// `toJson` returns one of these.
final class JsonData extends StatelessComponent {
  const JsonData(this.name, this.value, {super.key});

  final String name;
  final Object? value;
}
```

The name was `Json` until the owner ruled on it: many programs declare
`typedef Json = Map<String, dynamic>`, and a library that imported both could use neither name
without a prefix.

| The value is | It builds |
|---|---|
| null, a bool, a number, a string or an enum | `Field(name, value)` |
| a `Map` with string keys | `Node(name)`, with one `JsonData` for each entry, keyed by the entry's key |
| a `List` | `Sequence(name)`, with one `JsonData` named `item` for each item, by position |
| an object with a `toJson` method, an enum included | what the rows above build for the value `toJson` returns; `toJson` is called once |
| anything else | throws `ArgumentError` that names the value's type and the name it was given under |

So `JsonData` takes what `jsonEncode` takes, and an enum besides. It calls `toJson` in every build
of the component, as `jsonEncode` calls it in every encoding. A value that contains itself is
refused with an `ArgumentError`, where `jsonEncode` throws `JsonCyclicError`.

A list is reconciled by position, so an item inserted at the front reads as a change to every
item after it. A list whose items have an identity is written as a `Sequence` of components with
keys, which keeps it a list on the wire, or as a `Node` whose children are named by id, which
makes it an object.

## 10. `genesis_perception` is retired

### 10.1 What goes

| In the package | Becomes |
|---|---|
| `Node`, `Field` | the data renderer's, from `package:genesis_tree/data.dart` |
| `Perception`, `PerceptionElement`, `NodeElement`, `FieldElement` | nothing: the elements are the data renderer's and are private |
| `PerceptionOwner`, `flushHarvest`, `onNeedsHarvest` | `TreeBinding` |
| `PerceptionContext`, `perceptionId`, `markNeedsHarvest` | `BuildContext`, `elementId`, `markNeedsRebuild` |
| `StatelessPerception`, `StatefulPerception`, `PerceptionState`, `perceived`, `InheritedPerception` | `StatelessComponent`, `StatefulComponent`, `State`, `setState`, `InheritedComponent` |
| `serializePerceptionFragment` | a `Document` with a `JsonPainter` or a `ChangePainter` |
| `projectPerceptionTree` | nothing. `Diagnosticable.toStringDeep()` dumps an element tree as text |

`TreeSnapshot` and `TreeNode` stay in `genesis_foundation`. Nothing in genesis produces one after
this, and lenny's diagnostics panel is their one reader.

No library code outside the package imports it. `genesis_consent`, `genesis_dialogue` and
`genesis_typesetting` have it as a development dependency only, and the console app has none.

### 10.2 What is done before the package is deleted

- **Four test cases move to `packages/tree/test`.** A comparison of the package's 121 test cases
  with the tree's own, made by reading, found 102 pinned there already, 12 that pin behaviour that
  goes away, 3 guards about the package, and 4 that only these tests pin. The four are listed on
  the bead.
- **`Node`, `Sequence` and `Field` describe themselves.** They get `debugFillProperties`, so
  `toStringDeep()` shows a field's name and value. Today it shows a field without its value.
- **The tests of three packages stop importing it.** `packages/dialogue/test` reads
  `NodeElement` and `FieldElement` in 17 places; these read the document through a `Document`
  instead, which the test's catalog supplies, because `DialogueSurface` mounts its own root.
  `packages/consent/test` uses `StatefulPerception`. `packages/typesetting/test` and
  `packages/typesetting/tool/demo.dart` use `Node` and `Field` only.
- **The root `pubspec.yaml` stops listing it,** and `tool/component_vocabulary_audit.dart`,
  which reads the package's files and its version, is brought up to date.
- **The documents that name it are corrected:** `AGENTS.md`, the root `README.md`,
  `docs/publishing.md`, `docs/release-scope.md`, `docs/component-element-migration.md`,
  `docs/design/artifact-layer-extension-pattern.md`, the READMEs of consent, dialogue, foundation
  and typesetting, and the library documentation of `data.dart`.

### 10.3 Publishing

The package's directory is deleted on the branch. On pub.dev, version 0.4.0 stays and is marked
discontinued with `genesis_tree` named as its replacement. That is the owner's action when the
branch lands, and it is added to genesis-7wr. lenny's eight packages depend on `^0.4.0` and keep
resolving it.

## 11. What lenny does afterwards

None of this is built here. It is what lenny's own bead would cover, written down so that this
design can be checked against its first consumer.

- **One binding, one `Document` and one `ChangePainter` for the core fragment and for each
  extension.** lenny isolates a failing extension today, and a build that throws costs a whole
  binding its frame (section 5.4). Each tree is mounted once and stays mounted.
- **An observation marks each tree and pumps it in the same turn, inside a `try`.** lenny's
  extensions read plain state that the tree cannot watch, so their host component is rebuilt for
  each observation. An extension whose pump threw is left out of that observation: its painter
  still holds the old document.
- **The idle gate** is a host that builds no child, or a binding that is not pumped.
- **A byte budget** is applied to each painter's document after the paint.
- **Each `Field` that holds a list or a map becomes `JsonData`,** or real components where the items
  have an identity. The semantics list is a `Sequence` of components keyed by node id. Route
  arguments come from the app under test and can hold any object, so lenny turns them into plain
  values first.
- **Each reader keeps the snapshot it was last sent** and compares with
  `DocumentChanges.between`. lenny has several readers of one observation call, and a reply that
  was cut to a budget must not advance its reader.
- **The diff moves from the agent's side to the app's side,** which changes lenny's wire
  contract. The differ's "node changed" carries the whole node before and after; both are in
  `before` and `after`.
- **The diagnostics panel** reads the document's JSON, not a `TreeSnapshot`.
- **`StatelessPerception` and `PerceptionContext` become `StatelessComponent` and
  `BuildContext`** in five extension files, the core fragment and two examples.

## 12. Build beads

All six are built on `feature/render-tree` by an implementation session with the owner, as the
earlier sessions of this branch were. A grid station cannot build them: it builds from
`origin/main`, where the data renderer does not exist.

| # | Bead | Depends on |
|---|---|---|
| 1 | `RenderOwner` has a protected paint hook and takes no callback | |
| 2 | `Report` becomes `Document` with a painter; the three formatters become painters, each made with its sink; `dirty` and `isWhole` are handed to `paint`; a paint that throws makes the next paint whole; the data components describe themselves | 1 |
| 3 | `IterableChanges`, `DataSnapshot`, `ChangePainter` and `DocumentChanges`, with the three proofs of section 8 | 2 |
| 4 | `JsonPatchFormatter` | 3 |
| 5 | `JsonData` | 2 |
| 6 | `genesis_perception` is retired | 2 |

lenny's move is a seventh bead, in lenny's store, filed when the branch lands.

The decisions these amend, through the register's verbs and with the owner as decision-maker:
`a12-subclass-mechanics-perception-extends-the-tree-spine-dec`,
`a15-perception-tree-domain-mapping-decisions-from-the-rebuil`,
`a22-expression-row-tests-consume-genesis-perception-no-reinv`, and
`the-data-renderer-ships-in-genesis-tree-with-sequence`.

## 13. Open points for the owner

Answered by the owner on 2026-12-26:

| # | Point | Answer |
|---|---|---|
| 2 | Section 2.2: `paint` takes one context object | "ok" |
| 3 | Section 5.3: a paint that throws is offered again when the document next changes | "that's fine." The next paint is now whole, which was changed after the answer |
| 4 | Section 5.2: a document that empties is painted once more | asked what `paint` looks like now, and was shown; no objection |
| 5 | Section 6.2: a paint from another document replaces what a `ChangePainter` holds | "ok" |
| 6 | Section 9: `JsonData` and `toJson` | asked why it was refused; the reasons were weak, so `JsonData` now takes it |

On a build that throws (section 5.4) the owner ruled the direction: "i'd rather an error bork
the subtree and get an diagnostics report, as flutter does." That is a design of its own, in
the bead genesis-h23. This design keeps section 5.4 until it is held.

Also ruled on 2026-12-26:

| Point | Ruling | The owner's words |
|---|---|---|
| R12 | A painter may hold state. `Document` lost its `sink`, the painter and the context lost their type argument, and `ChangeLog` went into `ChangePainter` | "we can retract that ruling." |
| Section 2.1 | The painter that records changes keeps a copy of the document | "keep the copy" |
| Section 5.2 | A painter has `shouldRepaint`, as Flutter's has | "yes to shouldRepaint" |
| Section 9 | The component for a JSON-able value is `JsonData`, not `Json` | "yes to ... JsonData" |

Nothing is open. The names the owner did not speak of stand: `DataPainter`,
`DataPaintingContext`, `ChangePainter`, `DataSnapshot`, `DocumentChanges`, `DataChange`, and the
three `...Painter` names that replace `...Formatter`.

## 14. How this draft was checked

Nine agents read the first draft against the branch and against lenny before the owner saw it:
four reviewers and a verifier for each, and one checker of paths, counts and line numbers. Each
finding was rebuilt by its verifier. 20 of 22 design findings held, and three facts were wrong.
All are folded in above. Nothing was built; the runs were models and probes in a scratch copy.

What they ran:

- **The spine.** The tree's 765 tests and typesetting's 110, against a copy with the paint mark
  cleared after the painter and not before. Three tests failed, which is why section 4 leaves
  `paint` as it is.
- **The log.** A model of the incremental copy on the real spine, with 150,000 random runs for
  each setting. With only what the spine reports, 9 runs left the log behind the tree. With
  joined subtrees found from the lists, as section 5.2 now says, none did, throws included.
- **The patch.** A model of the entry and patch rules over 40,000 random pairs of documents for
  each rule. The first draft's rules gave a wrong document in 1,916. With the rules as they now
  stand, none did.
- **lenny.** A probe of two extensions in one tree and in two, which is why section 11 gives
  each a binding.

What nobody checked: the comparisons with Flutter and Angular, and RFC 6901 and RFC 6902, are
from memory.

**The check of 2026-12-26: the design without a copy.** Three agents: one read the spine for
facts, one built both designs as a model on a copy of the real spine, one tried to break the
result. Nothing was built on the branch.

- The model compared the two designs after every `take`, and replayed the entries on a copy of
  the document. 540,000 distinct random histories, with builds and paints that throw, `GlobalKey`
  moves between parents, documents and a place outside any document, replaced destinations, and
  lost replies. With eleven rules the two agreed in all.
- The reviewer ran 351,000 more histories from a wider generator, which agreed, and then
  hand-made histories, which gave the four faults of section 2.1. Leaving any one of four rules
  out failed under both generators.
- Memory is the heap after a forced collection on the JIT VM, less the same document with no
  destination. The size of the document itself was measured in the unchanged package.
- The reviewer also found that a paint that keeps throwing holds objects without limit in both
  designs, which is why section 5.3 changed.

What this check did not run: the fixes for the four faults, several readers on one document, a
`childrenChanged` that throws, and the size of `RenderField` in the real package with one more
field.

## 15. What the build beads add to this design

The six beads were drafted from this document and the branch, one agent each, and reviewed as a
set by a seventh. Each bead is the binding text for its builder. Where a bead decides what this
document left open, the bead holds, and the calls are listed here.

| # | Bead | Id |
|---|---|---|
| 1 | `RenderOwner` has a protected paint hook and takes no callback | genesis-9ld |
| 2 | `Report` becomes `Document` with a painter; the three formatters become painters | genesis-6ex |
| 3 | `ChangePainter`, `IterableChanges`, `DataSnapshot` and `DocumentChanges`, with the replay proofs | genesis-wwe |
| 4 | `JsonPatchFormatter` | genesis-ibf |
| 5 | `JsonData` | genesis-did |
| 6 | `genesis_perception` is retired | genesis-ubx |

Where this document was wrong or silent, as the drafters found by reading the branch:

- **Section 12** leaves out an entry to amend: D9 of
  `render-tree-and-binding-build-calls-made-without-the-owner` says a root that shows no datum
  does not paint, which section 5.2 changes. Three beads also record an entry of their own: the
  paint hook, the change record, and the patch format.
- **Section 5.2:** `dirty` can hold an object that did not change, one that left and came back
  in one frame while a paint was owed. The spine reports it, and the design leaves the spine
  alone.
- **Section 5.2:** the context has a fourth member, internal to the library, that names the
  document that paints. Section 6.2 needs it.
- **Section 6.4:** the parent id of the top datum is null and its pointer is the empty string.
  An id survives a whole paint. The cases of `DataSnapshot` and of `DataChange` are named in the
  bead: `NodeSnapshot`, `SequenceSnapshot`, `FieldSnapshot`, `DataInserted`, `DataRemoved`,
  `DataMoved`, `DataRenamed`, `DataValueChanged`.
- **Sections 6.4 and 7:** an entry does not say whether its parent is a list or a group, nor the
  name or index of a field whose value changed. A reader looks both up in `after`.
- **Section 9** says `JsonData` takes what `jsonEncode` takes. Its table put an enum before
  `toJson`, so an enum that declares `toJson` would be shown by its name. The owner ruled on
  2026-12-26: "yes, match jsonEncode for the enum with toJson". So such an enum is shown by what
  its `toJson` returns. He ruled the same day: "match jsonEncode for the nested toJson too". So
  `toJson` is called once for a value, and one that returns an object with a `toJson` of its own
  is refused. The bead says both. Each map entry is keyed by a private
  key type, so an entry named like a wire id does not answer to it.
- **Section 10.2** says typesetting's tests use `Node` and `Field` only. A data `Node` cannot
  stand inside a `Stage`, so those tests get a test-only container. Dialogue and consent have
  more tests to move than the 17 places counted. Two more entries, ADR-0001 and ADR-0004,
  describe the retired package and get no edge.
