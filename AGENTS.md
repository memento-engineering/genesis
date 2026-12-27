# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on
this repo.

## Repo position

**genesis is the shared substrate** — the Seed/Branch/keyed-reconcile engine
extracted from Flutter, with the data renderer that ships beside it (package
`tree`), and the layers built on it. It owns the engine; its consumers own
their domains:

- `com.nicospencer/lenny` — the testing harness, via the data renderer of `tree`
- `engineering.memento/the_grid` — the platform SDK

Consumers wire in via sibling-checkout path dependencies during development,
switching to git refs/tags at stabilization (ADR-0001 Decision 8). Design
lineage: lenny ADR 0001 (declarative perception framework).

| Package (dir · pub name) | Contents |
|---|---|
| `packages/tree` · `genesis_tree` | the engine: `Seed` → `Branch`, `TreeContext` (separate handle), `TreeOwner`, keyed reconcile; plus the frame (`TreeBinding`), the render-tree base (`rendering.dart`) and the data renderer (`data.dart`) |
| `packages/taxonomy` · `genesis_taxonomy` | schema-first node catalog → a Dart factory registry **and** an LLM tool schema (codegen, one source of truth) |
| `packages/typesetting` · `genesis_typesetting` | a bare-VM cell/ANSI render backend — render-bearing tree vocabulary for a terminal A2UI renderer |
| `packages/dialogue` · `genesis_dialogue` | the A2UI v0.9 wire: the `updateComponents` codec, a receive-side surface that reconciles re-emissions by key, `action`-message parsing |
| `packages/consent` · `genesis_consent` | the enforce/reject action substrate: hit-tests an action against the live tree + catalog affordances, returns a structured outcome |
| `packages/tmux` · `genesis_tmux` | a zero-dependency, injection-safe tmux client for supervising long-lived agent panes (off-spine; depends only on `meta`) |

Plus `apps/console` · `genesis_console` (`publish_to: none`) — the terminal
driver app that renders an A2UI surface to a character grid and drives it from
natural language.

Naming scheme (register A16): pubspec names carry a `genesis_` prefix so we
never squat generic pub names; directories stay short; **no `Genesis*` type
prefixes** — `Seed`/`Branch` stay unprefixed. Package names are
human faculties/crafts/achievements, never agent-nouns (`typesetting`, not
`etcher`).

## THE REGISTER RULE

This repository keeps a decision register in `docs/decisions/`: run `decisions prime` before deciding
or changing anything.

Decisions land directly as entries in the decision register
([`docs/decisions/`](docs/decisions/)), per the format specified by
`engineering.memento/decisions`'s `SPEC.md` — which now carries the rule the
retired `ADR-0000` register-rule document used to state.

The register captures decisions an AI makes **autonomously** — with no human
in the loop (an unattended agent run). If you (an AI agent) make such an API,
naming, or semantic call that is not already covered by an accepted entry,
file it as a new register entry. Per SPEC.md: "Entries are born `accepted`.
This profile never uses `proposed`." A decision reached collaboratively with
Nico is filed the same way, `status: accepted`, with Nico in
`decision-makers`. A later challenge to a filed entry is not an edit to that
entry — it runs through SPEC.md's docket, "the human-agent ratification
event," which "produces a worksheet — one row per decision needing a force
change — and the dispositions are themselves entries with the human in
`decision-makers`." Only the decisions verbs (`decisions lint` / `decisions
obsolete` / `decisions update` / `decisions vacate`) write the register —
never hand-edit an entry's front matter.

## Build & test

`dart pub get` at the repo root resolves the whole pub workspace (root
`pubspec.yaml` lists the workspace members; packages use
`resolution: workspace`).

Install Melos once, globally:

```bash
dart pub global activate melos
```

Then, from the repo root:

```bash
dart pub get        # Resolve the workspace
melos run test      # Run all tests (pure-Dart packages today)
melos run analyze   # dart analyze on the workspace
melos run format    # Check formatting (fails if files need changes)
melos run           # List all available scripts
```

Melos config is embedded in the root `pubspec.yaml` (no separate
`melos.yaml`). The `test` script is structured so a `test:flutter` step slots
in beside `test:dart` when Flutter packages join the workspace; today the
workspace is pure Dart.

## Publishing

**`docs/publishing.md` is the law** — people consume these packages now. In
short: pre-publish gates (workspace green; the internal-refs scrub over
everything the archive ships — README, CHANGELOG, `lib/` dartdoc, `example/`;
no working docs inside `packages/<p>/`; committed bump + CHANGELOG; clean
`--dry-run`), pre-1.0 version discipline (**breaking → minor bump**, additive/
fix/docs → patch; interface-member additions are breaking), dependency-order
publishing under the `memento.engineering` verified publisher, then tag
`<pub-name>-v<version>` and push.

## Conventions (ADR-0001 Decision 7 — the memento house set)

- **Lints:** the shared `analysis_options.yaml` shape — `strict-casts` /
  `strict-inference` / `strict-raw-types`; `prefer_single_quotes`,
  `sort_pub_dependencies`, `unawaited_futures`, `avoid_print`. Packages
  include the root file; do not fork per-package rules.
- **Types:** freezed sealed unions with `json_serializable` codecs (when
  codegen lands per ADR-0002); **exhaustive `switch` expressions as house
  style**, compiler-checked.
- **API hygiene:** doc comments on all public API; no `print` in lib code.
- **Testing discipline:** Fakes, not mocks; state-transition assertions;
  offline unit tests.
- **Reactive helpers:** Riverpod stays a *consumer* choice — the `tree` core
  is its own owner/sink (ADR-0001 Decision 7 caveat).
- **Terminology (register A21):** never "plugin" in memento.engineering code,
  docs, or names — the seam word is **extension** (e.g. `CatalogExtension`).
  "Plugin" is reserved for third-party artifacts named that way by their own
  ecosystems (e.g. Flutter platform-channel plugins).
- **Fixtures (register A22):** do not invent a data vocabulary for fixtures —
  tests and demos take `Node`, `Field` and `Sequence` from
  `package:genesis_tree/data.dart`.
- **Branch purity (ADR-0001 D3, register A31):** `Branch` stays identity +
  keyed reconcile + dirtiness + one abstract rebuild hook. Never add
  render/gesture/`addPostFrameCallback`/timer/listener machinery to `Branch` —
  build, state, effects, and scheduling live in composition subclasses
  (`ComponentBranch`/`State`/`Sprout`) or domains. The base carries two
  sanctioned exceptions: inherited-value propagation (a structural query,
  lazily allocated), and the element lifecycle (`deactivate`, `activate`,
  `deactivateChild`, `forgetChild`), which lets an element move by a
  `GlobalKey` (`genesis#element-takes-flutters-inactive-lifecycle`).
  The seam word from spike 5 holds: actions live on the element, not in `tree`.
- **Render tree (`genesis#the-render-tree-is-a-third-tree-that-only-shows`):**
  what is shown is a third tree of `RenderObject`s that only shows. A renderer
  subclasses the base in `package:genesis_tree/rendering.dart`; `Element` and
  `BuildOwner` import nothing of it. No build reads a render object, and a
  render object holds no resource. A `TreeBinding` drives the frame (build,
  render, paint), so a renderer's root never claims `BuildOwner.onNeedsFlush`.
  A step or a held mark that throws is reported, and a frame that reported
  schedules at most one more, for what was marked during it. A build that
  throws is held at its element, a stand-in takes the place of its child, and
  the frame renders and paints. The renderer above chooses the stand-in through
  `RenderOwner.buildErrorComponent`; with none above it is an
  `ErrorComponent`. An error that no element holds is reported by the flush.
  Never add a retry, and a renderer reports work it still owes through
  `RenderOwner.needsPaint`
  (`genesis#the-renderer-says-what-stands-in-place-of-a-failed-subtree`,
  `genesis#typesetting-split-build-calls-made-without-the-owner`,
  `genesis#a-step-that-throws-is-reported-and-buys-one-follow-up-frame`,
  `genesis#a-build-that-throws-is-held-at-its-element`).
- **Element lifecycle (`genesis#element-takes-flutters-inactive-lifecycle`):**
  reconcile deactivates what it drops and the end of the flush unmounts it. An
  element that owns children drops one with `deactivateChild`, overrides
  `forgetChild`, and never unmounts its children in `unmount`. A new element
  with exactly one child and no render object holds errors through the shared
  `HoldingElementMixin`, and never with a try of its own. A hook gets no try:
  its error rises to the element above
  (`genesis#a-build-that-throws-is-held-at-its-element`). A test that drives
  an element by hand calls `owner.finalizeTree()` before it asserts a disposal.
- **Kept handles
  (`genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal`):**
  a `State` that keeps something from its context takes it with `watch` in
  `didChangeDependencies` and calls the stored handle from `dispose`; `read`
  is for a call made now. Nothing is looked up from `dispose`.
- **Drivers
  (`genesis#build-owner-entry-points-refuse-re-entry-and-announce-once`):**
  `flush`, `finalizeTree` and `unmountRoot` are never called from a build or
  a disposal, and an `onNeedsFlush` callback schedules its flush. A driver
  that gives up a flush it scheduled assigns its callback again, and reads
  `BuildOwner.needsFlush` to learn whether a flush is owed.

## Where things live

- `docs/decisions/` — the decision register: every accepted entry, including
  the six foundational ones — foundations, schema-first codegen, A2UI wire
  format, render backends, projection/action substrate, pull-free build. Read
  the foundations entry before changing anything structural.
- `packages/` — the published packages (`foundation`, `tree`, `taxonomy`,
  `typesetting`, `dialogue`, `consent`, `tmux`, `lint`); `apps/`
  holds the `console` driver app (`genesis_console`, `publish_to: none`).
- `docs/evidence/` — durable evidence artifacts (spike results, conformance
  ledgers) backing register entries and ADRs.
