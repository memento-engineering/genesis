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
  slug: "a-document-tells-its-painter-what-changed"
  surfaces:
    - "packages/tree/lib/data.dart"
    - "packages/tree/lib/src/data_renderer.dart"
    - "packages/tree/lib/src/data_painters.dart"
  obsoletes: []
  updates:
    - "the-data-renderer-ships-in-genesis-tree-with-sequence"
    - "render-tree-and-binding-build-calls-made-without-the-owner"
  obsoleted-by: null
  updated-by:
    - a-build-that-throws-is-held-at-its-element
    - a-step-that-throws-is-reported-and-buys-one-follow-up-frame
  bead: "genesis-26p"
  legacy-id: null
---

# A Document hands a painter what changed, and the painter holds its own output

Without this entry: A later change would give the data root a callback or a destination again, drop what changed from a paint, or hand a failed paint over again piece by piece.

## Context and Problem Statement

The root of a data tree was `Report(child, onPaint)`, whose callback received
the whole tree in every frame in which it changed
(genesis#the-data-renderer-ships-in-genesis-tree-with-sequence D2 and D4).
Nothing said what changed, so a reader that wanted the difference compared
two whole documents. A report that came to show nothing did not call the
callback (genesis#render-tree-and-binding-build-calls-made-without-the-owner
D9), so a reader never learned that it emptied. `Formatter` (D3) was a second
interface for the same job, because a formatter was only ever called from a
paint.

The owner ruled on the design in bead genesis-26p (Nico Spencer, 2026-12-25
and 2026-12-26). On the callback: "Only having a callback constructor instead
of designing an interface and protected life-cycle hooks seems
unprofessional... we should be focused on the APIs that provide clarity of
how the system works first and then convenience second." On state: "i looked
at flutter's painters and i'm pretty sure they're stateful so we can retract
that ruling." On `shouldRepaint`: "yes to shouldRepaint".

This follows genesis#a-renderer-paints-by-overriding-a-protected-hook-of-render-owner
for the data renderer.

## Decision Outcome

**D1. The root is `Document(painter, child)`, and it takes a painter object.**
It replaces `Report`. There is no callback and no convenience callback
constructor in the library. A test helper may adapt a callback.

**D2. A painter is a `DataPainter`, a class with two protected hooks.**
`paint(DataPaintingContext context)` and `shouldRepaint(previous)`. Only the
document calls them. It is a class so that a later hook with an empty body
breaks nobody. A painter may hold state and holds what it writes on; the
document names no destination. A painter must not change the tree it paints,
and it is not told of mounting or unmounting.

**D3. A paint is handed one context.** It carries `root`, the top datum or
null; `isWhole`, whether the painter has to read the whole document; and
`dirty`, an unmodifiable list. Only a document makes one.

**D4. `dirty` holds what can be reached from the root and changed since the
last paint that returned.** That is an object whose name or value changed, one
whose list of children changed, and one that is new in its list, with
everything beneath it. It is ordered by depth, then by order in the tree, and
holds no object twice. What joined is found by comparing the lists, because
the spine does not report an object that comes back unchanged. An empty
`dirty` does not skip a paint. An object that joined after the render step is
kept for the paint in which its parent lists it, and a change a painter makes
belongs to the next paint.

**D5. A paint is whole, with an empty `dirty`,** when it is the first of the
document, the first after a replaced painter asked for it, or the first after
one that threw.

**D6. A paint that throws keeps nothing and asks for no frame.** The error
leaves the frame unchanged. The next paint comes when the document next
changes. Two data at the top count as a paint that threw.

**D7. Another painter.** The same object changes nothing. One of another
runtime type is painted whole. One of the same type is asked `shouldRepaint`:
true paints whole, false gives it the next change. When `shouldRepaint`
throws, that is an error of the build, and the old painter stays.

**D8. A document that empties is painted once more, with a null root.** One
that has offered no datum to a painter yet is not painted, and unmounting
paints nothing.

**D9. Stock painters are one per output.** `JsonPainter`, `MarkdownPainter`
and `XmlPainter` replace the formatters and `Formatter`. Each is made with the
`StringSink` it writes on, writes the whole document in each paint, and asks
to repaint when the sink is another object. What they write is unchanged
(genesis#render-tree-and-binding-build-calls-made-without-the-owner D10). For
a document that shows nothing, `JsonPainter` writes `{}` and the others
nothing.

### Which calls were the agent's

The owner ruled the design as a whole. These calls it left open, and an agent
made them in the build bead genesis-6ex or in its build:

* `dirty` may also hold an object that did not change: one that left and came
  back in one frame while a paint was owed. The spine reports it, and telling
  the two apart would need a change to the spine.
* What is recorded is held by `DocumentOwner`, which is internal to the
  package and not exported, so that a test can count what it holds.
* The two-data `StateError` counts as a paint that threw.
* An update replaces the painter first and reconciles the children second. A
  `shouldRepaint` that throws therefore leaves the previous painter in place,
  and leaves the child of that update unreconciled until the document is
  rebuilt again.
* A document whose painter is replaced after it emptied is painted once with a
  null root, whole.

### Consequences

* Good, because a painter learns what changed without comparing documents.
  Finding it looks at every child of each object that lies above a change, so
  one changed field in a list of n children costs n, and does not go into
  subtrees that hold no change.
* Good, because a painter that keeps failing holds nothing.
* Good, because the class shows every step a painter takes part in.
* Bad, because a painter that failed once, such as one whose sink was closed,
  is not offered the document again until the document changes.
* Bad, because the smallest painter has to declare a class with two methods.
* Bad, because a build that throws costs every document on the binding its
  paint, and nothing marks what a painter holds as old.
* Bad, because what a frame whose build threw had changed stays recorded until
  the next paint. A document past its first paint, beside a build that throws in
  every frame, therefore keeps each render object that those frames made, with
  no limit: 20 new fields a frame were 20,000 held objects after 1,000 frames.
  The next paint lets go of them, and so does an update that gives the
  document a painter that is painted whole. D6 sets a limit only for paints
  that throw; what a build that throws costs is left to bead genesis-h23.

### Confirmation

`packages/tree/test/document_test.dart`, with
`packages/tree/test/data_renderer_test.dart`,
`packages/tree/test/formatter_test.dart` and
`packages/tree/test/render_layering_test.dart`.
