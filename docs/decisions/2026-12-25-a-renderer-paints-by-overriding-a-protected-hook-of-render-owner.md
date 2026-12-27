---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-renderer-paints-by-overriding-a-protected-hook-of-render-owner"
  surfaces:
    - "packages/tree/lib/src/render_tree.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-26p"
  legacy-id: null
---

# A renderer paints by overriding a protected hook of RenderOwner, which takes no painter callback

Without this entry: A later change would give RenderOwner a painter callback again, or add a convenience callback constructor beside the hook.

## Context and Problem Statement

`RenderOwner` holds one render tree and paints it in the paint step of a
frame (genesis#the-render-tree-is-a-third-tree-that-only-shows,
genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary).
Every other step a renderer takes part in was a method it overrides, but its
painter was a callback given to the constructor. The class did not show how a
renderer paints. A subclass cannot name itself in a constructor argument, so
the stage's owner passed a static function that found the owner again from
the root and cast it.

The owner ruled on this in the design session of bead genesis-26p (Nico
Spencer, 2026-12-25): "Only having a callback constructor instead of
designing an interface and protected life-cycle hooks seems unprofessional...
we should be focused on the APIs that provide clarity of how the system works
first and then convenience second." He ruled that `RenderOwner` follows it.

## Decision Outcome

**D1. A renderer paints by overriding a protected hook.** `RenderOwner` is
abstract, and a renderer subclasses it and overrides the protected
`performPaint(RenderObject root)`. The hook has no default body.

**D2. `RenderOwner` takes no painter callback.** Its constructor takes
nothing.

**D3. No convenience beside the hook.** No callback constructor, factory or
callback subclass of `RenderOwner` is added to the public API. A test fixture
may adapt a callback.

### Consequences

* Good, because the class shows every step a renderer takes part in, and a
  renderer that does not paint does not compile.
* Good, because a renderer's paint reaches its own state without a lookup or
  a cast.
* Bad, because the smallest renderer has to declare a class.

### Confirmation

`packages/tree/test/render_owner_test.dart` paints through a direct subclass
that declares no constructor.
