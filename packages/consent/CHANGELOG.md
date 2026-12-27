# Changelog

## 0.2.0-dev.3

- Require `genesis_tree ^0.7.0-dev.2`, `genesis_dialogue ^0.2.0-dev.3` and `genesis_taxonomy ^0.2.0-dev.3`.

## 0.2.0-dev.2

- Fix: `ConsentRouter.apply` records a message that the tree took even when a `State.dispose` of a removed component then throws. The router used to keep routing on the message before it. The error still propagates.
- Docs: the README's `Actionable` example uses `StatefulComponent`, `StatefulElement` and `State` of `genesis_tree`, and the README says how to paint the routed tree with a `TreeBinding`.
- Require `genesis_tree ^0.7.0-dev.1`, `genesis_dialogue ^0.2.0-dev.2` and `genesis_taxonomy ^0.2.0-dev.2`.

## 0.2.0-dev.1
- **Breaking:** action routing now exposes and traverses canonical `Element` values; migrate `ConsentRouter.rootBranch` to `rootElement`. The deprecated forwarding getter remains, and routing gates, outcomes, and wire fields are unchanged.

## 0.1.1

- Docs: package documentation (README, dartdoc) made self-contained for pub.dev; corrected the README's `Actionable`-on-element dispatch example.
- Reworded an action-dispatch `StateError` message (text only; no behavior change).

## 0.1.0

- Initial release: the enforce/reject action substrate — hit-test the live tree against catalog affordances; enforce via the element Actionable seam or refuse with a structured, side-effect-free outcome.

  Pre-1.0 and experimental; APIs may change before 1.0.
