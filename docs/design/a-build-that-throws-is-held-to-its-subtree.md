# A build that throws is held to its subtree and reported

**Status:** approved by the owner on 2026-12-26, with four rulings on the third draft (section 1).
It is built from the beads of section 12.
**Bead:** genesis-h23.
**Date:** 2026-12-26.
**Author:** drafted by an AI with Nico Spencer in the design session of 2026-12-26. His rulings
are listed in section 1. Section 13 lists the four points he ruled with the third draft and
the proposals he approved with the document.
**Read against:**

| What | Version | Commit |
|---|---|---|
| genesis, branch `feature/render-tree` | `genesis_tree` 0.6.1 | `80677b2`. The branch moved from `3e6186a` while this was drafted, and the owner said on 2026-12-26 that its landing "is be reworked a bit, internally", so it may move again. |
| Flutter | 3.50.3 | framework `493b58a7f99`, the local SDK |
| jaspr | | `7f272ef` (github.com/schultek/jaspr) |
| flutter_hooks | 0.21.4 | `381809c` (github.com/rrousselGit/flutter_hooks) |
| grid | | `main` at `b08fa814` |
| lenny | | `main` at `1640973` |

All were read on 2026-12-26. File and line references to genesis are to `packages/tree/lib/src/`
on `feature/render-tree`. References to Flutter are to `packages/flutter/lib/src/`, and to jaspr
to `packages/jaspr/lib/src/`.

The sample code is a sketch. None of it has been compiled. One reviewer built a prototype of
each of the first two drafts from a copy of the branch and ran probes on it; section 14 says
what was checked and how.

---

## 1. What is ruled

The direction was ruled before this session, in the design session of genesis-26p on
2026-12-26: "Right, i'd rather an error bork the subtree and get an diagnostics report, as
flutter does."

In this session nine questions were put to the owner, each with one recommendation and one
alternative. His answer, whole: "Q1. The flutter route / Q2-9. Ok".

| # | Question | Ruling | His words |
|---|---|---|---|
| Q1 | Where is an error held? | Flutter's route. A `build()` that throws is held at the element that threw. A hook that throws has no try of its own and rises to the nearest element above that holds. | "The flutter route" |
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

Q8 was put to him with an incomplete account of Flutter, and the review found that the ruling
needs one exemption to hold (section 8). The review also found a cost of the ruling on Q5 that
he had not been told (section 7).

With the third draft (`fca3da3`) four points were put to him, each with one recommendation,
and he was asked whether he approves the document. His answer, whole: "i approve your
recommendations and the doc".

| Point | Ruling |
|---|---|
| Q8, again | A root's mount still throws when an error reaches the root with no element that holds on the way. The binding's own wrapper is exempt from holding. |
| Q5, the follow-up frame | Changed. A frame that reported an error may schedule one frame, and a frame scheduled that way that reports an error schedules none. |
| The default report | Kept. It hands the error to the zone as uncaught, and a driver that catches today brings an owner of its own. |
| A keyed element on its way to a place whose build threw | It loses its state. |

## 2. What happens today

One build that throws costs the whole binding its frame.

- `BuildOwner.flush` rethrows the first error of its build pass and does not finalize
  (`build_owner.dart:921-974`).
- `TreeBinding.pump` keeps the first error of the frame and rethrows it when the frame is over.
  When the build step threw, no renderer is brought up to date or painted, and the frame
  schedules no other (`binding.dart:305-402`).
- An element whose rebuild threw is marked (`_buildFailed`, `element.dart:271`), and the owner
  keeps a list of elements above it to build again once it returns (`build_owner.dart:119`,
  `:626-645`, `:931-943`). Nothing builds the element that threw again by itself.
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

Every `ComponentElement` has these tries. That includes the stateless and stateful elements
and, through `abstract class ProxyElement extends ComponentElement` (`:6153`), every inherited
element. `ErrorWidget` passes `super(key: UniqueKey())` (`:5644`, `:5652`), so the first try's
`updateChild` never updates the old child in place with it.

**A hook is not held at its own element.** `StatefulElement._firstBuild` calls
`state.initState()` and `state.didChangeDependencies()` with no try (`:5965-5992`), and
`StatefulElement.performRebuild` calls `state.didChangeDependencies()` before
`super.performRebuild()` (`:5994-6001`). `ProxyElement.update` calls `updated(oldWidget);
rebuild(force: true);` with no try (`:6166-6167`). `updateChild` and `updateChildren` have no
try (`:4000-4093`, `:4143-4326`). `inflateWidget` cleans up and rethrows (`:4597-4614`):

```dart
      } catch (_) {
        // Attempt to do some clean-up if activation or mount fails
        // to leave tree in a reasonable state.
        _deactivateFailedChildSilently(newChild);
        rethrow;
      }
```

So the error rises to the nearest ancestor whose `updateChild` call is inside the second try
above, and that ancestor loses its whole child. A `MultiChildRenderObjectElement` catches
nothing, so the siblings of the element that threw go with it. Two kinds of render object
element do hold: `LayoutBuilder`'s has both tries (`widgets/layout_builder.dart:228-260`), and
a lazy list holds an error per item (`widgets/scroll_delegate.dart:551-556`).

**What the second try does with the old child.** Where `updateChild` was replacing the child,
it had already handed the old one to the inactive set (`deactivateChild`, `:4066`, `:4650-4654`),
and it is unmounted when the frame ends. Where the error came from updating the old child in
place, `_child?.deactivate()` reaches that one element only, and it is never unmounted.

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

**Nothing retries.** For a build error the dirty flag is cleared, and no catch schedules
anything. The next ordinary rebuild replaces the error widget. A `didChangeDependencies` that
throws from the dirty queue is different: `super.performRebuild()` never runs, so the element
stays dirty, and `setState` and a change of a dependency no longer schedule it (`markNeedsBuild`
returns at `if (dirty) return;`). A rebuild by its parent still reaches it. In debug the flush
then also throws "buildScope missed some dirty elements."

**The report is one static.** `FlutterError.reportError` is `onError?.call(details);`
(`foundation/assertions.dart:1193-1195`), and `static FlutterExceptionHandler? onError =
presentError;` (`:942`), which dumps to the console. Its doc: "If the error handler throws an
exception, it will not be caught by the Flutter framework." None of the build, layout or paint
catches rethrows. The report is made where the error is caught, before anything is put in
place.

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

**Unmounting.** `finalizeTree` catches around the whole unmount pass and reports "while
finalizing the widget tree" (`widgets/framework.dart:3453-3462`), with the comment "Catching
the exception directly to avoid activating the ErrorWidget. Since the tree is in a broken
state, adding the ErrorWidget would cause more exceptions." The pass itself has no try per
element (`_unmountAll`, `:2128-2134`), so the first `dispose` that throws ends it and the
unmounts that were left do not run.

**The root.** `RootElement._rebuild` reports, leaves the root with no child, and does not throw
(`widgets/binding.dart:2103-2117`):

```dart
      FlutterError.reportError(details);
      // No error widget possible here since it wouldn't have a view to render into.
      _child = null;
```

**In a test.** `TestWidgetsFlutterBinding` replaces `FlutterError.onError`; `takeException()`
claims an error a test expected, and an error nobody claimed fails the test
(`packages/flutter_test/lib/src/binding.dart:1787-1811`, `:1627-1646`, `:1727-1731`).

**jaspr.** Its synchronous `performRebuild` has the first try only
(`framework/buildable_element.dart:38-80`). The catch builds a fixed red `div` and calls
`binding.reportBuildError`, under the comment "TODO: implement actual error handling". Its
dirty queue prints and rethrows (`framework/build_owner.dart:147-156`). It has no component to
configure, and its test binding writes the error to stderr.

**flutter_hooks.** `HookElement.build` runs the component's build in a `try` with a `finally`
(`packages/flutter_hooks/lib/src/framework.dart:445-461`). A hook past the end of the list is
appended in any build (`_use`, `:467-470`), so the hooks a build reached before it threw are
kept and read again by the next build.

## 4. Where an error is held (Q1, Q4, Q7)

### 4.1 An element that holds

An element **holds** when it has exactly one child and is not a render element. On the branch
these are:

- `BuildableElement` (`buildable_element.dart:13`) and what extends it: `StatelessElement`,
  `StatefulElement`, `HookElement` and the single-child elements of a provider;
- `InheritedElement` (`inherited.dart:54`) and what extends it;
- `NestElement` and `_NestHookElement` (`single_child.dart:278`, `:376`).

They are the counterparts of Flutter's `ComponentElement`. A `RenderElement` and a
`MultiChildElement` (`multi_child.dart:63`) do not hold, as Flutter's
`MultiChildRenderObjectElement` does not.

One element is exempt: the wrapper a `TreeBinding` puts around its root (`_BindingScope`,
`binding.dart:501`). Section 8 says why.

No element stands between a render element and its children any more
(`genesis#a-render-element-finds-its-render-parent-by-walking-up`), so the children of a
`Node`, a `Sequence`, a `Box` or a `Stage` are siblings as Flutter's are: a hook that throws in
one of them costs all of them, up to the nearest element that holds.

A holding element runs everything it does before it reconciles its child inside one try, and
the reconcile inside a second:

```dart
  @override
  void performRebuild() {
    Component built;
    try {
      built = build(context);                 // for a Nest: making its chain
    } catch (error, stack) {
      _dropChildAfterFailure();
      built = _errorComponentFor(error, stack);     // files the report, section 5
    }
    try {
      _child = updateChild(_child, built, 0);
    } catch (error, stack) {
      _dropChildAfterFailure();
      built = _errorComponentFor(error, stack);
      _child = updateChild(null, built, 0);         // inside no try
    }
  }
```

- The element that threw stays, with its `State`. Its child is replaced.
- `_dropChildAfterFailure` deactivates the child the element still holds, if any, clears the
  reference and hands the child to the owner, which unmounts it when the flush ends. A
  `deactivate` that throws on the way is dropped, as `_letGo` drops it today
  (`element.dart:674-685`): the error that led here is the one reported.
- **The old child is dropped in both catches, before the stand-in is mounted.** So the
  stand-in is always mounted fresh and never updates the old child in place, which is what
  Flutter's `UniqueKey` is for. No state beneath an error survives it.
- Flutter leaves the old child without an unmount when the update in place threw (section 3).
  genesis always unmounts it, so that every `State` beneath is disposed.
- Mounting the stand-in is inside no try, as in Flutter. If it throws, the error rises to the
  next element that holds.
- An element's `update` has no try of its own. What it runs before the rebuild, such as
  `updateShouldNotify`, rises to the element above that holds, as `ProxyElement.update` does
  in Flutter.

A refusal the framework throws inside a `build`, such as `setState` during a build, is thrown
inside the first try and is held there (Q7). A refusal thrown in a hook, or in the reconcile of
an element that does not hold, takes the route of 4.2 and 4.3.

**A `State` stays when its build throws**, so a build that throws must leave it able to build
again. Two elements of `genesis_tree` need a change for that:

- `HookElement` registers hooks by position while its first build has not returned
  (`_firstBuild`, `hook_component.dart:154`). After 4.1 a first build that threw leaves the
  element in the tree, and the next build registers every hook a second time. As in
  flutter_hooks, the hooks a build reached before it threw are kept, and the next build reads
  them by position and registers only those past the end.
- `HookElement.performRebuild` schedules the effects a build queued (`:159-162`). The effects
  of a build that threw are not run. Each stays owed: the next build that returns queues it
  whatever its keys. An effect hook stores its new keys when the build reaches it (`:249`), so
  without this the next build would see equal keys and the effect would never run.

A provider that refuses a switch between `create:` and `value:` is the same kind of case.
Thrown from its `build`, the refusal is held at the provider's own element, whose child is
dropped and whose value is disposed with it, and going back to `create:` then throws on every
build. So the refusal is thrown from the element's `update`: it rises to the element above
that holds, which drops the provider and mounts it fresh at its next rebuild. Whichever of
this work and the provider beads is built second carries that change, and bead 4 of
section 12 pins it with a test of the provider that exists when it is built.

`JsonData` builds its whole tree in one element
(`genesis#json-data-builds-its-whole-tree-from-one-element`), so one entry that throws costs
the whole `JsonData`, not that entry.

### 4.2 A hook that throws rises

`initState` and `didChangeDependencies` get no try (`stateful.dart:147-166`). An error from one
of them leaves `performRebuild`, and from there:

- **At a mount.** `_inflate` lets the mounting element go and unregisters its global key
  (`element.dart:660-668`), `updateChild` has its caller forget a child it dropped
  (`:611-619`), and a multi-child element settles its list (`_settleFailedReconcile`, `:841`).
  These are D1 to D3 of `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished`,
  and they stay. They are genesis's counterpart of Flutter's `_deactivateFailedChildSilently`
  and go further: Flutter leaves a failed element's global key registered. The error then
  reaches the second try of the nearest holding element above, which replaces its whole child.
- **At an update from above.** The same: the error leaves the child's `update`, and the
  nearest holding element above, whose reconcile made that call, replaces its whole child.
- **At a rebuild from the dirty queue.** Nothing above is building. The flush loop catches it
  (4.3).

`didChangeDependencies` stays owed when it throws: the flag is cleared before the call, as
today (`stateful.dart:159`), and set again when the call throws. genesis clears the dirty flag
before the rebuild (`element.dart:208`), so the element is clean afterwards, and the next
change of a dependency or `setState` marks it and calls the hook again. Flutter's element
stays dirty there and is not scheduled again (section 3); genesis does not have that fault.

### 4.3 The flush loop catches what is left

`BuildOwner.flush` calls `element.rebuild()` for each dirty element inside a try. An error
that reaches it is reported, nothing is put in place, and the loop goes on to the next dirty
element. What reaches it:

- a hook of the dirty element itself, as in 4.2;
- the dirty element's own code when it does not hold, such as `updateRenderObject`, or a
  refusal of its own reconcile, such as two children with one key;
- a child's mount or update beneath a dirty element that does not hold, with no holding
  element between them;
- the stand-in failing to mount under the topmost element that holds.

The element that was rebuilding, and any element between it and the one that threw, stay in
the tree as far as they got. Each keeps `_buildFailed`, so a reconcile does not skip it for
carrying an identical component (`element.dart:599`, `:646`). They are built again at the next
ordinary rebuild, and not before. `flush` lists such an element among those it returns, and
tells the binding that an error reached the loop, so the frame makes every render list again,
as it does today after a flush that threw (`_listsLost`, `binding.dart:330`).

**A flush always finishes.** It builds every dirty element, runs the settle pass of 4.5 once,
and finalizes. This replaces D5 of the failed-build entry, "A flush that throws does not
finalize".

`flush` still throws for a call at the wrong time, and when a `reportError` override throws
(section 5).

**The owner keeps the bound of section 7.** A flush that reported an error announces
(`onNeedsFlush`) once for what was marked during it. The flush that comes next, when it
reports an error too, announces nothing for what was marked during it: those marks stay owed,
and are announced with the next mark made outside a flush. Without this a driver that flushes
whenever the owner announces would flush without end: a holder's rebuild mounts its subtree
fresh, so a child whose `dispose` or `initState` marks the holder, beside a sibling that
throws, marks it again in every flush. The second draft's prototype ran to its cap of 2,000
flushes; today it runs once.

### 4.4 Nothing retries (Q4)

A stand-in stays until its holder is rebuilt for an ordinary reason: its parent gives it a new
component, a dependency changes, or its state calls `setState`. That rebuild calls `build`
again; when it returns, the stand-in is replaced and the subtree is mounted fresh.

Removed: the owner's list of failed builds to finish and what feeds it (`_retries`,
`retryFailedBuild`, `_fileRetries`, `build_owner.dart:119`, `:626-645`), the passes of a flush
that serve it (`:931-943`), and `Element._retryFailedAncestors`, `_failedAbove` and
`_topFailedFrom` (`element.dart:223-262`). They finish the builds of the elements above one
that threw. Where an element holds, those elements are the holder, whose build returned, or
are beneath it and out of the tree. Where the flush loop caught the error they stay unfinished
(4.3), which is Flutter's rule.

Kept: `_buildFailed`. It guards the identical-component skip (4.3) and marks an element whose
children are not all reconciled.

### 4.5 Global keys

Flutter unmounts whatever is inactive when the frame ends, wherever it came from. genesis
keeps one rule more, because it has it today and it costs one pass.

1. **What is inactive when the flush finalizes is unmounted.** A keyed element that was on its
   way to a place whose build threw is unmounted with its state, as in Flutter. Today it
   survives, because a flush that threw does not finalize. This is a cost; section 13 puts it
   to the owner.
2. **A parent gets back the child a dropped subtree took (D8), in one pass.** When the dirty
   queue is empty and before the flush finalizes, the owner files every parent in the tree
   that was robbed of a keyed child and whose key no active element now holds. That is the
   condition `_passThrew` uses today (`build_owner.dart:608-619`). It builds them in one pass
   of their own, and each takes its child back from the inactive set, with its state.
   - **The pass runs once in a flush.** A parent that is robbed again in that pass is not
     filed again.
   - **A parent left without a child it declares is marked unfinished** (`_buildFailed`), so
     the next reconcile from above does not skip it for carrying an identical component. It
     stays empty until then. The error that led there was reported.
   - A parent whose child is still active under a taker that survived is not filed: taking the
     child back would steal it.
   - A parent that was itself rebuilding when it was robbed is not recorded today
     (`_takeByGlobalKey`), and is not here. When its build then fails before it places the key
     again, the child's state is lost.
   - This pass replaces two things: `_passThrew`'s filing for the next flush, and the marking
     `_settleMovedKeys` does of a parent left childless (`:524-541`, `:568-570`), with
     `_healing`, `_healDepth`, `byHeal` and `_changedSinceSettle`, which built such a parent
     in a later flush. With that marking kept, two parents that each declare a key and are
     each robbed by the other's failing subtree were rebuilt in every flush that followed.
3. **`finalizeTree()` runs the same pass first**, before it checks whether builds are owed
   (`:446-450`), so it now runs builds, and its doc says so. A driver that updates the root
   directly and then finalizes, as the dialogue surface does
   (`packages/dialogue/lib/src/surface.dart:187-195`), gets the same result as a flush,
   whether the update held its error or threw it to the caller.
4. **A failure does not decide a key (D7).** Unchanged: no key is decided beneath an element
   whose build did not finish (`buildFailedAtOrAbove`, `:534`). A move that a failure
   interrupted is therefore not reported as a duplicate. A real duplicate beneath such an
   element shows when the element is next rebuilt, which no longer comes by itself.
5. **A key at two places is reported, not thrown (D9)**, with each place named once. The same
   holds at the finalize of a mount.
6. **A mount that threw is not found by its key (D2).** Unchanged.

The bound of rule 2 is there because the first draft had none and one flush then never ended:
two parents that each declare a key, each robbed in turn by the other's failing subtree. The
existing test "ends for any arrangement of moved keys and failing builds"
(`packages/tree/test/binding_reentry_regression_test.dart:245`) is the pin; it passed on the
second draft's prototype with one pass.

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
- `elements` is modelled on `Element.debugGetCreatorChain` (`widgets/framework.dart:5241-5252`;
  `DebugCreator.toString` asks it for 12, `:7405`). Flutter's report carries the element
  itself, in debug only. genesis's carries descriptions, because a report outlives the
  element, and carries them in every build mode.
- `debugFillProperties` gives each field as a typed `DiagnosticsProperty` with
  `DiagnosticsLevel.error`. `toString()` is the report as text: what was thrown and where, the
  element chain, then the stack.

```dart
class BuildOwner {
  /// Called for every error the tree caught: in a build, in a render or
  /// paint step, and when an element is unmounted. Called when nothing is
  /// building.
  ///
  /// The default hands [details] to the current zone as an uncaught error.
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
- **A report is delivered when the call that caught it is about to return.** The details are
  made where the error is caught, because the stand-in is built from them, and wait on the
  owner. They are handed to `reportError` at the end of the outermost call that is running:
  `flush`, `mountRoot`, `finalizeTree` or `unmountRoot` on an owner alone; `pump`,
  `attachRoot`, `detachRoot` or `dispose` under a binding. Flutter reports where it catches.
  genesis waits because a report made in the middle of a reconcile runs author code there: in
  the first draft's prototype an override that threw left a half-reconciled child in place
  and one error was reported three times.
- **`finalizeTree()` delivers whenever it returns**, also when it returns early. A driver that
  calls `Element.update` directly delivers nothing by that call; the `finalizeTree()` it calls
  afterwards does.
- **A mount that unwinds delivers nothing.** It throws the error that reached the root, and
  the reports of what it had held before that are dropped with the tree they describe.
- **What an override may do.** Nothing is building when it runs, so it may read the tree and
  mark elements, as with `setState`. It is still inside the call that delivers: a nested
  `flush` or `pump` is refused as it is today, and what it marks or defers counts as marked
  during that call, for the bound of sections 4.3 and 7.
- **An override that throws.** The reports that are left are still delivered, and the first
  such error is thrown from the call when they are done.
- **What the default means.** Under `dart test` an uncaught error in the zone fails the test.
  That is the counterpart of Flutter's "an error nobody claimed fails the test". In a program
  with no zone handler it ends the isolate. For a frame the binding scheduled that is what
  happens today: the frame's microtask calls `pump()` with no catch (`binding.dart:277-281`).
  **For a caller that catches today it is new**: `try { binding.attachRoot(...) } catch` no
  longer sees the error, and with the default owner the program ends. Section 10 names every
  driver that must bring an owner of its own.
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

- A holding element walks up to the nearest render element above it, with the walk a render
  element uses to find its render parent (`RenderElement._nearestAbove`,
  `render_tree.dart:189`), and asks the owner of that element's render tree. With none above,
  it mounts `ErrorComponent(details)`. An `ErrorComponent` is found in a dump of the element
  tree through its `details`.
- **Typesetting.** `StageRenderOwner`
  (`packages/typesetting/lib/src/stage_render_owner.dart:37`) returns a `Text` with the
  context and the message.
- **The data renderer.** `DocumentOwner` (`data_renderer.dart:485`) returns an ordinary
  `Node` that holds a `Field` `message` and a `Field` `context`. Its name is `error-` and a
  number the owner counts up, so it is unique in the document and is a legal name in every
  painter's format. No painter, snapshot or patch changes. A reader of a destination can then
  tell that part of the document is in error, which the bead names as missing today.
- Two answers were tried and dropped. A node named `error`: two of them under one node made
  `JsonPainter` throw "two children named" (`data_painters.dart:64`) and write nothing, which
  is the bead's failure again. A new nameless kind of datum shown under `$errors`: a change
  list and a JSON patch are keyed by each datum's name, and `$errors` is not a name
  `XmlPainter` can write.
- The message is the first line of `exception.toString()`, in every build mode. The stack is
  never shown in place; it is in the report.
- An override that throws rises as any error does (4.1).
- An error that rises above a render root is held by an element above that root, so the
  renderer above that element says what stands there, or none does. The root that was dropped
  is unmounted. As for any unmount of a `Document`, its painter is not told, and the
  destination keeps what it last showed. The report is the only sign.

## 7. The frame (Q5)

`TreeBinding.pump` after this design:

- **Build.** `owner.flush()` returns for every error that was held or caught. The render and
  paint steps run in the same frame. The accumulation of render objects that section 2
  describes cannot happen: a paint step follows every build.
- **Render and paint.** An error from a render owner's `flush` or `paint` is reported, with
  `library: 'genesis_tree'` and a context that names the step. The other render owners get
  their turn, as today. Nothing is drawn in its place. A render owner reports once per step:
  `RenderOwner.flush` keeps its own first error and rethrows it when the step is over
  (`render_tree.dart:509-566`), and the binding reports that one. What that step left owed is
  served by the next frame.
- **Marks.** An error from a mark the binding held for the frame (`deferMark`) is reported the
  same way.
- **Schedule.** **A frame that reported an error may schedule one frame, and no more.** What
  was marked during it, by the build, by a hook, or by a `reportError` override, is served by
  one frame that it schedules. When that frame reports an error too, it schedules none: what
  was marked during it stays owed and is served by the next frame that something else asks
  for. The owner keeps the same bound for a flush (4.3).
- **Why one.** With none, a part of the tree that is in order waits with the rest: a
  `reportError` override that calls `setState` on a banner showed 0 of 1 errors on the second
  draft's prototype until something else asked for a frame. With no bound, a holder's rebuild
  mounts its subtree fresh, so a child whose `initState` marks the holder, beside a sibling
  that throws, runs frames without end, as the first draft's prototype did.
- This replaces the bound of D1 of
  `genesis#typesetting-split-build-calls-made-without-the-owner`, under which a frame that
  threw scheduled none. A painter that marks its tree and throws every time paints twice.
- A loop that needs no error is not bounded by this, today or after: a child whose `initState`
  marks its parent from a microtask asks for a new frame each time.
- **What `pump` still throws.** The refusals of D6 of
  `genesis#render-tree-and-binding-build-calls-made-without-the-owner` for a call made at the
  wrong time, and the error of a `reportError` override that threw.

## 8. A root that fails to mount (Q8)

**What Flutter does.** It reports, leaves the root without a child, and does not throw
(section 3). When Q8 was put to the owner he was told only that Flutter has no error widget
at the root.

**What the ruling needs.** `TreeBinding.attachRoot` wraps the root in an inherited component
of its own (`binding.dart:137-140`, `:501`). Under 4.1 its element would hold, and
`attachRoot` would never throw for anything the root does. So the binding's wrapper is exempt:
it does not hold.

**The rule.** `BuildOwner.mountRoot` and `TreeBinding.attachRoot` throw when an error reaches
the root with no element that holds on the way, and then nothing stays mounted
(`genesis#failed-root-mount-unwinds-what-it-mounted`). What reaches them is narrower than
today:

- a hook of the root itself;
- under a root that does not hold, such as a `Document`, a hook of a child with no holding
  element between.

A root that holds keeps an error of its own `build` and of everything beneath it: the mount
returns, the stand-in is in place, and the error is reported. So a driver learns of most
errors at a mount through its owner, as it does for a flush.

**Why keep the throw.** Flutter has no caller to throw to: `runApp` returns before the root is
built. genesis's `attachRoot` and `mountRoot` are called by a driver that is waiting for the
answer, and "nothing is mounted" is a state it can act on.

**The alternative**, which is Flutter's: the binding's wrapper holds, `attachRoot` never
throws for what the root does, and a root whose hook threw is mounted as a stand-in. It gives
a driver one route, the report, for every error. It costs each driver a way to replace a root
that is a stand-in: the dialogue surface refuses an update whose root component is of another
type (`packages/dialogue/lib/src/surface.dart:176-188`), so a surface whose root is a stand-in
would refuse every later message.

## 9. Unmounting (Q6)

- The finalize at the end of a flush runs every unmount that is owed and every disposal that
  was deferred to it, as today (`build_owner.dart:456-492`). Each one that throws is reported,
  with the context "while finalizing the tree", and none is thrown. Flutter abandons the
  unmounts that are left after the first that throws (section 3); genesis does not.
- `HookElement.unmount` keeps the first error of its hooks' disposals and rethrows it
  (`hook_component.dart:173-193`). It reports each.
- A `deactivate` that throws during a reconcile is thrown inside a build and takes the route
  of section 4.
- Taking a tree down, `BuildOwner.unmountRoot`, `TreeBinding.detachRoot` and
  `TreeBinding.dispose`, reports each error the same way and returns. A driver that needs to
  know that a teardown failed reads its owner's reports.

## 10. Who relies on today's rule

**Every driver that catches today must bring an owner that overrides `reportError`**, or an
error it catches today ends its program (section 5).

| Where | What it does today | What it becomes |
|---|---|---|
| genesis, `apps/console` | Builds a plain `TreeBinding()` (`lib/src/console.dart:50`), catches what `mount` and `apply` throw and feeds it back to the model (`lib/src/agent/agent.dart:87-101`) | It brings an owner and feeds the reports back. |
| genesis, `packages/dialogue` | `DialogueSurface` catches and rethrows around `attachRoot` and around a direct `root.update` (`lib/src/surface.dart:118-130`, `:187-195`) | Kept for what still throws. A surface whose build threw shows the stand-in and returns; its caller's owner has the report. |
| genesis tests | 64 tests in 22 files assert that `flush`, `pump`, `mountRoot` or `attachRoot` throws because author code threw | Each asserts the report, what stands in place, and that the rest of the tree was built and painted. Those where the error reaches the root with no holder on the way keep their assertion. |
| genesis tests | 24 tests in 12 files assert a throw for the framework's own refusals | A refusal thrown inside a build, a hook, or a render or paint step asserts the report. A refusal at a call made at the wrong time keeps its assertion. |
| genesis tests | Tests that assert a throw from `unmountRoot`, `detachRoot`, `dispose`, `finalizeTree` or a direct `root.update`, such as `lifecycle_regression_test.dart:194`, `binding_test.dart:724`, `hook_component_test.dart:413` | Each asserts the report. |
| genesis tests | `failed_build_retry_regression_test.dart` pins the retries | Replaced by tests of section 4.4. |
| grid | `packages/grid_core/lib/src/tree/station.dart:1298-1303` and `packages/grid/lib/src/station_wait.dart:92-96` catch a flush that throws. The station reports `FlushFailed` and builds again with every element marked, up to four times, and gives up at the fifth failure (`:91`) | Its owner overrides `reportError`. Whether it still builds again is the grid's to decide. |
| grid | `station.dart:736-741` and `station_wait.dart:74-78` catch a mount that throws. The station's root is a `Nest` of providers (`station.dart:767-786`), and `runGrid`'s is a `ProviderScope`; both hold | Refusals thrown beneath these roots are held and reported. The catches see only what the root itself cannot hold. 16 tests assert a mount refusal and move with it. |
| lenny | The catch around each extension; its three-strike rule reads `data['error']`, which neither catch writes (`packages/leonard_agent/lib/src/loop_driver/loop_driver.dart:444-451`) | lenny runs the published `genesis_perception` 0.4.0 and `genesis_tree` 0.6.0. When it moves, one binding can serve every extension, and a strike is a report. |

Two consequences for an author:

- **Siblings under a render element go together.** Two parts of one document that are children
  of one `Node`: when a hook of one throws, both are replaced by one stand-in, at the nearest
  element above that holds. When a `build` of one throws, only that part is. An author who
  wants a part's hooks held to it puts an element that holds around it, and any stateless
  component is one.
- **The case the provider design handed over** (genesis-mcx). A `State` that keeps a handle
  from `watch<Service>()`, with the non-nullable type, throws in `didChangeDependencies` when
  the service goes absent. From the dirty queue, the flush loop catches that, reports it and
  puts nothing in place; in an update from above, the nearest holder replaces its child. In
  the first case the state still holds the old service, which is disposed when the flush
  ends. The report names the element. A component that accepts absence writes `Service?`.

## 11. The register

| Entry | What changes |
|---|---|
| `genesis#typesetting-split-build-calls-made-without-the-owner` | D1, "A frame that throws is one bounded event": the frame goes on and its errors are reported; the bound becomes one follow-up frame (section 7). D4 holds for what `pump` still throws. |
| `genesis#render-tree-and-binding-build-calls-made-without-the-owner` | D6: taking the tree down reports and returns. |
| `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished` | D1 to D4 stay. D5 is replaced: a flush always finishes. D6 is replaced: nothing is finished later. D7 stays. D8 is kept, in one pass of the same flush. D9 is reported, not thrown (section 4.5). |
| `genesis#failed-root-mount-unwinds-what-it-mounted` | Stands. What reaches it is narrower (section 8). |
| `genesis#in-pass-frame-requests-buy-one-follow-up-for-work-left-over` | D3, "A throwing pass propagates its error unchanged and schedules no follow-up": the report replaces the first half, and the second becomes one follow-up (section 7). |
| `genesis#a-document-tells-its-painter-what-changed` | The consequence it states, render objects kept while builds keep throwing, no longer arises. |
| `genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary` | The frame's description gains the report, and each renderer's vocabulary gains its stand-in. |
| `genesis#release-mode-tree-invariants-throw-in-release` | The guards still throw in release. Its sentence "No degrade-and-flare, no recovery path" is replaced for a guard thrown inside a build, which is held and reported. |

Each change runs through the docket when the beads are built, with the owner in
`decision-makers`.

## 12. The order of work

Each row is one bead. Each leaves the whole
workspace passing, so a bead carries the tests and the in-repository drivers it changes.

| # | Bead | Depends on | Sections |
|---|---|---|---|
| 1 | `TreeErrorDetails`, `BuildOwner.reportError` and its delivery, with the recording owner the tests use. The console brings an owner of its own and feeds its reports back, before anything reports | | 5, 10 |
| 2 | An error at unmount is reported, in the finalize, in `HookElement.unmount` and when a tree is taken down. With the dialogue surface, whose `apply` says today that a disposal error propagates | 1 | 9 |
| 3 | A render or paint step and a held mark that throw are reported; a frame or a flush that reported an error schedules or announces one more, and no more after that. With the typesetting tests it changes | 1 | 4.3, 7 |
| 4 | An element that holds: the two tries, `ErrorComponent`, the binding's wrapper exempt, the flush loop's catch, a flush that always finishes, the settle pass, the removal of the retries, the two changes to `HookElement`, and the provider's refusal thrown from `update` | 2, 3 | 4, 8, 10 |
| 5 | `RenderOwner.buildErrorComponent`, with the data renderer's and typesetting's stand-ins | 4 | 6 |
| 6 | The README of `genesis_tree`, the CHANGELOG and the versions | 2 to 5 | all |

Filed on 2026-12-26 in the genesis store, each deferred and blocked on genesis-7wr:

| # | Bead |
|---|---|
| 1 | genesis-pv2 |
| 2 | genesis-2pc |
| 3 | genesis-3jo |
| 4 | genesis-te0 |
| 5 | genesis-w75 |
| 6 | genesis-p2u |
| release node, done with the owner | genesis-b61 |

In other repositories, each in its own store, as deferred drafts: grid-ehd9, the grid's station
and `runGrid` report through an owner, which waits on the release node; lenny-i8h30, the strike
that a failing extension never counts today.

The provider design's `InheritedProviderElement` (genesis-4ib) has one child and is not a
render element, so it holds. Whichever of the two is built second adds the tries to it.

## 13. What is open, and the proposals that no ruling covers

**Ruled with the third draft.** Each was put to the owner with one recommendation, and he
approved the four recommendations (section 1).

1. **Q8, again** (section 8). The ruling is kept, with the binding's wrapper exempt, so that a
   mount still throws when an error reaches the root. The alternative was Flutter's route:
   `attachRoot` never throws for what the root does, and a failed root is a stand-in.
2. **Q5, the follow-up frame** (section 7). Changed from no frame to one. The third draft was
   written for none.
3. **The default report ends a program that catches today** (sections 5 and 10). Kept. The
   alternative was a default that keeps the report where the owner can be asked for it and
   goes on, which is quiet when nobody asks.
4. **A keyed element on its way to a place whose build threw loses its state** (4.5, rule 1).
   Accepted. Keeping today's behaviour would mean a flush that held an error does not
   finalize, which brings back the accumulation the bead is about.

**Proposals.** The owner approved these with the document.


1. **Which elements hold** (4.1): every element with one child that is not a render element.
   A `MultiChildElement` does not.
2. **The old child is dropped before the stand-in is mounted, and is always unmounted** (4.1).
3. **`HookElement` keeps the hooks a failed build reached, and the effects it queued stay
   owed** (4.1).
4. **`didChangeDependencies` stays owed when it throws** (4.2).
5. **The retries are removed** (4.4). An element the flush loop caught stays unfinished until
   an ordinary rebuild.
6. **A parent gets back, in one pass of the same flush, the child a dropped subtree took**
   (4.5, rule 2), and the marking that rebuilt such a parent in a later flush is removed. The
   alternative is Flutter's: no such pass, and the parent holds nothing for that key until it
   is next rebuilt.
7. **A key at two places is reported, not thrown** (4.5, rule 5).
8. **`TreeErrorDetails` has five fields, and `context` is a `String`** (section 5).
9. **A report is delivered when the call that caught it is about to return**, where Flutter
   reports at once, and a mount that unwinds delivers none (section 5).
10. **`reportError` is public**, so that a renderer in another package can report an error of
    its own (section 5).
11. **The message is shown in place in every build mode** (section 6). Flutter's default shows
    it in debug only.
12. **The data renderer's stand-in is a `Node` named `error-` and a number** (section 6).
13. **A flush that reported an error announces once for what was marked during it, and the
    next one that reports an error announces nothing** (4.3). It is the frame's bound, kept by
    the owner for a driver with no binding.
14. **A held mark that throws is reported** (section 7).
15. **Taking a tree down reports and returns** (section 9). Today `dispose` rethrows the first
    error.
16. **Where it is built.** As the provider beads: deferred and blocked on genesis-7wr, built
    by the factory on `main`. It does not wait on the provider beads, and they do not wait on
    it.

## 14. How this was checked

The first draft (`be7a311`) was read by three agents before the owner saw it.

- **Flutter and jaspr claims** (Sonnet): 25 claims held and 11 were corrected, among them what
  Flutter does at the root, in the unmount pass, with the old child, and in `LayoutBuilder`.
- **genesis code claims** (Sonnet): about 75 held and 15 were corrected, among them that the
  binding's own wrapper would hold, and that two stand-ins under one node break the JSON
  painter.
- **Adversary** (Opus): it built the first draft as a prototype on a copy of the branch at
  `3e6186a` and ran probes. It found eight sequences in which the draft did the wrong thing:
  a settle pass that never ended, a hook component that could not recover, `attachRoot` no
  longer throwing, two errors under one node, frames without end after a held error, a caught
  error ending the program, a report made in the middle of a reconcile, and a stand-in
  updating the old child in place.

The second draft (`603e5f9`) answered those, and the same adversary read it against the branch
at `80677b2`, with a new prototype of sections 4, 5 and 7. It did not prototype section 6.

- Of its first eight, it found four closed, and four closed in part.
- It found four of the second draft's answers wrong: an effect whose first build threw never
  ran (4.1), a driver with no binding flushed without end (4.3), the marking of a childless
  parent kept two failing parents rebuilding in every flush (4.5), and a nameless datum under
  `$errors` could not be written by the change painter or the XML painter (6).
- It found eight places underspecified: when and inside what a report is delivered (5), the
  robbed parent that is left (4.5), `finalizeTree` after an update that threw (4.5), an
  interrupted move reported as a duplicate (4.5), the order of the beads (12), the provider's
  refusal (4.1), and a part in order made to wait by the frame's bound (7, 13).

This third draft answers the second pass. **Its answers have not been read by a reviewer.**
Most of them are the fix the adversary named, and it had run these on its prototype: one
settle pass, the hooks read by position, `didChangeDependencies` cleared and set again, and
the old child dropped in both catches. The answers of sections 5 and 6 and the owner's bound
of 4.3 were not run.

The owner approved the third draft on 2026-12-26 and changed the ruling on Q5 with it. The
one follow-up frame of sections 4.3 and 7 was written after that and has been neither read by
a reviewer nor run.

No test, analyzer or build was run on this document's own design, and nothing here is built.
