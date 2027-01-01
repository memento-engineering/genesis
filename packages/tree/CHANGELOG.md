# Changelog

## 0.7.0-dev.4

- Fix a provider that disposed its value while a state or another provider's value that a `GlobalKey` had moved away could still call it. The value now waits until that state has rebuilt at its new place or is disposed, or until that other value is disposed. A refresh that throws keeps the old value alive until a later one succeeds or the state is disposed. An outer provider that is dropped disposes its value after the inner values that wait, and after those that were replaced or went absent before the drop. Taking the tree down leaves nothing waiting.
- Fix: a failed part that a `GlobalKey` moves under another renderer is shown by that renderer, and no longer by the stand-in of the one it left. Two documents that each showed an `error-1` no longer clash when one failed part joins the other, and a failed part can move between a document and a stage of `genesis_typesetting`. Nothing is built or reported again for it: `RenderOwner.buildErrorComponent` of the new renderer is called with the details of the first report. A part that a move always builds again, such as a stateful one, a provider or one that looked up an inherited value, is built at its new place as before, and the renderer is asked only for what that build throws.
- Fix: a `ProxyProvider` whose second `create` returned the value it had lost, and whose `update` then threw, no longer disposes that value at the end of the flush. The next `update` is given it live, and it is disposed once.

## 0.7.0-dev.3

- Add `Each`, which builds one child for each item of a list and gives the same component again for an item that is equal to the last one with its key, so that its child is not built again. Experimental.
- The report of a render step or a paint step that throws now names, in `TreeErrorDetails.elements`, the element of the root of the render tree it came from and those above it, nearest first. The list used to be empty. Several documents on one `TreeBinding` can be told apart by it.
- Add `TreeBinding.framesEnabled`, true by default. While it is false the binding schedules no frame by itself, and `pump()` still runs one. A frame that was already scheduled does not run and is owed, and setting it to true again schedules one frame when work is owed.
- Add `Fragment`, a `MultiChildComponent` that shows what its children show and nothing itself. `const Fragment()` shows nothing. Experimental.

## 0.7.0-dev.2

- **Breaking:** an error thrown by a `build` is no longer thrown from `BuildOwner.flush`, `TreeBinding.pump`, `BuildOwner.mountRoot` or `TreeBinding.attachRoot`. The element that was building holds it when it has one child and shows nothing itself, such as that of a stateless, stateful, hook or inherited component or of a provider: a stand-in replaces its child, and the error is reported to `BuildOwner.reportError`. An error that rises from beneath is held in the same way by the nearest such element above. One that no element holds in a flush is reported, and nothing is put in its place. The mount of a root still throws when nothing holds the error, and nothing stays mounted then. **Migration:** a driver that caught these errors subclasses `BuildOwner`, overrides `reportError` and gives its owner to the binding.
- **Breaking:** the default `BuildOwner.reportError` hands the error to the current zone as uncaught, which ends a process whose zones handle no errors. **Migration:** a program that must go on after an error overrides `reportError`. A test that expects an error uses an owner that records it.
- **Breaking:** a hook that throws, such as `State.initState` or `State.didChangeDependencies`, is not held by the element it belongs to. A stand-in replaces the child of the nearest element above it that has one child and shows nothing itself, siblings of the failed part included. When the flush builds the element of the hook by itself, as after a change of a value it watched, the error is reported and nothing is put in place. **Migration:** to hold a part's hooks to that part, put a stateless component around it.
- **Breaking:** nothing builds a failed element again by itself. The stand-in stays until the element that holds it is rebuilt for an ordinary reason, and that rebuild mounts what is beneath it fresh. **Migration:** a program that wants another try causes an ordinary rebuild of that element, by a change of its state or a new component from its parent.
- **Breaking:** a flush always finalizes, also when a build threw. An element with a `GlobalKey` that was on its way to a place whose build threw is unmounted with its state. When the failed place had taken it already, a parent that still declares it has it back, with its state, in the same flush. **Migration:** state that must outlive a failed build is kept outside the keyed element that moves, above the place that may throw.
- **Breaking:** a `dispose`, a render step, a paint step and a mark held with `TreeBinding.deferMark` that throw are reported and no longer thrown. `BuildOwner.unmountRoot`, `TreeBinding.detachRoot` and `dispose` return with the whole tree down, and of the errors met on the way only what an override of `reportError` throws leaves them. A call to one of them from a build, a flush, a disposal or an override of `reportError` is still refused with a `StateError`. **Migration:** code that caught these errors around those calls or around a frame receives them in an override of `reportError`.
- **Breaking:** a frame or a flush that reported an error schedules or announces at most one more, only for what was marked during it, and one that reports an error again schedules and announces none. A step or a build that failed is no mark, and buys no frame. **Migration:** a driver does not count on a further frame after a report. A program that wants one marks what it wants rebuilt after the frame or the flush has ended.
- **Breaking:** a `GlobalKey` that two places hold is reported, not thrown. One that a parent meets while it builds its children is an error of that build, and is held like any other. One found when the tree is finalized is reported once, and nothing is put in place. **Migration:** give each place its own key. Code or a test that caught this error receives it in an override of `reportError`.
- **Breaking:** `ProviderScope` and `AvailabilityRegistry` are removed. **Migration:** delete the `ProviderScope` wrapper. A watcher that found no provider is resolved again when a `GlobalKey` moves it, and nothing else ever reached it.
- **Breaking:** `Provider.value` and `StateNotifierProvider.value` take `value:` by name. **Migration:** `Provider<T>.value(x)` becomes `Provider<T>.value(value: x)`, and `StateNotifierProvider.value` changes in the same way.
- **Breaking:** a provider is one inherited element that stays mounted and may hold no value. A `StateNotifierProvider`, which provides a notifier and its state, is two. `Provider<T?>` is legal, the bound `extends Object` is gone from every provider and typedef, and a provider that holds no value shadows an outer provider of the same type. `watch<T>()` and `read<T>()` throw when the nearest provider holds none. **Migration:** where absence is acceptable, write `watch<T?>()`.
- **Breaking:** a proxy provider stays mounted while it lacks an input, and what is beneath it is no longer remounted when its value comes or goes. A value that goes absent is disposed when that flush ends; with a `create`, `create` runs again when the lost input returns. A proxy notifies its dependents for every value that is not identical to the last. `ProxyProviderUpdate` and `ProxyProvider2Update` to `ProxyProvider6Update` are renamed `ProxyProviderBuilder` and `ProxyProviderBuilder2` to `ProxyProviderBuilder6`. **Migration:** rename the typedefs. A `State` that relied on being remounted when a service arrived takes the service with `watch` in `didChangeDependencies`.
- **Breaking:** `StateNotifierProvider(create:)` refuses a notifier that already has a listener. **Migration:** return a new notifier from `create`, and provide a notifier that already exists with `StateNotifierProvider.value(value:)`.
- **Breaking:** `TreeLifecycleParticipant`, `LifecycleProvider`, `LifecycleProviderCreate`, `TreeDependencyScope`, `TreeSnapshotReader` and `TreeWatchingReader` are removed. **Migration:** the object becomes a `StateNotifier` with `LocatorMixin`, provided by `StateNotifierProvider(create:)`. `initState(read)` becomes `initState()` with the mixin's `read`, and `didChangeDependencies(watch)` becomes `update(watch)`. `TreeDependencyScope.isCurrent` becomes a pass counter that the notifier keeps:

  ```dart
  var _pass = 0;

  @override
  void update(Locator watch) {
    final pass = ++_pass;
    final client = watch<Client>();
    unawaited(_load(client, pass));
  }

  Future<void> _load(Client client, int pass) async {
    final result = await client.fetch();
    if (pass != _pass || !mounted) return;
    state = result;
  }
  ```

- **Breaking:** an inherited element is found by the type it provides, whether it holds a value or not: a plain `InheritedComponent<X?>(value: null)` is found and shadows an outer one. **Migration:** where a lookup should reach the outer one, leave the inner `InheritedComponent<X?>` out of the tree while it has no value, instead of giving it `null`.
- Add `TreeErrorDetails`, the report of one error: what was thrown, its stack, what the tree was doing, and the element it came from with those above it.
- Add `BuildOwner.reportError`, which a subclass overrides to receive each report. It is called when the call that met the error is about to return.
- Add `ErrorComponent`, which stands in place of a failed part where no renderer says what to show. It shows nothing and holds the report as its `details`.
- Add `RenderOwner.buildErrorComponent`, the protected method in which a renderer says what stands in place of a failed part. Experimental.
- Add the error node of a `Document`: a part whose build throws is shown as a node named `error-<n>` with the fields `message` and `context`, so give no datum of your own such a name. Experimental.
- Add `InheritedProvider`, `InheritedProviderState` and `InheritedProviderElement`, the public base for a provider of your own. Its state sets, clears and disposes the value in protected hooks. Experimental.
- Add `ProxyProvider0`, a provider with an `update` and no declared input, for a value that depends on what `update` watches and that may come and go.
- Add `context.select`, which rebuilds an element only when the selected part of a value changes.
- Add `Provider.of(context, listen: ...)`, the lookup that `watch` and `read` call.
- Add `Consumer`, which hands a value to a builder together with a child that is not built again.
- Add `MultiProvider`, a `Nest` of providers under the name that `provider` uses.
- Export `LocatorMixin`, `Locator` and `DependencyNotFoundException` from `state_notifier`. `StateNotifierProvider(create:)` gives a notifier that mixes in `LocatorMixin` its `read`, and calls its `initState` and `update`.
- Add a dependency on `package:collection`.

## 0.7.0-dev.1

- **Breaking:** a dropped element is unmounted when the flush ends, not at the moment its parent drops it. Until then it is inactive: out of the tree, and still mounted. So `State.dispose`, the cleanups of `useEffect` and `TreeLifecycleParticipant.dispose` run later than they did, and a replacement's `initState` runs before the `dispose` of what it replaces. **Migration:** release something the replacement needs at once, such as a port or a lock, in the new `State.deactivate`, and take it again in `State.activate`. After a direct `Element.update` outside a flush, call `BuildOwner.finalizeTree()` where the disposals must have run, or `flush()` when an element may still be dirty: `finalizeTree` then does nothing.
- **Breaking:** states are disposed children before parents. A parent's `State.dispose` used to run before those beneath it; so did the hook cleanups of a `HookComponent`. **Migration:** a child that needs something its parent disposes may now use it in its own `dispose`; a parent's `dispose` can no longer count on live children.
- **Breaking:** an element that is being disposed has left the tree, so its context looks nothing up. In `State.dispose` and in a hook cleanup that runs at unmount, `context.read`, `context.watch`, both inherited-value lookups, `context.key`, `context.elementId` and `context.markNeedsRebuild` throw a `StateError`, in release builds too. Only `context.mounted` answers. **Migration:** take the handle with `watch` in `didChangeDependencies`, replace the stored one when that runs again, and call the stored one from `dispose`. A lookup that belongs to leaving the tree can also be made in `State.deactivate`.
- **Breaking:** `Element.mounted` and `BuildContext.mounted` stay true while an element is inactive, and every other member of its context throws a `StateError` then. **Migration:** use the new `Element.active` to ask whether an element is in the tree. A `BuildContext` has no such getter. A check of `context.mounted` after an `await` needs no change in a tree that only flushes change: a flush that returns leaves no element inactive. After a direct `Element.update`, or a flush that threw, flush before you use a context you kept.
- **Breaking:** an `Element` subclass that owns children no longer unmounts them. **Migration:** delete the `updateChild(_child, null, 0)` or `updateChildren(_children, const [])` call from its `unmount`; replace a direct `child.unmount()` with `deactivateChild(child)`; override `forgetChild` to drop the reference to the child it is given, and call `super.forgetChild(child)`; and visit every child in `visitChildren`, which is how the tree now reaches them. For a list of children, `forgetChild` stores a new list and does not change the old one in place. Code outside the tree does not call `Element.unmount`: `BuildOwner.unmountRoot()` takes a tree down.
- **Breaking:** `BuildOwner.flush`, `unmountRoot` and `dispose` throw a `StateError` when called while an element builds, while a flush runs or from a disposal. **Migration:** an `onNeedsFlush` callback that calls `flush()` directly schedules it instead, for example with `scheduleMicrotask`, or a `TreeBinding` drives the owner.
- **Breaking:** `BuildOwner.onNeedsFlush` is also called when a reconcile made outside a flush drops an element, because a flush is owed to unmount it. **Migration:** a driver that counts calls, or that expects a dirty element for each, reads the new `BuildOwner.needsFlush`.
- **Breaking:** a value that a `ProxyProvider` (through `ProxyProvider6`) replaces is disposed when the flush ends, not during the build that replaces it. When a provider or a `LifecycleProvider` fails to mount inside a flush, what it created is disposed after the states beneath it, when the next flush that succeeds ends, and not at the failure. **Migration:** do not count on the old value being gone when the new one is delivered, and flush again after a flush that threw.
- **Breaking:** `Element` gains `active`, `activate`, `deactivate`, `deactivateChild` and `forgetChild`; `State` gains `activate` and `deactivate`; `BuildOwner` gains `finalizeTree` and `needsFlush`. The library also exports `GlobalKey`, `GlobalValueKey`, `GlobalObjectKey` and `TreeBinding`. **Migration:** rename a member of a subclass that has one of these names for something else, add the members to a class that implements `Element` or `State`, let a class that implements `BuildOwner` extend it, since it has new package-internal members too, and `hide` an exported name that another import also brings.
- **Breaking:** the package `genesis_perception` is retired at 0.4.0, which works with `genesis_tree` 0.6 only, and the data renderer in `package:genesis_tree/data.dart` takes its place. **Migration:**
  - `genesis_perception` exported all of `genesis_tree`: import `package:genesis_tree/genesis_tree.dart` for those names.
  - `Node` and `Field` keep their names and are imported from `package:genesis_tree/data.dart`. They stand beneath a `Document`, and are final. `Field` takes null, a bool, a number, a string or an enum and throws an `ArgumentError` for anything else when it mounts, so convert a `DateTime` or a `Duration` first.
  - `StatelessPerception`, `StatefulPerception`, `PerceptionState` and `InheritedPerception` become `StatelessComponent`, `StatefulComponent`, `State` and `InheritedComponent`. `PerceptionState.perception` becomes `component`, and `perceived` becomes `setState`.
  - `PerceptionContext` becomes `BuildContext`, `perceptionId` becomes `elementId`, and `markNeedsHarvest` becomes `markNeedsRebuild`.
  - `PerceptionOwner` becomes `TreeBinding`, which schedules its own frames in place of `onNeedsHarvest`. `flushHarvest()` becomes `pump()`, which returns nothing.
  - `serializePerceptionFragment` becomes a `Document` with a `JsonPainter`. It writes JSON text and not a map, puts the root under its own name (`{"station": {...}}`), and shows data beneath stateless, stateful and inherited components too. Two children of one name in a `Node` throw a `StateError`, where the last one used to win: use a `Sequence` for a list.
  - `StatelessPerceptionElement`, `StatefulPerceptionElement` and `InheritedPerceptionElement` become `StatelessElement`, `StatefulElement` and `InheritedElement`.
  - `Perception`, `PerceptionElement`, `NodeElement` and `FieldElement` have no replacement: compose `Node`, `Field` and `Sequence` in a `StatelessComponent`. `projectPerceptionTree` has none either: `toStringDeep()` on an element dumps the tree as text.
- Add `GlobalKey`, `GlobalValueKey<T>` and `GlobalObjectKey`: a key that is unique in the tree of one `BuildOwner`. A component that carries one and leaves one parent for another in the same flush keeps its `Element`, its `State` and its subtree. A key used at two places at once throws a `StateError`, in release builds too. A key offers no way to look up the element, context or state it names.
- Add `State.deactivate` and `State.activate`, which run when the element leaves the tree and when a `GlobalKey` puts it back.
- Add `TreeBinding`, which drives one `BuildOwner` frame by frame: build, render, paint. `attachRoot` mounts a tree and runs its first frame, later frames are scheduled in a microtask, and `pump()` runs one at once. `scheduleFrame`, `deferMark`, `detachRoot`, `dispose`, `rootElement`, `TreeBinding.of` and `TreeBinding.maybeOf` complete it. In a tree it mounted, a `StateNotifier` that changes or a provider that mounts during a build is delivered after the build step, and its watchers build in the next frame. A bare `BuildOwner` works without one. Experimental.
- Add `package:genesis_tree/rendering.dart`, the base for a renderer: `RenderObject`, `RenderComponent`, `RenderElement` and `RenderOwner`. A render object attaches under the nearest render element above it. A renderer subclasses `RenderOwner` and paints in the protected `performPaint`. Its tree needs a `TreeBinding`. Experimental.
- Add `package:genesis_tree/data.dart`, a renderer for named data. Experimental.
  - `Document` is the root, and `Node`, `Field` and `Sequence` are the data. `JsonData` shows a decoded JSON value or an object with a `toJson`.
  - `JsonPainter`, `MarkdownPainter` and `XmlPainter` write the whole document on a `StringSink` in each frame in which it changed.
  - `ChangePainter` keeps a copy of the document as a `DataSnapshot`, and `take()` gives the `DocumentChanges` since the last call. `JsonPatchFormatter` writes them as a JSON Patch (RFC 6902).
  - `IterableChanges` compares two lists of any kind.
  - A painter of your own extends `DataPainter`, and its `DataPaintingContext` says what changed.
- Add `BuildOwner.finalizeTree()`, which unmounts dropped elements without waiting for a flush unless an element is still dirty, and `BuildOwner.needsFlush`, which says whether a flush is owed.
- Fix: a mount or a build that throws inside a flush no longer strands the elements it had mounted. They are unmounted, and their states disposed, by the next flush that succeeds.
- Fix: a child whose last build threw is built again when its parent passes the identical component. It used to be skipped. When it builds, the elements above it that its error had stopped finish their builds too.
- Fix: a mark made after a flush that threw calls `onNeedsFlush` again. The owner used to stay silent while old work was still dirty.
- Fix: a `State.dispose` that throws no longer stops the disposals after it. Every one that is owed runs, and the first error is then rethrown.
- Fix: an effect or a cleanup of a `HookComponent` that throws no longer stops the effects after it, and a hook build that throws no longer makes later `StateCell` writes fail an assertion.
- Fix: elements of equal depth build in the order they mounted. They used to be ordered by `elementId` as text, so element `10` built before element `9`.

## 0.6.1

- Fix: a `BuildOwner.mountRoot` that throws mid-mount leaves nothing mounted. Every element the mount had attached is unmounted before the error propagates, children before parents, so each `State.dispose` that is owed runs once and each value a provider created is disposed. The error then propagates unchanged, with its own stack trace; the owner holds no root, and a later `mountRoot` is accepted. An error thrown by a teardown during that unwind is dropped, so the caller always sees the mount error. Only a root mount unwinds: a throw during an update or a flush behaves as before.

## 0.6.0

Stable promotion of `0.6.0-dev.1`: the same content, published on the stable
rung on Nico's promotion call (2026-10-15). The `0.6.0-dev.1` and `0.5.0-dev.1`
entries below carry the full list, both breaking against 0.4.0: the canonical
`Component` → `Element` spine (deprecated `Seed`/`Branch` bridges remain) and
provider lookup nullability that follows the type argument.

- Require `genesis_foundation ^0.3.0`.

## 0.6.0-dev.1
- **Breaking:** provider lookup nullability now follows the type argument. `context.watch<T>()` and `context.read<T>()` (and the lifecycle readers `TreeWatchingReader.watch<T>()` / `TreeSnapshotReader.read<T>()`) return `T` and throw a `StateError` naming the type and the requesting element when no provider of `T` is in scope; `watch<T?>()` and `read<T?>()` return `null` for absence. The `extends Object` bound on both verbs is gone.
- **Breaking:** every provider registers its value under the nullable spelling of its type (a `Provider<X>` projects an `InheritedComponent<X?>`), and every verb looks up that spelling, so `T` and `T?` resolve the same provider and its waiting watchers share one pending bucket in `ProviderScope`. The verbs therefore resolve only provider-layer values: a plain `InheritedComponent<X>` is no longer visible to `watch`/`read` (provide it with `Provider<X>.value`, or as `InheritedComponent<X?>`), and a direct `dependOnInheritedValueOfExactType` / `getInheritedValueOfExactType` lookup of a provider's value must ask for `X?`.
- **Breaking:** `dependOnInheritedValueOfExactType`, `getInheritedValueOfExactType`, `InheritedComponent` and `InheritedElement` drop their `extends Object` bound so a nullable type argument compiles; matching stays exact, and a null result still means absent. An external `BuildContext` implementation drops the bound on its overrides. `AvailabilityRegistry.debugPendingOf` is now generic (`debugPendingOf<T>()`).
- **Breaking:** the `ProxyProvider` family (`ProxyProvider` through `ProxyProvider6`, and their `ProxyProvider*Update` typedefs) drops the `extends Object` bound on its inputs and follows each input's declared type: a non-nullable input keeps the proxy unavailable until it is present; a nullable input never gates and reaches `update` as `null` while absent.
- **Migration:** where absence is acceptable, write `watch<T?>()` / `read<T?>()` in place of `watch<T>()` / `read<T>()` (and `ProxyProvider<T?, R>` for an optional input); where the call site dereferenced the result (`watch<T>()!`), drop the `!`.

## 0.5.0-dev.1
- **Breaking:** the canonical spine vocabulary is now `Component` → `Element`, with separate `BuildContext`, `BuildOwner`, and `BuildableElement`; migrate `Seed`/`Branch`/`TreeContext`/`TreeOwner`/`ComponentBranch` and their family descendants to the new names. Deprecated typedefs preserve type identity, constructors, subclassing, and static dispatch.
- **Breaking:** migrate members such as `createBranch()` → `createElement()`, `seed` → `component`, `branchId` → `elementId`, `State.seed` → `State.component`, and inherited lookup verbs to `dependOnInheritedValueOfExactType` / `getInheritedValueOfExactType`. Deprecated forwarding members remain for a separately approved removal release.
- **Breaking:** the hooks family is now `HookComponent`/`HookBuildContext`/`HookElement` (from `Sprout`/`SproutContext`/`SproutBranch`), and provider context extensions use `ProviderBuildContext`. Normal `context.watch`/`context.read` calls remain source-compatible; explicitly naming the old extension cannot be bridged without ambiguous extension resolution.
- **Breaking:** an external class using `implements TreeContext` must implement the new canonical members because a Dart interface alias cannot synthesize renamed instance members. `Element` and `BuildContext` remain unrelated types, and reconciliation, inherited propagation, provider ownership, hooks, and lifecycle guards are unchanged.

## 0.4.0

Stable promotion of `0.4.0-dev.1`: the same content, published on the stable rung on Nico's promotion call (2026-09-12). The wave is additive over 0.3.1; the `0.4.0-dev.1` entry below carries the full list.

## 0.4.0-dev.1

Prerelease on the `dev` rung: this wave is additive over 0.3.1 (nothing published in 0.3.1 is removed or changed) and its API is still moving; stable `0.4.0` is a separate, human-promoted act.

- Add the provider composition family to the tree composition layer: the dependency-free provider primitives (`Provider`, `ProviderScope`, `ProviderTreeContext`, `AvailabilityRegistry`, `LifecycleProvider`) and their contract suite, lifted out of `grid_engine`'s private sources and exported publicly. The provider kind-swap check is an independent `StateError` in every build mode.
- Add the lifecycle phase guard (`TreeLifecyclePhase`, `TreeLifecyclePhaseGuard`, `TreeOwner.lifecyclePhaseGuard`): one lifecycle phase definition for tree drivers, composed with the owner flush marker; retained-context dependency registration before mutation is rejected.
- Add the proxy provider ladder (`ProxyProvider` through `ProxyProvider6`): one- through six-input proxy providers that derive owned ambient values through the existing provider lifecycle and availability registry, sharing replacement and teardown ownership across providers.
- Add lifecycle participation for long-lived non-node values (`TreeLifecycleParticipant`, `TreeSnapshotReader`, `TreeWatchingReader`): call-scoped snapshot and watching readers driven through the shared phase guard, with mounted identity retained across reconciliation; only participants the provider constructed are disposed. Retained reader use and invalid in-place participant replacement fail loudly in every build mode.
- Add dependency supersession scopes (`TreeDependencyScope`): `TreeLifecycleParticipant.didChangeDependencies` receives a retainable scope that becomes non-current on the next pass or on teardown, and the provider invalidates scopes before participant disposal for owned and adopted participants alike, so continuation staleness stays out of the synchronous build path.
- Fix: mid-flush dirties are guarded by build ancestry, so a cascade-dirtied descendant no longer trips the one-build-per-branch invariant.

## 0.3.1

- Three tree invariants were debug-only assertions and vanished from release builds; **release builds now enforce** all three, throwing `StateError` with the message the assertion carried. (1) `TreeOwner.flush` rejects a branch re-dirtied after it was already built in the pass — a branch that calls `setState` from inside its own `build` used to drain forever in release; the pass is bounded at one build per branch. (2) `Branch.updateChildren` rejects duplicate non-null sibling keys before it touches the old child list, so a rejected reconcile leaves the mounted tree unchanged. (3) `Branch.update` rejects a seed that fails `canUpdate` instead of swapping in an incompatible config. No API change; code that relied on catching `AssertionError` from these three paths now catches `StateError`.

## 0.3.0

- **Breaking:** aspect-scoped inherited dependencies. `InheritedBranch.addDependent` is now `addDependent(Branch branch, {Object? aspect})`, and `dependOnInheritedSeedOfExactType<T>()` gained an optional `{Object? aspect}` on `Branch`, `TreeContext`, and `SproutContext`. Migration for a subclass that overrides `addDependent`: add the named parameter and forward it — `void addDependent(Branch branch, {Object? aspect}) => super.addDependent(branch, aspect: aspect);` — which preserves the base provider's rejection of an aspect it has no vocabulary for. An external `TreeContext` implementation adds `{Object? aspect}` to its `dependOnInheritedSeedOfExactType` and passes it straight through to the handle it wraps. Call sites that pass no aspect are unchanged.
- Add `InheritedModelSeed<T, A>` and `InheritedModelBranch<T, A>`: an ambient value whose dependents may subscribe to a single ASPECT of it. A dependent that passes `aspect:` is invalidated only when `updateShouldNotifyDependent` reports the change as touching one of the aspects it asked for; omitting the aspect keeps the whole-value dependency `InheritedSeed` always gave. Lookup is unchanged — still the nearest provider of exact value-type `T` — so a plain `InheritedSeed<T>` provider throws `ArgumentError` for a non-null aspect, and a model provider throws for an aspect of the wrong type. Experimental, like the rest of the composition layer.

## 0.2.0

- **Breaking:** `debugFillProperties` now receives a `DiagnosticsBuilder` — replace `properties.add(...)` list calls with the builder `add()`; wire format unchanged.

## 0.1.6

- Add `genesis_foundation ^0.1.1` below the tree spine and re-export its
  dependency-free diagnostics protocol and typed snapshot contract. The
  first-class `Key` types remain owned by `genesis_tree`.

## 0.1.5

- Docs only, no API changes. The README gains **"The artifact layer —
  deliberately not shipped"**: `genesis_tree` reconciles desired state into
  live identity and stops there — what that identity spawns and owns is the
  consumer's, unbundled into four pieces (artifacts / owner / protocol /
  affordance scopes), with `genesis_typesetting` and `genesis_perception` as
  the worked examples. The composition-layer list also catches up to 0.1.4
  (`MultiChildSeed`, the `SingleChildSeed`/`Nest` chain).

## 0.1.4

- Add the single-child *chain* vocabulary. `SingleChildStatelessSeed` and
  `SingleChildStatefulSeed` (with `SingleChildState`) are the single-child
  analogues of `StatelessSeed`/`StatefulSeed`: their build receives the
  downstream child to embed (`buildWithChild`). `Nest` stacks a list of them
  into a vertical spine, each wrapping the next down to one leaf `child` — the
  `Nested`/`MultiProvider` shape, generic (no inherited-value semantics baked
  in). `MultiChildSeed` fans out horizontally; `Nest` composes vertically.
  Fully `const`-constructible: the children are referenced as authored and never
  reconstructed — each link's downstream is supplied at the branch layer — so an
  unchanged `Nest` prunes its whole chain on reconcile, while a change to the
  leaf or any link propagates through it. EXPERIMENTAL.

- Add `getInheritedSeedOfExactType<T>()` — the dependency-free counterpart of
  `dependOnInheritedSeedOfExactType<T>()`. Same nearest-ancestor lookup, same
  value result, but the caller is **not** registered as a dependent: the
  returned value is a snapshot, and a later change to the provided value does
  not rebuild the reader. Use it for one-shot reads — grabbing an ambient
  service in `State.initState`, inside an effect, during teardown — and keep
  the depend variant wherever the branch must rebuild on change. Available on
  `Branch`, `TreeContext`, and `SproutContext`. **Breaking for external
  `TreeContext` implementers** (a new interface member); handles that wrap
  the canonical handle just delegate it.
- `StatefulBranch` now asserts (debug-only) when
  `dependOnInheritedSeedOfExactType` is called during `initState` or
  `dispose`. In `initState` the natural cache-the-result pattern goes stale
  when the provider changes (initState never re-runs) — read dependency-free
  with the new variant, or cache-and-track in `didChangeDependencies`. In
  `dispose` the branch is unmounting and can never observe a change.
- There is deliberately no "get the provider element" lookup (Flutter's
  `getElementForInheritedWidgetOfExactType`): the capability handle never
  exposes a `Branch`.

## 0.1.3

- **Breaking:** a first-class `Key` value-type. `Seed.key` (and `Branch.key`,
  `TreeContext.key`) is now typed `Key?` instead of `Object?`. Two concrete
  kinds ship: `ValueKey<T>(value)` (value equality; the type parameter is part
  of identity, so `ValueKey<int>(1) != ValueKey<num>(1)`) and `ObjectKey(value)`
  (identity equality), plus an ergonomic `const Key(String)` factory that builds
  a `ValueKey<String>`. The typed key gives reconciliation identity intent and
  type-safety and a shared identity story for keyed list reconcile.
- `Key` is **open** (abstract, not sealed): domains extend it with their own key
  kinds. There is deliberately **no `GlobalKey`** — cross-tree lookup is refused
  so the tree stays one-way (cross-boundary references pass handles through the
  parent) — and no `LocalKey` layer (vacuous without a global key).
- Migration: replace `key: 'id'` with `key: ValueKey('id')` (or `Key('id')`),
  and `seed.key == 'id'` comparisons with `seed.key == ValueKey('id')`.
- Add `MultiChildSeed`/`MultiChildBranch` to the (experimental) composition
  layer: a config-declared multi-child container that keyed-reconciles its
  `List<Seed> children` via `Branch.updateChildren` — the
  `MultiChildRenderObjectElement` analogue, beside the single-child
  `StatelessSeed`/`StatefulSeed`/`Sprout`. Matched children (keyed by key,
  unkeyed by position) keep their branch identity across rebuilds; new children
  mount, removed children unmount, and child order follows `children`. The
  identical-config skip fast path and the duplicate-sibling-key debug guard are
  inherited from `Branch`. Additive; the spine is unchanged.

## 0.1.2

- Add a debug assertion that sibling keys are unique within `updateChildren`
  (debug-mode only; surfaces duplicate-key reconcile bugs earlier, no
  release-mode behavior change).

## 0.1.1

- Docs: package documentation (README, dartdoc) made self-contained for pub.dev.
- Reworded the `TreeContext` use-after-unmount `StateError` message (text only; no behavior change).

## 0.1.0

- Initial release: the Seed/Branch keyed-reconcile engine — TreeContext (a separate capability handle), TreeOwner, the composition layer (Stateless/Stateful/State, InheritedSeed, Watch, Sprout), and the identical-config skip fast path.

  Pre-1.0 and experimental; APIs may change before 1.0.
