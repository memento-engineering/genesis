# genesis_typesetting

A cell/terminal render backend on the render tree of
[`genesis_tree`](https://pub.dev/packages/genesis_tree). `Stage`, `Box` and
`Text` are render components. Each creates a render object, a region of a
double-buffered character grid, which holds its own `Rect` and paints its own
cells. In each frame of a `TreeBinding`, a stage paints the regions that
changed and writes the difference to its sink as ANSI.

The layers mirror Flutter's widget → element → render object pipeline:

| genesis_typesetting | Flutter | What it is |
|---|---|---|
| `Stage`, `Box`, `Text` (`RenderComponent`) | `RenderObjectWidget` | immutable configuration |
| `StageElement`, `BoxElement`, `TextElement` (`RenderElement`) | `RenderObjectElement` | mounted node: creates, updates and attaches the render object, and reconciles children; holds no geometry |
| `RenderStage`, `RenderBox`, `RenderText` (base `RenderRegion`) | `RenderView`, `RenderBox`, `RenderParagraph` (base `RenderObject`) | owns geometry (`rect`) and paint |
| `StageRenderOwner` | `PipelineOwner` | holds one stage's render tree, grid, dirty regions and last frame record |
| `TreeBinding` (package `genesis_tree`) | the scheduler and rendering bindings | runs each frame: build, render, paint |
| `BuildOwner` (package `genesis_tree`) | `BuildOwner` | dirty set and depth-ordered flush |
| `markNeedsPaint` | `RenderObject.markNeedsPaint` | adds the region to its stage's dirty set; there are no repaint boundaries, because the grid is one surface |

## The vocabulary (v1: render components, not a widget library)

| Component | Render object | Role |
|---|---|---|
| `Stage(width, height, sink, children, onFrame?)` | `RenderStage` | the root of a surface; stacks its child regions top to bottom, full width |
| `Box(title, children, accent?)` | `RenderBox` | titled bordered region; stacks its child regions as lines inside the border |
| `Text(content)` | `RenderText` | one line: a glyph run or a name-value readout |

Underneath is the cell core: `Cell` / `CellChange` (value equality),
`CellGrid` (double buffer; `swap()` returns the minimal change list) and
`AnsiEncoder` (`ESC[row;colH` addressing, SGR only on style transitions,
horizontal-run batching, one trailing reset; write-only, safe in pipes and CI).

## Mounting a stage

A stage is mounted through a `TreeBinding`. Mounting one on a bare
`BuildOwner` throws a `StateError`.

```dart
import 'dart:async';
import 'dart:io';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';

void main() {
  final events = StreamController<int>();
  final binding = TreeBinding();
  binding.attachRoot(
    Stage(
      width: 80,
      height: 24,
      sink: stdout,
      children: [
        Watch<int>(
          events.stream,
          (count) => Box(title: 'ticker', children: [Text('count: $count')]),
          initialValue: 0,
        ),
      ],
    ),
  );
  // Frame 0 is painted. A change paints in the next frame.
  events.add(1);
}
```

After an event, the binding schedules a frame in a microtask. The frame builds
the dirty elements, brings the render tree up to date, lays the regions out
again if the flow changed shape, paints the dirty regions parent first, swaps
the buffers and writes the ANSI payload to the sink. `binding.pump()` runs a
frame at once. `binding.dispose()` takes the tree down.

A repaint or relayout requested while a stage paints (by a painter, the sink or
`onFrame`) is served by one follow-up frame.

### Several stages in one tree

A stage need not be the root component. It can stand below providers and other
components, and one binding serves any number of stages, each with its own
sink, render tree and frame record. A stage with nothing to paint writes and
records nothing in that frame. A stage cannot stand inside another stage.

```dart
class Surfaces extends MultiChildComponent {
  const Surfaces({super.children});
}

void mountBoth(Sink<List<int>> main, Sink<List<int>> side) {
  TreeBinding().attachRoot(
    Surfaces(
      children: [
        Stage(width: 80, height: 24, sink: main, children: const [
          Text('main'),
        ]),
        Stage(width: 30, height: 10, sink: side, children: const [
          Text('side'),
        ]),
      ],
    ),
  );
}
```

### Frame records

Each frame a stage paints is recorded as a `FrameRecord`: the list
`BuildOwner.flush()` returned, the repainted rects, the cell changes and the
bytes. A frame with no changed cells is recorded and not written to the sink.

A stage keeps only its last record, in `StageElement.lastFrame`, which is null
until a frame was recorded. When the stage is the root component, the element
is `binding.rootElement`. To collect more records, pass `onFrame` the `add` of
a list:

```dart
final records = <FrameRecord>[];
final binding = TreeBinding()
  ..attachRoot(
    Stage(width: 80, height: 24, sink: stdout, onFrame: records.add),
  );
final last = (binding.rootElement! as StageElement).lastFrame;
```

`onFrame` is not called for a frame whose sink threw. The record of that frame
is in `lastFrame` until the next frame is recorded.

An error thrown by a layout, a painter, the sink or `onFrame` is reported once
to `BuildOwner.reportError`, and `pump()` returns. The frame schedules at most
one follow-up frame, for what was marked while it ran, and a follow-up that
reports an error too schedules none. Nothing is retried by itself. The regions
a frame did not reach stay dirty and are painted by the next frame that runs:
the next change asks for one, and so does `binding.scheduleFrame()`.

A component whose build throws shows one line of text in place of what it built
before: the context and the message of the error, such as
`building Counter#4: Bad state: no value`, cut to the width. The error is
reported to `BuildOwner.reportError`, `pump()` returns, and the rest of the
stage is drawn in that frame. Its next build that returns shows the component
again.

The stage is write-only. Screen setup and teardown (clearing, parking the
cursor) belong to the embedder.

## The render tree

The render tree comes from `package:genesis_tree/rendering.dart`. A region's
children are the regions of the nearest render elements beneath its element, in
element order. `Watch`, stateless, inherited and multi-child components can
stand between them, as component widgets stand between `RenderObjectWidget`s.
This includes a component deep in the tree that rebuilds and replaces its
render child.

A removed region is not laid out or painted again, and the cells it held are
cleared. A render element moved by a `GlobalKey` keeps its element and its
render object, which attaches beneath the region above its new place.

## Geometry: dart:ui-shaped, VM-pure

`Rect` is integer cell-space with its API modeled on `dart:ui` naming
(`Rect.fromLTWH`, `left`/`top`/`width`/`height`, `right`/`bottom`,
`contains`, `Rect.zero`) so typesetting geometry reads like Flutter render
geometry. It does **not** import `dart:ui`: that library is engine-only and
unavailable on the bare Dart VM, which is exactly where this backend must
run (no engine, no Skia). A windowed (Flutter) render backend would use the
real `dart:ui.Rect`; a conformance oracle bridges the two. Divergence:
coordinates are `int` cells and `right`/`bottom` are exclusive bounds.

## Layout v1: minimal flow (no constraints protocol yet)

The stage stacks its child regions top to bottom, full width. A box stacks its
child regions as lines inside the border (one-cell frame, one cell of padding
left and right). A child reports the rows it takes (`flowHeight`) and the parent
assigns rects from the top down (`layout` / `performLayout`). This is placement,
not negotiation: there is no constraints-down, sizes-up protocol. Relayout
starts at the stage and runs when something may have changed shape. A relayout
that moves no rect paints nothing extra; one that does repaints the stage so
that vacated cells are cleared (the double buffer keeps the output minimal
either way).

## Per-frame economy

A 40×12 grid (480 cells), where a full redraw by the same encoder costs 1049
bytes per frame:

```text
5 ticker events + 1 feed event:
  per-frame changed cells = [2, 2, 2, 6, 7, 6]
  per-frame ANSI bytes    = [24, 24, 24, 28, 29, 21]
```

Every update frame is under 1.5% of the grid and under 3% of a full redraw.
In the demo (44×12, full redraw 1297 bytes per frame), frame 0 paints the scene
in 1236 bytes and the 10 scripted update frames total **268 bytes** (0 to 38
each; the duplicate event costs 0), against 12970 for 10 full redraws, about
48 times less on a very small scene. The output depends on what changed, so the
ratio grows with the size of the scene.

In this scene one event costs one frame, the changed cells stay inside the rect
of the region that changed, a static subtree is never rebuilt or repainted, and
an identical value repaints but writes 0 bytes.

## Domain composition

The library knows no domain node types. The tests and the demo use
the `Node` and `Field` of `package:genesis_tree/data.dart` and map them to
render components with a stateless adapter:
`Node('ticker', children: [Field('count', 3)])` becomes
`Box(title: 'ticker', children: [Text('count: 3')])`, the way widgets compose
`RenderObjectWidget`s.

## Run

These commands run from a checkout of the repository.

```bash
dart test                                        # property + render suites
dart run tool/demo.dart --demo                   # real ANSI, live terminal
dart run tool/demo.dart --demo > /tmp/demo.ansi  # pipe-safe, exits 0
dart run tool/print_snapshots.dart               # regenerate test snapshots
```

## Deferred backlog (deliberately not implemented)

- **Constraints layout** — a constraints-down/sizes-up protocol (and with
  it relayout boundaries, flex, overflow). v1 is minimal flow only.
- **Input handling / raw mode** — this surface is write-only.
- **Resize / terminal-size detection** — fixed W×H; no `ESC[?…` queries by
  design (pipe-safety). A `Stage`'s grid is fixed at mount.
- **Two-column characters** — one grapheme cluster takes one cell, even for a
  character the terminal shows two columns wide (most emoji, East Asian wide
  characters). Only this width is deferred.
- **Scroll-region optimizations** (`ESC[S` etc.) — the diff is per-cell;
  scrolling a pane changes every cell in it.
- **Truecolor** (`38;2;r;g;b`) — 256-color only today; trivial extension.
