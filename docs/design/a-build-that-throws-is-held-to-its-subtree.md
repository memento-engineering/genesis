# A build that throws is held to its subtree and reported

**Status:** draft for the owner's approval. Nothing is built from it until he approves it.
**Bead:** genesis-h23.
**Date:** 2026-12-26.
**Author:** drafted by an AI with Nico Spencer in the design session of 2026-12-26. His rulings
are listed in section 1. Everything else is a proposal, and section 13 lists the proposals that
no ruling covers.
**Read against:**

| What | Version | Commit |
|---|---|---|
| genesis, branch `feature/render-tree` | `genesis_tree` 0.6.1 | `3e6186a`. The owner said on 2026-12-26 that the landing of this branch "is be reworked a bit, internally", so it may move under this design. |
| Flutter | 3.50.3 | framework `493b58a7f99`, the local SDK |
| jaspr | | `7f272ef` (github.com/schultek/jaspr) |
| grid | | `main` at `b08fa814` |
| lenny | | `main` at `1640973` |

All were read on 2026-12-26. File and line references to genesis are to `packages/tree/lib/src/`
on `feature/render-tree`. References to Flutter are to `packages/flutter/lib/src/`, and to jaspr
to `packages/jaspr/lib/src/`.

The sample code is a sketch. None of it has been compiled.

---

## 1. What is ruled

The direction was ruled before this session, in the design session of genesis-26p on
2026-12-26: "Right, i'd rather an error bork the subtree and get an diagnostics report, as
flutter does."

In this session nine questions were put to the owner, each with one recommendation and one
alternative. His answer, whole: "Q1. The flutter route / Q2-9. Ok".

| # | Question | Ruling | His words |
|---|---|---|---|
| Q1 | Where is an error held? | Flutter's route, exactly. A `build()` that throws is held at the element that threw. A hook that throws has no try of its own and rises to the nearest ancestor that holds. | "The flutter route" |
| Q2 | Where does the report go? | A method on `BuildOwner` that a subclass overrides. The default hands the error to the zone as uncaught. `pump` and `flush` stop throwing for these errors. | "Ok" |
| Q3 | What stands in place of the subtree? | The nearest render root above says, through a protected hook on the renderer and not a callback. With no renderer above, an empty component. | "Ok" |
| Q4 | Does anything retry? | No. The error stays until an ordinary rebuild, which mounts the subtree fresh. | "Ok" |
| Q5 | A render or paint step that throws? | The same route: reported, the other renderers get their turn, nothing is drawn in its place, and the frame schedules no follow-up by itself. | "Ok" |
| Q6 | A `dispose` or `deactivate` that throws? | Every unmount that is owed still runs, and each error is reported. | "Ok" |
| Q7 | The framework's own refusals thrown inside a build? | The same route: held and reported. | "Ok" |
| Q8 | A root that fails to mount? | `mountRoot` still throws and unwinds, as today. | "Ok" |
| Q9 | The names and the report's shape? | `ErrorComponent` for `ErrorWidget`, `TreeErrorDetails` for `FlutterErrorDetails`, built on the typed diagnostics properties `genesis_foundation` already has. | "Ok" |

Q1 is the alternative that was put to him, not the recommendation, which was to hold a hook's
error at the element's own slot in its parent.

## 2. What happens today

One build that throws costs the whole binding its frame.

- `BuildOwner.flush` rethrows the first error of its build pass and does not finalize
  (`build_owner.dart:923-976`).
- `TreeBinding.pump` keeps the first error of the frame and rethrows it when the frame is over.
  When the build step threw, no renderer is brought up to date or painted, and the frame
  schedules no other (`binding.dart:305-402`).
- An element whose rebuild threw is marked (`_buildFailed`, `element.dart:271`), and the owner
  keeps a list of elements above it to build again once it returns (`build_owner.dart:119`,
  `:628-647`, `:933-968`). Nothing builds the element that threw again by itself.
- There is no component that stands in for an error, no type that describes one, and no place
  to report one to.

Three entries of the register record these rules:
`genesis#a-failed-build-leaves-no-element-unheld-and-is-finished`,
`genesis#render-tree-and-binding-build-calls-made-without-the-owner` and
`genesis#typesetting-split-build-calls-made-without-the-owner`. All three name an agent as
their only decision-maker.

What it costs, as recorded on the bead:

- A probe with two parts in one tree, one of which throws on each rebuild: each `pump` threw
  and the other part's document stayed at its first value.
- While builds keep throwing, no paint step runs, so a document that is past its first paint
  keeps every render object each failed build mounted: 20 after one throwing frame, 20,000
  after a thousand, for 20 new fields a frame.
- lenny isolates a failing extension with a `try` around each one
  (`packages/leonard_flutter/lib/src/binding/leonard_binding.dart:716-743`).

## 3. What Flutter does

**A build is held at the element that threw.** `ComponentElement.performRebuild` has two tries
(`widgets/framework.dart:5826-5878`):

```dart
    try {
      ...
      built = build();
      ...
    } catch (e, stack) {
      _debugDoingBuild = false;
      built = ErrorWidget.builder(
        _reportException(
          ErrorDescription('building $this'),
          e,
          stack,
          informationCollector: () => <DiagnosticsNode>[
            if (kDebugMode) DiagnosticsDebugCreator(DebugCreator(this)),
          ],
        ),
      );
    } finally {
      // We delay marking the element as clean until after calling build() so
      // that attempts to markNeedsBuild() during build() will be ignored.
      super.performRebuild(); // clears the "dirty" flag
    }
    try {
      _child = updateChild(_child, built, slot);
      assert(_child != null);
    } catch (e, stack) {
      built = ErrorWidget.builder(
        _reportException(
          ErrorDescription('building $this'),
          ...
        ),
      );
      // _Make sure the old child subtree are deactivated and disposed.
      try {
        _child?.deactivate();
      } catch (_) {}
      _child = updateChild(null, built, slot);
    }
```

Every element that is not a render object element has these tries: `abstract class
ProxyElement extends ComponentElement` (`:6153`), so an inherited element has them too.

**A hook is not held at its own element.** `StatefulElement._firstBuild` calls
`state.initState()` and `state.didChangeDependencies()` with no try (`:5965-5992`), and
`StatefulElement.performRebuild` calls `state.didChangeDependencies()` before
`super.performRebuild()` (`:5994-6001`). `updateChild` and `updateChildren` have no try
(`:4000-4093`, `:4143-4326`). `inflateWidget` cleans up and rethrows (`:4597-4614`):

```dart
      } catch (_) {
        // Attempt to do some clean-up if activation or mount fails
        // to leave tree in a reasonable state.
        _deactivateFailedChildSilently(newChild);
        rethrow;
      }
```

So the error rises to the nearest ancestor whose `updateChild` call is inside the second try
above, and that ancestor loses its whole child. A multi-child render object element catches
nothing, so the siblings of the element that threw go with it.

**The dirty queue catches what is left.** `BuildScope._tryRebuild` (`:2767-2779`):

```dart
    try {
      element.rebuild();
    } catch (e, stack) {
      _reportException(
        ErrorDescription('while rebuilding dirty elements'),
        e,
        stack,
        informationCollector: () => <DiagnosticsNode>[
          if (kDebugMode) DiagnosticsDebugCreator(DebugCreator(element)),
          element.describeElement('The element being rebuilt at the time was'),
        ],
      );
    }
```

It puts nothing in place, and the loop goes on to the next dirty element.

**Nothing retries.** The dirty flag is cleared, and no catch schedules anything. The next
ordinary rebuild replaces the error widget.

**The report is one static.** `FlutterError.reportError` is `onError?.call(details);`
(`foundation/assertions.dart:1193-1195`), and `static FlutterExceptionHandler? onError =
presentError;` (`:942`), which dumps to the console. Its doc: "If the error handler throws an
exception, it will not be caught by the Flutter framework." None of the build, layout or paint
catches rethrows.

**Layout and paint are reported and nothing stands in their place.**
`RenderObject._paintWithContext` (`rendering/object.dart:3582-3591`):

```dart
    try {
      paint(context, offset);
      ...
    } catch (e, stack) {
      _reportException('paint', e, stack);
    }
```

**Unmounting.** `finalizeTree` catches around the unmounts and reports "while finalizing the
widget tree" (`widgets/framework.dart:3453-3462`), with the comment "Catching the exception
directly to avoid activating the ErrorWidget. Since the tree is in a broken state, adding the
ErrorWidget would cause more exceptions."

**The root.** "No error widget possible here since it wouldn't have a view to render into."
(`widgets/binding.dart:2103-2117`).

**In a test.** `TestWidgetsFlutterBinding` replaces `FlutterError.onError`; `takeException()`
claims an error a test expected, and an error nobody claimed fails the test
(`packages/flutter_test/lib/src/binding.dart:1787-1811`, `:1627-1646`, `:1727-1731`).

**jaspr** has the first try only (`framework/buildable_element.dart:38-80`). Its catch builds a
fixed red `div` and calls `binding.reportBuildError`, under the comment "TODO: implement
actual error handling". It has no component to configure, and its test binding writes the
error to stderr.

## 4. Where an error is held (Q1, Q4, Q7)

### 4.1 An element that holds

An element **holds** when it has exactly one child and is not a render element. On the branch
these are `BuildableElement` (`buildable_element.dart:13`) with `StatelessElement`,
`StatefulElement` and `HookElement`; `InheritedElement` (`inherited.dart:54`); and `NestElement`
and `_NestHookElement` (`single_child.dart:278`, `:376`). They are the counterparts of Flutter's
`ComponentElement`, which `Nested`'s elements and every inherited element are.

A `RenderElement` and a `MultiChildElement` (`multi_child.dart:63`) do not hold, as Flutter's
render object elements do not.

A holding element reconciles its child inside a try. A `BuildableElement` also calls `build`
inside one:

```dart
  @override
  void performRebuild() {
    Component built;
    try {
      built = build(context);
    } catch (error, stack) {
      built = _errorComponentFor(error, stack);     // reports, section 5
    }
    try {
      _child = updateChild(_child, built, 0);
    } catch (error, stack) {
      built = _errorComponentFor(error, stack);
      _dropChildAfterFailure();
      _child = updateChild(null, built, 0);         // inside no try
    }
  }
```

- The element that threw stays, with its `State`. Its child is replaced.
- `_dropChildAfterFailure` deactivates the child the element still holds, if any, and hands it
  to the owner, which unmounts it when the flush ends. A `deactivate` that throws on the way
  is dropped, as `_letGo` drops it today (`element.dart:674-685`): the error that led here is
  the one reported. Flutter calls `_child?.deactivate()` there and never hands the old child
  to its inactive set; genesis uses its own path so that every `State` beneath is disposed.
- Mounting the error component is inside no try, as in Flutter. If it throws, the error rises
  to the next element that holds.

This is the whole of Q7 as well: a refusal the framework throws inside a build, such as
`setState` during a build, is thrown inside one of these tries and takes the same route.

### 4.2 A hook that throws rises

`initState` and `didChangeDependencies` get no try (`stateful.dart:147-166`). An error from one
of them leaves `performRebuild`, and from there:

- **At a mount.** `_inflate` lets the mounting element go and unregisters its global key
  (`element.dart:660-668`), `updateChild` has its caller forget a child it dropped
  (`:611-619`), and a multi-child element settles its list (`_settleFailedReconcile`, `:841`).
  These are D1 to D3 of `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished`,
  and they stay: they are what Flutter's `_deactivateFailedChildSilently` does. The error then
  reaches the second try of the nearest holding element above, which replaces its whole child.
- **At a rebuild from the dirty queue.** Nothing above is building. The flush loop catches it
  (4.3).

`didChangeDependencies` stays owed when it throws: the flag is cleared after the call returns,
where today it is cleared before (`stateful.dart:159-160`). Flutter orders it the same way
(`widgets/framework.dart:5996-5998`). genesis clears the dirty flag before the rebuild
(`element.dart:208`), so the element is clean afterwards and the next change of a dependency
marks it again. Flutter clears its flag after, and an element whose hook threw there stays
dirty and is not scheduled again; genesis does not have that fault.

### 4.3 The flush loop catches what is left

`BuildOwner.flush` calls `element.rebuild()` for each dirty element inside a try. An error
that reaches it is reported, nothing is put in place, and the loop goes on to the next dirty
element. What reaches it:

- a hook of the dirty element itself, as in 4.2;
- a child's mount beneath a dirty element that does not hold, with no holding element between
  them;
- the error component failing to mount under the topmost element that holds.

The element that was rebuilding stays in the tree as far as it got. It keeps `_buildFailed`,
so a reconcile does not skip it for carrying an identical component (`element.dart:599`,
`:646`), and it builds again at the next ordinary rebuild.

**A flush always finishes.** It builds every dirty element and then finalizes. This replaces
D5 of the failed-build entry, "A flush that throws does not finalize".

A flush still throws when `reportError` throws (section 5), and for a root that fails to mount
(section 8).

### 4.4 Nothing retries (Q4)

An error component stays until its holder is rebuilt for an ordinary reason: its parent gives
it a new component, a dependency changes, or its state calls `setState`. That rebuild calls
`build` again; when it returns, the error component is replaced and the subtree is mounted
fresh. No state beneath an error survives it.

Removed: the owner's list of failed builds to finish and what feeds it (`_retries`,
`retryFailedBuild`, `_fileRetries`, `build_owner.dart:119`, `:628-647`), the passes of a flush
that serve it (`:933-946`), and `Element._retryFailedAncestors`, `_failedAbove` and
`_topFailedFrom` (`element.dart:223-262`). They finish the builds of elements above one that
threw. After 4.1 those elements are either the holder, whose build returned, or beneath it and
out of the tree.

Kept: `_buildFailed` as the guard of 4.3.

### 4.5 Global keys

The failed-build entry has four clauses about a global key and a build that throws.

| Clause | After this design |
|---|---|
| D2, a mount that threw is not found by its key | Unchanged. |
| D7, a failure does not decide a key | Kept for the one case left: an element that the flush loop caught (4.3) and that still stands in the tree with `_buildFailed`. |
| D8, a parent gets back the child a failed move took | Kept, and moved into the same flush. When a subtree that took a keyed child from another parent is dropped by a holder, that parent is rebuilt in a pass of its own before the flush finalizes, so it takes the child back with its state. Today that rebuild waits for the next flush, which works only because a flush that threw does not finalize. |
| D9, a key at two places is named once per place | The error is reported, with every such key named, and is not thrown. |

This part is a proposal with the most to verify against the code. The adversarial review is
asked to attack it first.

## 5. The report (Q2, Q9)

```dart
/// What the tree knows about an error it caught.
final class TreeErrorDetails with Diagnosticable {
  const TreeErrorDetails({
    required this.exception,
    this.stack,
    this.library = 'genesis_tree',
    this.context,
    this.elements = const [],
  });

  /// The object that was thrown.
  final Object exception;

  /// The stack from where [exception] was thrown.
  final StackTrace? stack;

  /// The package that caught the error.
  final String library;

  /// Where the error was caught, such as `building Counter`.
  final String? context;

  /// The element that was building and the elements above it, nearest
  /// first, each as its short description. At most twelve.
  final List<String> elements;
}
```

- It is Flutter's `FlutterErrorDetails` (`foundation/assertions.dart:374-388`) without
  `stackFilter`, `informationCollector` and `silent`. `context` is a `String`, where Flutter's
  is a `DiagnosticsNode`: `genesis_foundation` has no such type, and the ruling builds the
  report on what it has.
- `elements` is Flutter's creator chain (`debugGetCreatorChain(12)`,
  `widgets/framework.dart:5241-5251`). It holds descriptions and not elements, because a
  report outlives the element. It is filled in every build mode; Flutter fills it in debug.
- `debugFillProperties` gives each field as a typed `DiagnosticsProperty` with
  `DiagnosticsLevel.error`. `toString()` is the report as text: what was thrown and where, the
  element chain, then the stack.

```dart
class BuildOwner {
  /// Called for every error the tree caught and held: in a build, in a
  /// render or paint step, and when an element is unmounted.
  ///
  /// The default hands [details] to the current zone as an uncaught error.
  /// An override that throws is not caught.
  void reportError(TreeErrorDetails details) {
    Zone.current.handleUncaughtError(
      details.exception,
      details.stack ?? StackTrace.empty,
    );
  }
}
```

- A driver that wants the reports subclasses `BuildOwner` and gives its owner to the binding
  (`TreeBinding({BuildOwner? owner})`, `binding.dart:50`). There is no callback and no static.
  Two trees in one isolate report to two owners.
- **What the default means.** Under `dart test` an uncaught error in the zone fails the test.
  That is the counterpart of Flutter's "an error nobody claimed fails the test". In a program
  with no zone handler it ends the isolate, which is what an error from a scheduled frame does
  today: the frame's microtask calls `pump()` with no catch (`binding.dart:277-281`). What
  changes is that the frame is finished first.
- A test that expects an error gives the tree an owner that records what it is told. The
  tests of `genesis_tree` get one in `packages/tree/test/src/`. A public test harness is
  genesis-0g2.

## 6. What stands in place (Q3)

```dart
/// What stands in place of a subtree whose build threw, where no renderer
/// says otherwise. It has no child and shows nothing.
class ErrorComponent extends Component {
  const ErrorComponent(this.details, {super.key});

  /// The error this component stands in for.
  final TreeErrorDetails details;
}

abstract class RenderOwner {
  /// The component that stands in this render tree in place of a subtree
  /// whose build threw.
  @protected
  Component buildErrorComponent(TreeErrorDetails details) =>
      ErrorComponent(details);
}
```

- A holding element asks the owner of the nearest render element above it. With none above,
  it mounts `ErrorComponent(details)`. An `ErrorComponent` is found in a dump of the element
  tree through its `details`.
- **The data renderer.** `DocumentOwner` (`data_renderer.dart:485`) returns a `Node` named
  `error` that holds a `Field` `message` and a `Field` `context`. A reader of a destination can
  then tell that this part of the document is in error, which the bead names as missing today.
- **Typesetting.** `StageRenderOwner`
  (`packages/typesetting/lib/src/stage_render_owner.dart:37`) returns a `Text` with the
  context and the message.
- The message is the first line of `exception.toString()`, in every build mode. The stack is
  never shown in place; it is in the report.
- An override that throws rises as any error does (4.1).
- An error that rises above a render root is held by an element above that root, so the
  renderer above that element says what stands there, or none does.
- Flutter gives its `ErrorWidget` a `UniqueKey` so that the next build cannot update it in
  place. genesis needs no such key: the subtree an error replaced was unmounted when the error
  was held, so there is no state for an update in place to keep.

## 7. The frame (Q5)

`TreeBinding.pump` after this design:

- **Build.** `owner.flush()` returns for every error that was held. The render and paint steps
  run in the same frame. The accumulation of render objects that section 2 describes cannot
  happen: a paint step follows every build.
- **Render and paint.** An error from a render owner's `flush` or `paint` is reported to
  `owner.reportError`, with `library: 'genesis_tree'` and a context that names the step. The
  other render owners get their turn, as today. Nothing is drawn in its place.
- **Schedule.** A frame in which a render or paint step reported an error schedules no frame
  by itself. This keeps the bound of D1 of
  `genesis#typesetting-split-build-calls-made-without-the-owner`: a painter that marks its
  tree and throws every time does not run frames without end. A frame in which only build
  errors were held schedules as any frame does: a held error leaves its element clean, and
  nothing builds it again without a new cause.
- **What `pump` still throws.** What `flush` still throws (4.3), and the refusals of D6 of
  `genesis#render-tree-and-binding-build-calls-made-without-the-owner` for a call made at the
  wrong time. For these the frame keeps today's rule.

A render owner reports once per step: `RenderOwner.flush` keeps its own first error and
rethrows it when the step is over (`render_tree.dart:511-566`), and the binding reports that
one.

## 8. A root that fails to mount (Q8)

`BuildOwner.mountRoot` and `TreeBinding.attachRoot` still throw when the root's mount throws,
and nothing stays mounted (`genesis#failed-root-mount-unwinds-what-it-mounted`). What reaches
them is narrower than today: a root that holds keeps an error of its own `build` and of
everything beneath it. The mount still throws for a hook of the root itself, and for a root
that does not hold whose child fails to mount.

## 9. Unmounting (Q6)

- The finalize at the end of a flush runs every unmount that is owed, as today
  (`build_owner.dart:456-490`). Each `dispose` and `deactivate` that throws there is reported,
  with the context "while finalizing the tree", and none is thrown.
- A `deactivate` that throws during a reconcile is thrown inside a build and rises to the
  element that holds (4.1).
- Taking a tree down, `BuildOwner.unmountRoot`, `TreeBinding.detachRoot` and
  `TreeBinding.dispose`, reports each error the same way and returns.

## 10. Who relies on today's rule

| Where | What | What it becomes |
|---|---|---|
| genesis, `packages/tree/test`, `packages/typesetting/test` | 64 tests in 22 files assert that `flush`, `pump`, `mountRoot` or `attachRoot` throws because author code threw | Each asserts the report, what stands in place, and that the rest of the tree was built and painted. Those about a root's mount keep their assertion. |
| genesis, the same | 24 tests in 12 files assert a throw for the framework's own refusals | A refusal thrown inside a build asserts the report. A refusal at a call made at the wrong time keeps its assertion. |
| genesis | `packages/dialogue/lib/src/surface.dart:118-130`, `:187-195`, which catch and rethrow | Kept for what still throws. A surface whose build threw now shows the error and returns. |
| genesis | `apps/console/lib/src/agent/agent.dart:87-101`, which feeds a thrown error back to the model | It reads the reports of its owner. |
| grid | `packages/grid_core/lib/src/tree/station.dart:1298-1303` catches a flush that throws, reports `FlushFailed` and builds again with every element marked, up to five times (`:91`) | Its owner overrides `reportError`. Whether it still builds again is the grid's to decide. |
| grid | `station.dart:736-741` and `packages/grid/lib/src/station_wait.dart:74-96`, which catch a mount that throws; 16 tests assert a mount refusal | Unchanged where the refusal is thrown by the root's own hook. |
| lenny | The catch around each extension; its three-strike rule reads `data['error']`, which neither catch writes (`packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:444-451`) | lenny runs the published `genesis_perception` 0.4.0 and `genesis_tree` 0.6.0. When it moves, one binding can serve every extension, and a strike is a report. |

One case that the provider design (genesis-mcx) handed to this one is not removed by it. A
`State` that keeps a handle from `watch<Service>()`, with the non-nullable type, throws in
`didChangeDependencies` when the service goes absent. Under the ruling on Q1 the flush loop
catches that, reports it and puts nothing in its place. The state still holds the old service,
which is disposed when the flush ends. The report names the element. A component that accepts
absence writes `Service?`.

## 11. The register

| Entry | What changes |
|---|---|
| `genesis#typesetting-split-build-calls-made-without-the-owner` | D1, "A frame that throws is one bounded event", is replaced by sections 4.3 and 7. D4, a first frame that throws leaves the stage mounted, holds for what `pump` still throws. |
| `genesis#render-tree-and-binding-build-calls-made-without-the-owner` | D6: taking the tree down reports and returns. |
| `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished` | D1 to D4 stay. D5 is replaced: a flush always finishes. D6 is replaced: nothing is finished later, and `_buildFailed` stays as a guard. D7, D8 and D9 as in section 4.5. |
| `genesis#failed-root-mount-unwinds-what-it-mounted` | Stands. What reaches it is narrower (section 8). |
| `genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over` | D3 holds for a render or paint step that reported an error and for what `pump` still throws. |
| `genesis#a-document-tells-its-painter-what-changed` | The consequence it states, render objects kept while builds keep throwing, no longer arises. |
| `genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary` | The frame's description gains the report, and each renderer's vocabulary gains its error component. |
| `genesis#release-mode-tree-invariants-throw-in-release` | Unchanged in force: the invariant still throws where it is broken. Inside a build that throw is held and reported. |

Each change runs through the docket when the beads are built, with the owner in
`decision-makers`.

## 12. The order of work

Each row is one bead, filed after the owner approves this document.

| # | Bead | Depends on | Sections |
|---|---|---|---|
| 1 | `TreeErrorDetails` and `BuildOwner.reportError`, with the recording owner the tests use | | 5 |
| 2 | An element that holds: the two tries, `ErrorComponent`, the flush loop's catch, a flush that always finishes, and the removal of the retries | 1 | 4, 6 |
| 3 | A render or paint step that throws is reported, and the frame's schedule | 1 | 7 |
| 4 | An error at unmount is reported | 1 | 9 |
| 5 | `RenderOwner.buildErrorComponent`, with the data renderer's and typesetting's components | 2 | 6 |
| 6 | The dialogue surface and the console read reports | 2 | 10 |
| 7 | The README of `genesis_tree`, the CHANGELOG and the version | 2 to 6 | all |

In other repositories, each in its own store: the grid's station reports through its owner;
lenny, when it moves to this version.

The provider design's `InheritedProviderElement` (genesis-4ib) has one child and is not a
render element, so it holds. Whichever of the two is built second adds the tries to it.

## 13. Proposals that no ruling covers

The owner approves these with the document or changes them.

1. **Which elements hold** (4.1): every element with one child that is not a render element,
   so `InheritedElement` and the elements of a `Nest` as well as `BuildableElement`. A
   `MultiChildElement` does not.
2. **The old child is handed to the owner and unmounted** when a holder's reconcile throws
   (4.1). Flutter only deactivates it.
3. **`didChangeDependencies` stays owed when it throws** (4.2).
4. **The retries are removed and `_buildFailed` stays as a guard** (4.4).
5. **Global keys** (4.5): a parent gets back, in the same flush and with its state, the child
   that a dropped subtree took from it.
6. **`TreeErrorDetails` has five fields, and `context` is a `String`** (section 5).
7. **`reportError` is public**, so that a renderer in another package can report an error of
   its own (section 5).
8. **The message is shown in place in every build mode** (section 6). Flutter shows it in
   debug only.
9. **What the two renderers show**: a `Node` named `error` with `message` and `context`; a
   `Text` (section 6).
10. **A held build error does not stop the frame's schedule**; a render or paint error does
    (section 7).
11. **A render owner reports its first error of a step**, not each (section 7).
12. **Taking a tree down reports and returns** (section 9). Today `dispose` rethrows the first
    error.
13. **Where it is built.** As the provider beads: deferred and blocked on genesis-7wr, built
    by the factory on `main`. It does not wait on the provider beads, and they do not wait on
    it.
