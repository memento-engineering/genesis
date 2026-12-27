# Changelog

## 0.2.0-dev.3

- **Breaking:** an error thrown by a `build` shows as text in place of the part that failed, and is reported and no longer thrown to the caller. The rest of the stage is painted in the same frame. **Migration:** a caller that caught it overrides `reportError` on the `BuildOwner` it gives to the binding or the surface.
- **Breaking:** an error thrown by a layout, by a paint, by the output sink or by `onFrame` is reported too, and no longer leaves `attachRoot` or `pump`. Nothing is drawn in its place. **Migration:** receive it in the same override of `reportError`. A `catch` around `attachRoot` that took the tree down no longer runs for it.
- **Breaking:** a stage keeps only its last frame record, so its memory no longer grows with each frame. `StageElement.frames` and `StageRenderOwner.frames` are gone, and `lastFrame` takes their place on both. It is null until a frame was recorded. **Migration:** read `lastFrame` for the last record, and pass `onFrame: records.add` to the `Stage` to collect more in a list of your own. `onFrame` is not called for a frame whose sink threw: the record of that frame is only in `lastFrame`, until the next frame is recorded.
- Fix: a `Text`, the title of a `Box` and `CellGrid.putText` count, cut and place text by grapheme cluster, what a reader sees as one character. An emoji is never split, and a letter with a combining accent, a joined emoji or a CR LF pair takes one cell.
- Add `Cell.rest`, the code points of a cell's cluster after the first, and `Cell.text`, the whole cluster. `AnsiEncoder` and `CellGrid.frontToString` now write `Cell.text`; code that reads only `Cell.rune` sees the first code point.
- Add a dependency on `characters`.
- Require `genesis_tree ^0.7.0-dev.2`.

## 0.2.0-dev.2

- **Breaking:** a `Stage` is painted by the frames of a `TreeBinding` and no longer drives the frame itself. Mounting one on a bare `BuildOwner` throws a `StateError`. Write `TreeBinding().attachRoot(Stage(...))` in place of `BuildOwner().mountRoot(Stage(...))`, or `TreeBinding(owner: owner)` for an owner you made; read the `StageElement` from `binding.rootElement`; run a frame at once with `binding.pump()` in place of `owner.flush()`; take the tree down with `binding.dispose()`. Frame 0 is still painted when `attachRoot` returns.
- **Breaking:** when frame 0 throws, the error leaves `attachRoot` and the stage stays mounted; the mount used to be undone. **Migration:** call `binding.detachRoot()` or `binding.dispose()` in the `catch` to take the tree down.
- **Breaking:** `StageBinding` is gone, and so is the `binding` getter of an element. The surface and its records stay on `StageElement` (`grid`, `encoder`, `frames`, `flushCount`). To ask for a repaint or a relayout, call `markNeedsPaint()` or `markNeedsLayout()` on the `RenderRegion`.
- **Breaking:** this library no longer has a `RenderComponent` and a `RenderElement` of its own. Import both from `package:genesis_tree/rendering.dart`. A `RenderComponent` now also implements `createRenderObject`, and `updateRenderObject` when it has configuration to copy. A rebuild no longer repaints by itself: `updateRenderObject` calls `markNeedsPaint()` on the region, and `markNeedsLayout()` when the flow may change.
- **Breaking:** elements hold no geometry and do not paint. `rect`, `flowHeight`, `layout`, `performLayout`, `paint`, `paintSubtree`, `clearRect`, `markNeedsPaint` and `markNeedsLayout` moved from `RenderElement` to the new `RenderRegion`; `renderParent` is now `parent`, and `renderChildren` is now `regions`. A custom render element moves its layout and paint to a subclass of `RenderRegion`, which its component returns from `createRenderObject`.
- **Breaking:** `renderScopeFor`, `RenderParentLink`, `attachRenderParent`, `adoptRenderChild`, `dropRenderChild` and `attachBinding` are gone. A render element finds the region above it by itself. A custom container passes its child components straight to `updateChildren`, first in `mount` after `super.mount` and then in `performRebuild`, overrides `forgetChild` to drop a child from the list it holds, and no longer unmounts its children in `unmount`.
- **Breaking:** the children that `visitChildren` gives for a `StageElement` or a `BoxElement` are the elements of its child components, with no `InheritedElement` around each. Code that walks the element tree drops the step that looked through that wrapper.
- **Breaking:** the deprecated names `RenderSeed`, `RenderBranch`, `StageBranch`, `BoxBranch` and `TextBranch` are gone. Write `RenderComponent`, `RenderElement`, `StageElement`, `BoxElement` and `TextElement`.
- **Breaking:** a `Stage` inside another `Stage` throws a `StateError` in every build mode; it was an assertion. Use a `Box` for a region inside a stage.
- Add `RenderRegion`, the base of every render object of this library, with `RenderStage`, `RenderBox` and `RenderText`, which `Stage`, `Box` and `Text` create.
- Add `StageRenderOwner`, which holds the render tree, the grid and the frame records of one stage.
- Add support for several stages in one tree: one `TreeBinding` serves them all, and each writes to its own sink and keeps its own frame records.
- Add support for `GlobalKey`: a `Box`, a `Text` or a component above one that moves to another parent keeps its element and its region, and the cells it left are cleared.
- Fix: a repaint, relayout or rebuild requested while a frame is being produced (from a build, layout, paint, the output sink, or onFrame) now gets exactly one follow-up frame instead of waiting for an unrelated request; a frame pass that throws propagates its error, schedules nothing further, and leaves unpainted regions and a pending relayout queued for the next requested frame.
- Fix: a region is painted at most once per frame; a dirty region inside a dirty container is covered by the container's paint instead of being painted again, so a whole-tree repaint costs one paint per region instead of growing with tree depth. Frame records and emitted bytes are unchanged. A repaint a region asks for after its paint began still gets its follow-up frame.
- Require `genesis_tree ^0.7.0-dev.1`.

## 0.2.0-dev.1
- **Breaking:** render descendants now follow the canonical tree vocabulary: migrate `RenderSeed`/`RenderBranch` and `StageBranch`/`BoxBranch`/`TextBranch` to `RenderComponent`/`RenderElement` and `*Element`; migrate `RenderParentLink.branch` to `.element`. Deprecated aliases and the forwarding getter retain compatibility.

## 0.1.2

- Fix: a render container's internal child wrapper no longer reuses the child
  component's key, so a key-based lookup against the tree (e.g. resolving a
  component id to its branch) finds exactly one branch per id. Keyed reconcile
  is unchanged — the wrapper now carries a distinct, namespaced key internally.

## 0.1.1

- Docs: package documentation (README, dartdoc) made self-contained for pub.dev; no API changes.

## 0.1.0

- Initial release: the bare-VM cell/ANSI render-branch backend — Stage/Box/Text with double-buffered diff emission.

  Pre-1.0 and experimental; APIs may change before 1.0.
