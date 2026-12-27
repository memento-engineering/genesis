# Changelog

## 0.2.0-dev.3

- **Breaking:** `mount` and `apply` return for a build that threw, and the caller's owner has the report. A stand-in is where that build failed, and `appliedMessage` is the new message. An error that reaches the root with no component on the way to hold it is still thrown. **Migration:** a caller that caught the error around `mount` or `apply` overrides `reportError` on the `BuildOwner` it gives to the binding or the surface.
- **Breaking:** `apply` also returns when the `State.dispose` of a removed id throws, and the caller's owner has the report. **Migration:** receive it in the same override of `reportError`.
- Require `genesis_tree ^0.7.0-dev.2` and `genesis_taxonomy ^0.2.0-dev.3`.

## 0.2.0-dev.2

- **Breaking:** `DialogueSurface.apply` no longer unmounts removed ids before it returns when an element still waits for a rebuild after the update. They are out of the tree at once, and the flush that does that rebuild unmounts them. In every other case they are unmounted before `apply` returns, as before. **Migration:** call `surface.owner.flush()`, or `binding.pump()` with a binding, after `apply` where their `State.dispose` must have run.
- Add `DialogueSurface.binding`, an optional `TreeBinding` that the surface mounts its tree through: `DialogueSurface(registry: registry, binding: TreeBinding())`. The first frame has run when `mount` returns. A tree that holds the root of a renderer, such as a `Stage` of `genesis_typesetting`, needs it: such a tree no longer mounts on a bare `BuildOwner`. Leave `owner` out, or pass `binding.owner`; another owner throws an `ArgumentError`.
- Add `DialogueSurface.appliedMessage`, the message the mounted tree was last built from. Read it when `apply` throws to see whether the tree took the message.
- Fix: when a `State.dispose` of a removed id throws from `DialogueSurface.apply`, `surfaceId` now describes the message the tree took. The error still propagates.
- Require `genesis_tree ^0.7.0-dev.1` and `genesis_taxonomy ^0.2.0-dev.2`.

## 0.2.0-dev.1
- **Breaking:** `DialogueSurface` now owns a `BuildOwner`, reconciles `Component`/`Element` values through `buildComponentTree`, and exposes `rootElement`; migrate `rootBranch` to `rootElement`. The deprecated forwarding getter remains, and A2UI fields and reconcile semantics are unchanged.

## 0.1.2

- `DialogueSurface.apply` verifies root compatibility itself and **release builds now enforce** it: a message whose root component id resolves to a different component type throws `StateError` before the mounted tree is touched, instead of relying on a stripped assertion. Surface metadata (`surfaceId`) is committed only after the root update succeeds, so a failed apply no longer leaves the surface describing a message its tree never took. No API change.

## 0.1.1

- Docs: package documentation (README, dartdoc) made self-contained for pub.dev; no API changes.

## 0.1.0

- Initial release: the A2UI v0.9 wire — the updateComponents codec, the receive-side DialogueSurface (reconcile by key), and action-message parsing.

  Pre-1.0 and experimental; APIs may change before 1.0.
