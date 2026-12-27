---
status: accepted
date: 2026-12-27
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-report-of-a-step-names-the-element-of-its-render-root"
  surfaces:
    - "packages/tree/lib/src/binding.dart"
    - "packages/tree/lib/src/render_tree.dart"
  obsoletes: []
  updates: []
  obsoleted-by: null
  updated-by: []
  bead: "genesis-c1x"
  legacy-id: null
---

# The report of a step names the element of its render root

Without this entry: a later change would report a failed step by the type of its renderer alone, or name the element for one renderer and not for the others

## Context and Problem Statement

Several render trees may stand under one binding. The report of a render step
or a paint step that threw named only the type of the renderer, so a consumer
with one document for each of its parts could not tell which one had failed.

Nico Spencer agreed on 2026-12-27, for bead genesis-c1x, that the report names
the element, and that this holds for every renderer and for both steps.

## Decision Outcome

**D1. The report of a step that throws names the element of the render root
whose step threw**, and the elements above it, nearest first. It names them as
the error of a build does, with the same text and the same limit.

**D2. This holds for every renderer, and for the render step as well as the
paint step.** The binding supplies it, so a renderer does nothing for it.

**D3. The place is the one the root had when its step began.** A step that
takes its own root out of the tree and then throws is still reported with that
place in full, also when what it dropped stood further up than the root.

**D4. The report of a held mark names no element.** A mark belongs to none.

D1 and D2 are the owner's ruling. D3 and D4 are the agent's calls.

### Relation to existing entries

No entry is amended.

* genesis#a-step-that-throws-is-reported-and-buys-one-follow-up-frame: that a
  step is reported, and what frame follows, stand.
* genesis#a-caught-tree-error-is-reported-to-the-owner-at-the-end-of-the-call:
  the report is the same typed value, delivered at the same time.

### Consequences

* Good, because a consumer can give a failed paint to the part it came from.
* Bad, because a root that stands deep in the tree is named without the
  elements furthest above it, as with the error of a build.
* Bad, because the place is noted before every step, also before one that does
  not throw.

### Confirmation

`packages/tree/test/binding_error_reports_test.dart`. This entry is falsified
by the report of a step under a mounted render root that names no element, or
that names another root.
