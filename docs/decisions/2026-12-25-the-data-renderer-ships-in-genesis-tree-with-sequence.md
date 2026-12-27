---
status: accepted
date: 2026-12-25
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "the-data-renderer-ships-in-genesis-tree-with-sequence"
  surfaces:
    - "packages/tree/lib/data.dart"
    - "packages/tree/lib/src/data_renderer.dart"
    - "packages/tree/lib/src/data_painters.dart"
  obsoletes: []
  updates:
    - "a22-expression-row-tests-consume-genesis-perception-no-reinv"
  obsoleted-by: null
  updated-by:
    - a-document-tells-its-painter-what-changed
    - genesis-perception-is-retired
    - json-data-shows-what-json-encode-takes-as-node-sequence-and-field
  bead: "genesis-5vo"
  legacy-id: null
---

# The data renderer ships in genesis_tree: perception's vocabulary with Sequence, and formatters as its painters

Without this entry: A later change would make a package depend on the measurement domain to print structured state, or would fold a list into a map by name.

## Context and Problem Statement

`genesis_perception` has a data vocabulary, `Node` and `Field`, and every
other package's tests use it as their fixture
(genesis#a22-expression-row-tests-consume-genesis-perception-no-reinv). A
program that only wants to print structured state, such as a command that
reports what a service holds, had to depend on the measurement domain to get
it. Perception also folds a node's children into a map by name, so two
children of one name leave one entry, and a list of steps cannot be shown.

The owner ruled on this in the design session of bead genesis-l71 (Nico
Spencer, 2026-12-24), and bead genesis-5vo built it.

## Decision Outcome

**D1. The data renderer ships in `genesis_tree`.** It is exported by
`package:genesis_tree/data.dart`, as an optional default renderer and as a
test surface: a test mounts a tree and compares the document it formats to.
Nothing in the spine or in `rendering.dart` imports it.

**D2. The vocabulary is perception's, with `Sequence` added.** `Node(name,
children)` is a named group, `Field(name, value)` is a named scalar and
`Sequence(name, children)` is a named, ordered list. Their render objects are
`RenderNode`, `RenderField` and `RenderSequence`, the three cases of the
sealed `RenderData`. `Report(child, onPaint)` is the root of one data tree.

**D3. A formatter is the data renderer's painter.** `Formatter.format(root,
out)` reads a data render tree and nothing else: no element, no context and
no clock. The same tree gives the same output, written to the sink it is
handed. JSON, markdown and XML formatters ship with the renderer.

**D4. When a document is printed is not the renderer's call.** `Report`
hands the root to `onPaint` in each frame in which its tree changed. Whether
a command prints once or on every frame belongs to the code that mounts the
report.

**D5. It is a fixture vocabulary too.** A test in this repository may take
its `Node` and `Field` from `package:genesis_tree/data.dart` as well as from
`genesis_perception`. The rule of
genesis#a22-expression-row-tests-consume-genesis-perception-no-reinv that no
package invents a fixture vocabulary of its own stays.

### Consequences

* Good, because a package can show structured state, and test against it,
  with no dependency on the measurement domain.
* Good, because a list is a list in every format.
* Bad, because two packages declare `Node` and `Field` until perception
  moves onto this renderer; a file that imports both hides one.

### Confirmation

`packages/tree/test/data_renderer_test.dart` and
`packages/tree/test/formatter_test.dart`.
