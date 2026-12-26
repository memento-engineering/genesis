# The provider cluster, aligned with `provider` and `state_notifier`

**Status:** approved by the owner on 2026-12-26 ("approved"), as it stood at commit `6153e87`, with the sixteen proposals of section 14 as written. The build beads are filed and listed in section 12.
**Bead:** genesis-mcx. It also decides the shape of genesis-edx.
**Date:** 2026-12-26.
**Author:** drafted by an AI with Nico Spencer in the design session of 2026-12-26. His rulings
are listed in section 1. Everything else is a proposal, and section 14 lists the proposals that
no ruling covers. Section 15 says how the draft was reviewed.
**Read against:**

| What | Version | Commit |
|---|---|---|
| genesis, branch `feature/render-tree` | `genesis_tree` 0.6.1 | `f1a000f`. The branch moved to `a5eb72a` during the review. Of the files this design cites by line, five lost their first line (`inherited.dart`, `single_child.dart`, `stateful.dart`, `buildable_element.dart`, `watch.dart`) and nothing else changed in them; the lines given here are those of `a5eb72a`. |
| `provider` | 6.1.6 | `9843b26` (github.com/rrousselGit/provider) |
| `state_notifier` | 1.0.0 | `3881475` (github.com/rrousselGit/state_notifier) |
| `flutter_state_notifier` | 1.0.0 | `3881475` (same repository) |
| `nested` | 1.0.0 | `1d67b71` (github.com/rrousselGit/nested) |
| jaspr | | `7f272ef` (github.com/schultek/jaspr) |

All were fetched on 2026-12-26. jaspr has no provider of its own: its only provider code is
`jaspr_riverpod`, which wraps Riverpod. It is not a counterpart for this design.

File and line references to genesis are to `packages/tree/lib/src/` on `feature/render-tree`.
References to the other packages are to `packages/provider/lib/src/`,
`packages/state_notifier/lib/state_notifier.dart` and
`packages/flutter_state_notifier/lib/flutter_state_notifier.dart` at the commits above.

The sample code is a sketch. None of it has been compiled.

---

## 1. What is ruled

The owner's rulings of 2026-12-26. Rows 1 to 3 quote what he wrote. Rows 4 to 11 quote the
option he chose in a question dialog. The bead carries the same words.

| # | Question | Ruling | His words |
|---|---|---|---|
| 1 | Q7 | A provider's inherited element stays mounted with no value. `ProviderScope` and `AvailabilityRegistry` are removed. | "👍" |
| 2 | Q5 | The spelling is `Provider<SomeService?>`. | "Sure i was just trying to convey nullable in that conversation." |
| 3 | Q3 | `InheritedProvider<T>` is an abstract component with a public state class that has protected hooks. No callback constructor on the base. | "Sounds good." |
| 4 | Q6 | `Provider` keeps `create` and `dispose`. The provider with an `update` is `ProxyProvider0`. | "ProxyProvider0 (Recommended)" |
| 5 | Q8 | A value that goes absent is disposed when that flush ends. | "End of that flush (Recommended)" |
| 6 | Q4 | `LocatorMixin` is exported and driven by `StateNotifierProvider(create:)`. `TreeLifecycleParticipant`, `LifecycleProvider` and `TreeDependencyScope` are removed with no alias. | "Export, and remove (Recommended)" |
| 7 | Q1 | genesis takes `select`, `Consumer<T>` and `Provider.of`. It does not take `Selector`, `builder` or `lazy`. | "select, Consumer, Provider.of" |
| 8 | Q2 | `MultiProvider` is added and extends `Nest`. `.value` takes `value:` by name. Collapsing providers is measured before it is built. | "MultiProvider, by name (Recommended)" |
| 9 | Q9 | `Availability<T>` stays in the grid. | "Stays in the grid (Recommended)" |
| 10 | Where it is built | Build beads are deferred and blocked on genesis-7wr. The factory builds them on `main` after the branch lands. | "Factory, after it lands (Recommended)" |
| 11 | `ProcessProvider`'s `run` | `initState` is enough. The base gets no hook that runs after the subtree is mounted. | "initState is enough (Recommended)" |

Row 7 is the alternative that was put to him, not the recommendation, which was `select` alone.

What already bound this design, from the design approved on genesis-l71 and the register:

- A handle that is taken from the context and kept is watched. Nothing is looked up at disposal
  (`genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal`).
- `state_notifier` is the one reactive primitive
  (`genesis#state-notifier-is-the-reactive-primitive-of-genesis`).
- `watch<T>()` returns the value or throws, and `watch<T?>()` returns null for absence
  (`genesis#watch-nullability-follows-the-type-argument`).
- The same thing gets the same name and signature as in `provider`.
- An extension point is an interface with protected lifecycle hooks before it is a callback.

## 2. What exists on the branch

| File | What it holds |
|---|---|
| `provider.dart` (1079 lines) | `Provider`, `Provider.value`, `ProxyProvider` to `ProxyProvider6`, `ProviderScope`, `read` and `watch`, `AvailabilityRegistry`, and the private bases |
| `state_notifier_provider.dart` (180) | `StateNotifierProvider` with `create` and `.value` |
| `lifecycle_provider.dart` (188) | `LifecycleProvider` |
| `tree_lifecycle_participant.dart` (71) | `TreeLifecycleParticipant`, `TreeSnapshotReader`, `TreeWatchingReader`, `TreeDependencyScope` |
| `inherited.dart` (322) | `InheritedComponent`, `InheritedElement`, `InheritedModel` |
| `single_child.dart` (455) | `Nest` and the single-child components |

Four facts about it shape the design.

**A provider is two elements and one `State`.** `_ProviderElement` (`provider.dart:728`) is a
stateful element. Its build returns `_ProviderInherited` (`:750`), whose element
(`:765`) is the inherited element. `provider` has two as well: `_InheritedProviderElement`
(`inherited_provider.dart:178`) and `_InheritedProviderScopeElement` (`:372`).

**`StateNotifierProvider` is six elements and three `State` objects.** It is a stateless
component (`state_notifier_provider.dart:56`) that builds a `Provider<Controller>` (two
elements), then `_StateProjection` (`:101`, one stateful element), then a
`Provider<Value>.value` (`:175`, two elements). The one in `flutter_state_notifier` is five
elements with `create:`: a stateless wrapper (`flutter_state_notifier.dart:225`), an
`InheritedProvider` (`:243`) and a `DeferredInheritedProvider` (`:299`), each of two. Its
`.value` form is six (`:196-210`).

**The ancestor walk skips an inherited element that holds null.** `Element` finds a provider
with `ancestor is InheritedElementBase && ancestor.getValueAs<T>() != null`
(`element.dart:153-163`), and `build_context.dart` documents the consequence: "Provided values
are never null, so a null result always means no such ancestor exists." A provider with no
value is therefore invisible today: nothing registers a dependency on it.

**A proxy that provides nothing builds its child bare.** `_ProviderStateBase.buildWithChild`
returns `child` when there is no value and `_ProviderInherited(child: child)` when there is one
(`provider.dart:667-673`). The component at that position changes type, so everything beneath
is remounted each time the value comes or goes. This is what genesis-edx asks to remove.

## 3. A provider's element stays mounted (Q7)

A provider is one element, an inherited element, from the provider's mount to its unmount. It
holds a value or it holds none. A watcher beneath it holds a dependency on the element in both
cases. When the value arrives, changes or goes, the element notifies its dependents as any
inherited element does, and nothing is remounted.

`provider` works this way. `InheritedProvider` always builds its scope:

```dart
return _InheritedProviderScope<T?>(
  owner: this,
  ...
```

(`inherited_provider.dart:164`), and the scope's element holds the value in its delegate state
(`:384`). `InheritedContext.hasValue` (`:337`) is its word for "holds a value".

### 3.1 The change in the spine

The walk matches an inherited element by its type and no longer by a non-null value.

```dart
// element.dart, package-internal (InheritedElementBase is not exported)
abstract class InheritedElementBase extends Element {
  /// Whether this element provides values of exact type [T].
  bool providesExactType<T>();          // added

  /// The value as [T], or null when this element holds none.
  T? getValueAs<T>();                   // may now return null for a match
  ...
}
```

`Element._findInheritedProviderOfExactType<T>` returns the nearest ancestor for which
`providesExactType<T>()` is true. `dependOnInheritedValueOfExactType<T>` registers the
dependency on that element and returns `getValueAs<T>()`, which may be null.
`InheritedElement<T>.providesExactType<U>()` is `T == U`.

What changes for a caller:

- A null result from either lookup means "no such ancestor, or an ancestor that holds no
  value". The sentences that say a provided value is never null are rewritten:
  `build_context.dart:56-57` and `:81-82`, `element.dart:93-94` and `:134-135`, and
  `provider.dart:748-749`.
- A plain `InheritedComponent<X?>(value: null)` is now found. Today it is skipped.
- **A provider with no value shadows an outer provider of the same type.** The nearest provider
  answers, and "no value" is an answer. Today a proxy that withholds does not shadow. `provider`
  shadows: its lookup takes the nearest scope and then checks the value
  (`provider.dart:373-381`, `:337-343`).

`Element` gains no field. The walk did one call per inherited ancestor before and does one
after. This is inherited-value propagation, the exception to the purity invariant that
`genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico` already sanctions.

### 3.2 `ProviderScope` and `AvailabilityRegistry` are removed

`ProviderScope` exists so that a watcher that found no provider learns when one mounts
(`provider.dart:460-500`). After 3.1 it has no case left:

- A value that arrives in a provider that was already mounted reaches its watchers through
  their dependency on the element.
- A provider can come to stand above an element that is already mounted only when a global key
  moves one of them. `Element.activate` already gives `dependencyChanged` to an element that
  "held inherited dependencies, or looked for a provider and found none" (`element.dart:460-462`,
  for the method at `:466-479`).
- In any other case a provider that appears above a position changes the component at that
  position, and the subtree beneath is mounted fresh. A link added to a `Nest` does the same:
  each hook is keyed by its link's key or type (`single_child.dart:354-365`).

The tests on the branch agree. In each test of the arrival path, the watcher that is woken
rebuilds and still reads null, because the provider that arrived is its sibling:
`packages/tree/test/provider_test.dart:870` ("resolution stays ancestral ... the posture
remains null") and `packages/tree/test/proxy_provider_test.dart:655`. The code's own
documentation says of the other direction that it "is kept for the contract and reaches nobody"
(`provider.dart:494-497`).

This is a reading of the code and its tests. It is not a proof. The adversarial review tried
to break it and could not (section 14, item 1), and the bead that removes the scope carries a
test for each case above.

After the removal, a `watch` that finds no provider does the spine's lookup and nothing more.
That lookup already records the miss for `Element.activate`. `watch` then returns null or
throws, by its type argument.

Removed with it: `AvailabilityRegistry`, the per-provider mirror set of live dependents
(`provider.dart:778`), the list of departed dependents (`:774`), the registry lookup at each
provider's mount and activation, and the debug assertion for a `watch` that misses without a
scope (`:551-558`). The grid has six `ProviderScope(` calls in its `lib` directories to
delete, and 43 more in 24 other files, mostly tests.

## 4. The nullable spelling (Q5)

The type argument carries nullability, as in `provider`:

```dart
Provider<SomeService>(create: ...)    // never holds null
Provider<SomeService?>(create: ...)   // create may return null
```

- The bound `extends Object` goes from `Provider`, from `ProxyProvider0` to `ProxyProvider6`,
  from `StateNotifierProvider`'s `Value`, and from the typedefs.
- Every provider still registers under the nullable spelling `T?`, and every lookup still asks
  for it, so `watch<Foo>()` and `watch<Foo?>()` resolve the same provider
  (`genesis#watch-nullability-follows-the-type-argument`, D2).
- `watch<Foo?>()` and `read<Foo?>()` return null when there is no provider and when the nearest
  provider holds none.
- `watch<Foo>()` and `read<Foo>()` throw a `StateError` in both cases. Its message names both
  causes, no provider of `Foo` above the element or a provider that holds no value, and names
  `watch<Foo?>()`. The verbs are extension methods on `BuildContext`, whose two lookups return
  `T?`, so they cannot tell the causes apart, and this design adds no member to `BuildContext`
  to do it. `provider` has two exception types for this,
  `ProviderNotFoundException` (`provider.dart:480`) and `ProviderNullException` (`:455`).
  genesis keeps `StateError`, which D1 of the entry above rules.

A watcher that asked for `Foo` and whose provider goes absent throws in its next build. That
is the contract: a component for which absence is acceptable writes `Foo?`. What a build that
throws does to the tree is genesis-h23.

"Holds no value" and "holds null" read the same to a watcher. Inside the cluster they are one
state: `hasValue` is false. A `Provider<Foo?>` whose `create` returned null has no value, and
`setValue(null)` is `clearValue()`. No `dispose` is ever called with null.

## 5. `InheritedProvider`, the base for a custom provider (Q3)

`provider`'s base is configured by callbacks:

```dart
InheritedProvider({
  Key? key,
  Create<T>? create,
  T Function(BuildContext context, T? value)? update,
  UpdateShouldNotify<T>? updateShouldNotify,
  void Function(T value)? debugCheckInvalidValueType,
  StartListening<T>? startListening,
  Dispose<T>? dispose,
  this.builder,
  bool? lazy,
  Widget? child,
})
```

(`inherited_provider.dart:59-69`). Its lifecycle is in a private pair, `_Delegate` and
`_DelegateState` (`:651-677`), with `value`, `hasValue`, `willUpdateDelegate`, `build` and
`dispose`. genesis makes that state the public interface and adds no callback constructor.

### 5.1 The types

```dart
/// A component that provides a value of type [T] to its subtree and manages
/// that value's life. Extend it to write a provider.
abstract class InheritedProvider<T> extends Component
    implements SingleChildComponent {
  const InheritedProvider({this.child, super.key});

  @override
  final Component? child;

  /// Creates the state that holds this provider's value.
  @protected
  @factory
  InheritedProviderState<T, InheritedProvider<T>> createState();

  @override
  @nonVirtual
  InheritedProviderElement<T> createElement() => InheritedProviderElement<T>(this);
}

/// The life of one mounted [InheritedProvider]: its value and the hooks the
/// tree calls.
abstract class InheritedProviderState<T, P extends InheritedProvider<T>> {
  /// The current configuration.
  P get component;

  /// The provider's own context. Lookups through it see the providers above.
  BuildContext get context;

  /// Whether a value is held.
  bool get hasValue;

  /// The value held. Throws a [StateError] when [hasValue] is false.
  T get value;

  /// Holds [value] from now on. Dependents are notified when none was held,
  /// or when [updateShouldNotify] says so. The value it replaced is given to
  /// [disposeValue] when the flush has ended. A value identical to the one
  /// held changes nothing.
  @protected
  void setValue(T value);

  /// Holds no value from now on and notifies dependents. The value that was
  /// held is given to [disposeValue] when the flush has ended.
  @protected
  void clearValue();

  /// Called once, before the child is built. Lookups here do not bind:
  /// use `read`.
  @protected
  void initState() {}

  /// Called after [initState], and again whenever a value this state watched
  /// changes. Take with `watch` here whatever is kept.
  @protected
  void didChangeDependencies() {}

  /// Called when the provider is rebuilt with a new configuration.
  @protected
  void didUpdateComponent(covariant P oldComponent) {}

  /// Whether dependents rebuild when [previous] is replaced by [current],
  /// which is not identical to it. A state whose [disposeValue] disposes
  /// returns true always: a dependent that is not told keeps a value that is
  /// about to be disposed.
  @protected
  bool updateShouldNotify(T previous, T current) => previous != current;

  /// Describes what stands between this provider and its child. The default
  /// is the child itself. Called in every rebuild of the provider.
  @protected
  Component buildWithChild(BuildContext context, Component child) => child;

  /// Called for a value given to [setValue] that is the value no longer:
  /// one that was replaced or cleared, when the flush that did it has ended;
  /// one that waited and was never delivered; and the one held at unmount,
  /// after the subtree is unmounted. Never called with null, and never for a
  /// value that is held or waiting again by then. A state that owns its
  /// values disposes them here. The default does nothing, which is right for
  /// a value another owner holds.
  @protected
  void disposeValue(T value) {}

  /// Called once, when the provider is unmounted, after the subtree beneath
  /// it and before [disposeValue] for the value still held. No lookup
  /// through [context] is possible here. It also runs when [initState]
  /// threw.
  @protected
  void dispose() {}
}

/// The element of an [InheritedProvider]. A provider does not extend it.
final class InheritedProviderElement<T> extends InheritedElementBase
    with SingleChildElementMixin { ... }
```

### 5.2 What a custom provider may do

It may override `createState`, and on the state `initState`, `didChangeDependencies`,
`didUpdateComponent`, `updateShouldNotify`, `buildWithChild`, `disposeValue` and `dispose`. It
may call `setValue`, `clearValue`, `value`, `hasValue`, `component` and `context`.

It may not override the element. The element owns:

- the key the provider is found under, which is `T?`;
- the registration and notification of dependents, with and without a selector (section 8.1);
- the order of the hooks (5.3);
- when a change of value takes effect (5.4) and when a value is disposed (6.3).

The state has no `activate` and `deactivate`, which `State` has. A provider that a global key
moves keeps its state and its value, and `didChangeDependencies` runs at its new place when
what it watched may differ there.

A provider whose constructors lead to different states checks in `didUpdateComponent` that the
new configuration is of the same kind, and throws a `StateError` when it is not. `Provider`
does this today for `create` against `.value` (`provider.dart:683-699`) and keeps doing it;
`StateNotifierProvider` does the same. `provider` checks it under `assert`
(`inherited_provider.dart:520-531`). The kind is a private field of the component and not a
null value, because `Provider<Foo?>.value(value: null)` is legal.

### 5.3 The order of the hooks

| When | Hooks, in order |
|---|---|
| At mount | `initState`, `didChangeDependencies`, `buildWithChild`; then the child is mounted |
| A watched value changed | `didChangeDependencies`, `buildWithChild` |
| The configuration changed | `didUpdateComponent`, `buildWithChild` |
| Both in one rebuild | `didUpdateComponent`, `didChangeDependencies`, `buildWithChild` |
| Any other rebuild: a new downstream from a `Nest`, a move by a global key, a change of value that was delivered | `buildWithChild` |
| At unmount, after the subtree | `dispose`; then `disposeValue` for the value still held and for one that was waiting to be delivered |

`buildWithChild` runs in every rebuild of the element. When `initState` throws, the tree
unmounts the element as it does any element whose mount failed, and `dispose` and
`disposeValue` run for what the state had set by then.

The element runs `initState` and `didChangeDependencies` each in the phase of that name
(`tree_lifecycle_phase.dart`), and `didUpdateComponent` and `buildWithChild` in the phase
`building`. It asks the phase guard before it registers a dependency, as `StatefulElement`
does (`stateful.dart:136`); the base `Element` makes no such check (`element.dart:95-107`). It
overrides `dependencyChanged` to note that `didChangeDependencies` is owed. So `watch` in
`initState` is refused as it is in a `State`, by an assertion, and any lookup through `context`
after the element has left the tree throws.

The element finds the tree's binding with `TreeBinding.above` (`binding.dart:81`), at mount and
at each activation. That lookup registers no dependency. `TreeBinding.maybeOf` registers one,
and would run `didChangeDependencies` again at every move.

### 5.4 When a change of value takes effect

**While the provider's own element is rebuilding**, which is inside any of `initState`,
`didChangeDependencies`, `didUpdateComponent` and `buildWithChild`: at once. A flag on the
element decides this, not the guard's phase, which is the same for the whole owner; a call made
while another element builds is not mistaken for it. Dependents are notified before the child
is reconciled, so a dependent in the subtree builds once, and the build dirties only what is
beneath it.

**At any other time**, for example from a listener: later, and never inside the call. This is
D5 of `genesis#state-notifier-is-the-reactive-primitive-of-genesis`, moved from
`_StateProjectionState` (`state_notifier_provider.dart:154-172`) into the base so that every
provider has it. The value waits. With a `TreeBinding` the delivery is `deferMark`
(`binding.dart:424`), otherwise a microtask, and it marks the provider's element for a rebuild.
Several calls before the delivery arrive as one, with the last value. Until then `value` and
`hasValue` answer for the value last taken; a state that would guard with `hasValue` outside a
rebuild keeps a flag of its own.

**Every rebuild of the element takes a waiting value first**, before its hooks, whatever caused
the rebuild. The delivery that was scheduled then finds nothing waiting and marks nothing.

**An immediate change discards one that is waiting**, so a state that arrives late cannot
overwrite a newer one. The branch has this rule for one case today, `_pending = null` when the
controller changes (`state_notifier_provider.dart:137-138`). `setValue` of the value already
held, while another waits, discards the waiting one too.

**After unmount.** `setValue` and `clearValue` throw a `StateError` inside `dispose` and after
it, and take nothing. A late callback asks `context.mounted` first, as before a `setState` in
Flutter.

**What `updateShouldNotify` decides.** A value identical to the one held changes nothing. Any
other value is taken, and the one it replaced is given to `disposeValue` when the flush has
ended. Dependents are notified when `updateShouldNotify(previous, current)` is true. A value
that arrives where none was held, and `clearValue`, always notify.

A state that disposes its values therefore returns true from `updateShouldNotify` for every
value: otherwise a dependent that kept the old value is not told and holds a disposed one,
against D1 and D5 of the kept-handle entry. The proxy family overrides the hook to do so. The
branch has this fault today: a proxy whose `update` returns a value equal to the last but not
identical disposes the old one and tells nobody (`inherited.dart:40`, `provider.dart:616-627`).
The cost of the rule is a rebuild of the dependents for such a value. `Provider.value`
disposes nothing and keeps `!=`: an equal new instance is taken without a rebuild, as today
and as in `provider`. `provider` itself leaves the previous value undisposed when it does not
notify (`inherited_provider.dart:885-895`).

**Which values reach `disposeValue`.** One that was replaced or cleared, when the flush has
ended. One that waited and was superseded or discarded, at once: no dependent has seen it. The
one held at unmount, and one still waiting then. In every case the check is made when the
disposal runs: a value that is by then identical to the value held or to the one waiting is
left alone, because it came back. So a waiting value that a rebuild takes early is not
disposed as discarded, and a value that was cleared and that `update` returns again before the
tree is finalized stays. No value is disposed twice for one time it was held.

### 5.5 `ProcessProvider`

`ProcessProvider` belongs to the command-line package (genesis-ax3) and is not designed here.
The base is enough for it: its state starts the process in `initState`, where a `run` hook of
its own is called, takes the service it keeps with `watch` in `didChangeDependencies`, and ends
the process in `dispose` through the handle it kept. `initState` runs before the child is
built. The owner ruled that this is enough (row 11).

## 6. `Provider` and the proxy family (Q6, Q8)

### 6.1 `Provider`

```dart
final class Provider<T> extends InheritedProvider<T> {
  /// The tree creates the value at mount and disposes it.
  const Provider({
    required ProviderCreate<T> create,
    ProviderDispose<T>? dispose,
    super.child,
    super.key,
  });

  /// Provides a value that another owner holds. The tree never disposes it.
  const Provider.value({required T value, super.child, super.key});

  /// The nearest value of [T]. Binds when [listen] is true.
  static T of<T>(BuildContext context, {bool listen = true});
}

typedef ProviderCreate<T> = T Function(BuildContext context);
typedef ProviderDispose<T> = void Function(T value);
```

`provider`'s is `Provider({Key? key, required Create<T> create, Dispose<T>? dispose, bool?
lazy, TransitionBuilder? builder, Widget? child})` (`provider.dart:242-248`) and
`Provider.value({Key? key, required T value, UpdateShouldNotify<T>? updateShouldNotify,
TransitionBuilder? builder, Widget? child})` (`:271-276`).

`create` runs once, in `initState`. A `create` that throws fails the mount as it does today;
what the tree then does is genesis-h23.

### 6.2 The proxy family

`ProxyProvider0` is added with `provider`'s name and its `create`, `update` and `dispose`
parameters (`proxy_provider.dart:73-82`, `class ProxyProvider0<R> extends
InheritedProvider<R>`). `provider`'s also has `updateShouldNotify`, `lazy` and `builder`, which
section 11 leaves out:

```dart
final class ProxyProvider0<R> extends InheritedProvider<R> {
  const ProxyProvider0({
    ProviderCreate<R>? create,
    required R Function(BuildContext context, R? value) update,
    ProviderDispose<R>? dispose,
    super.child,
    super.key,
  });
}
```

`update` may `watch`. It runs after `create` at mount, and again whenever a value it watched
changes or the provider is rebuilt with a new configuration. The two occasions for running it
again are `provider`'s (`inherited_provider.dart:533`, `:550`, `:843-847`). The first run is
not: `provider` runs `create` and `update` at the first read unless `lazy` is false
(`:739-795`, `:556-558`), and never runs `update` again for a value nobody has read. The value
`update` returns is held; a null return from a nullable `R` means the provider holds none.

`update` runs once in a rebuild, also when a watched value and the configuration change
together. The proxy's state notes in `didChangeDependencies` and in `didUpdateComponent` that
an update is owed and runs it in `buildWithChild`, where the change takes effect at once
(5.4). The note is cleared after `update` has returned, so an `update` that threw runs again
at the next rebuild. The branch derives once per build today (`provider.dart:707-715`).

The provider the owner described on 2026-12-24 is then:

```dart
ProxyProvider0<SomeService?>(
  update: (context, previous) =>
      context.watch<Config>().enabled ? previous ?? SomeService() : null,
  dispose: (service) => service?.dispose(),
)
```

`ProxyProvider<T, R>` to `ProxyProvider6` keep their parameters, lose the bound on `R`, and
stand on the base. Their typedefs take `provider`'s names: `ProxyProviderBuilder<T, R>`,
`ProxyProviderBuilder2<T, T2, R>` to `ProxyProviderBuilder6`, replacing `ProxyProviderUpdate`
and `ProxyProvider2Update` to `ProxyProvider6Update` (`provider.dart:30-84`).

The rule for inputs stays (D3 of `genesis#watch-nullability-follows-the-type-argument`): an
input declared non-nullable that is absent means `update` is not called and the proxy holds no
value; an input declared nullable is passed as null. What changes is that the proxy's element
is mounted throughout, so its watchers are not remounted when the inputs arrive.

With a `create`, `previous` is null only after `update` itself returned null. So the form a
reader of `provider` writes holds for a non-nullable `R`:
`update: (_, a, previous) => previous!..a = a`.

- When a required input is absent at mount, the value `create` returned waits for the first
  `update`. The proxy's state holds it; it is not given to `setValue` and is not provided. If
  the first `update` returns another value, or the proxy is unmounted first, the state
  disposes it at once: no dependent has seen it. The branch keeps such a value until unmount
  today (`packages/tree/test/proxy_provider_test.dart:701-766`).
- When a required input is lost later, the value is disposed when that flush ends (6.3). When
  the input returns, `create` runs again and `update` receives what it returned. It runs in
  the phase `initState`, as the first time, so a `watch` in it is refused both times.
- When the input is lost and found again before the tree is finalized, the new value is
  created before the old one is disposed, and both are alive for that moment. A value that
  holds something exclusive, a port or a lock, has to allow for it.

When `update` returned null, `create` does not run again, also not after a loss of input:
`update` chose to hold nothing. Without a `create`, `previous` is null at the first `update`
and after every loss.

### 6.3 When a value is disposed

| What happened | When `disposeValue` runs |
|---|---|
| The value was replaced by another | When the flush that replaced it ends, after the states that flush dropped. This is D5 of `genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal`, unchanged. |
| The value went absent while the provider stays mounted | The same: when that flush ends. Going absent is a replacement by nothing. |
| The provider is unmounted | After its subtree is unmounted, unchanged. |

The mechanism is the one that exists: `BuildOwner.runAfterFinalize` (`build_owner.dart:323`).

On the branch the time does not change for a proxy that loses a required input. Its
inherited element is dropped and unmounted when that flush ends, and the value is disposed
with it (`provider.dart:850-852`); when the inputs return, `update` receives null as
`previous`. On `main`, as genesis-edx recorded it on 2026-12-24, the value was kept until the
provider was unmounted. What changes on the branch is the route: the element stays, so the
disposal is scheduled with `runAfterFinalize`.

One case does change. A proxy that loses its input and finds it again before the tree is
finalized keeps its value today
(`packages/tree/test/provider_lifecycle_regression_test.dart:123-146`). After this design the
value that was cleared is disposed when the tree is finalized, and `update` makes a new one,
from what `create` returns when the proxy has a `create` (6.2) and from a null `previous`
otherwise. One value is alive afterwards, and it is the one provided, which is what those
tests assert.

**A flush that throws.** `runAfterFinalize` runs when a flush finalizes, and a flush that
throws does not finalize (`build_owner.dart:962-973`). The disposal then waits for the next
flush that finishes, as it does today for a value that was replaced.

One case is left to genesis-h23. A `State` that keeps a handle from `watch<Service>()`, with
the non-nullable type, throws in `didChangeDependencies` when the service goes absent, before
it can let go of the old one. The next flush that finishes disposes the old service while that
state still holds it. A component that accepts absence writes `Service?` and is not affected:
it takes back what it left with the old service in the same flush, before the disposal.

**Which `dispose` callback.** The one of the configuration the provider was mounted with, as
today (`provider.dart:602`, `:650`).

## 7. `StateNotifierProvider` and the locator (Q4)

### 7.1 The provider

```dart
final class StateNotifierProvider<Controller extends StateNotifier<Value>, Value>
    extends InheritedProvider<Controller> {
  const StateNotifierProvider({
    required Controller Function(BuildContext context) create,
    super.child,
    super.key,
  });

  const StateNotifierProvider.value({
    required Controller value,
    super.child,
    super.key,
  });
}
```

It is two elements. The provider itself provides `Controller`. Its state's `buildWithChild`
returns a private `InheritedProvider<Value>` over the child, which is given the notifier in its
configuration, listens to it, and provides its state. Nothing in it looks the notifier up.

`flutter_state_notifier`'s is `StateNotifierProvider({Key? key, required Create<Controller>
create, bool? lazy, TransitionBuilder? builder, Widget? child})` and `.value({Key? key,
required Controller value, TransitionBuilder? builder, Widget? child})`
(`flutter_state_notifier.dart:157-178`).

Ownership and delivery are as today: the tree disposes a notifier that `create` returned, after
the subtree; it only stops listening to one given to `.value`; a change of state is delivered
after the running flush (section 5.4).

The inner provider subscribes in its `initState`, so the first state is taken inside its own
build. A state the notifier sets while the outer provider is rebuilding, in its `initState()`
or its `update(watch)`, is applied in the same build. The outer provider's `buildWithChild`
returns a new inner component in every rebuild, so the inner element rebuilds; a component
identical to the last would be skipped (`element.dart:599`). And every rebuild takes a waiting
value first (5.4). Otherwise the subtree would build once with the new dependency and the old
state.

`create` that returns a notifier which already has a listener throws a `StateError`: something
else provides it. A notifier returned by two providers would be driven twice and disposed
twice. `flutter_state_notifier` asserts the same (`:246-250`, `:267-275`).

### 7.2 The locator

`genesis_tree` exports `LocatorMixin`, `Locator` and `DependencyNotFoundException` from
`state_notifier`, beside the four names it exports today. `Listener` stays out, as it does in
`flutter_state_notifier` (`:10`). The test "the library exports exactly four names of
state_notifier" in `packages/tree/test/state_notifier_provider_test.dart` changes to seven.

`StateNotifierProvider(create:)` drives a notifier that mixes `LocatorMixin` in, in the order
`flutter_state_notifier` uses (`:259-264`, `:276-297`):

1. `create` returns the notifier.
2. The provider sets `read`.
3. It calls `initState()` once.
4. It calls `update(watch)`, and calls it again whenever something `update` watched changes.

`StateNotifierProvider.value` does not drive the mixin. `flutter_state_notifier` says of its
own: "It will also not setup [LocatorMixin]" (`:170`).

What `read` and `watch` do:

| Call | Result |
|---|---|
| `read<T>()`, a provider of `T` holds a value | the value, with no dependency |
| `read<T>()`, no provider of `T` in scope, `T` non-nullable | throws `DependencyNotFoundException<T>`, as `flutter_state_notifier` does (`:105-113`) |
| `read<T>()`, the provider holds no value, `T` non-nullable | throws `DependencyNotFoundException<T>`. `flutter_state_notifier` converts only `ProviderNotFoundException` (`:107-111`) and lets `provider`'s `ProviderNullException` through |
| `read<T?>()`, none in scope or none held | null |
| `read` inside `update` | throws a `StateError`, in every build mode |
| `read` once the provider's element is inactive or unmounted | throws a `StateError`, as every lookup from an element that has left the tree does (D4 of the kept-handle entry) |
| `watch<T>()` inside `update` | as `read`, and registers the dependency |
| `watch`, called after `update` has returned | throws a `StateError`: the provider revokes the function it passed when `update` returns |

Both functions go through the provider's `context`, which throws while the element is inactive
and after it is unmounted; `Element`'s own lookup refuses only the inactive element
(`element.dart:141-163`). The refusal inside `update` puts back the locator that was set
before it, so the mixin's `debugMockDependency` and `debugUpdate` keep working.

The row for an element that has left the tree is how the kept-handle rule reaches a notifier. Its `dispose` runs after
the subtree is unmounted, when its provider's element has left the tree, so `read` throws
there. A notifier that must call something at its disposal takes it with `watch` in `update`,
keeps it, replaces it when `update` runs again, and calls what it kept from `dispose`. `read`
is for a call made now, from a method that an event calls.

`genesis_lint` follows (bead 11):

- `no_stored_read` reports a stored value from `LocatorMixin.read` and from
  `Provider.of(context, listen: false)`. Its test for a provider read needs an extension method
  declared in `genesis_tree` today (`packages/lint/lib/src/tree_types.dart:49-54`), and
  `LocatorMixin.read` is a getter of another package.
- `watch_not_read_in_build` reports `Provider.of(context, listen: false)` in a build.
- `InheritedProviderState.buildWithChild` counts as a build method, which only a `Component`
  or a `State` has today (`tree_types.dart:36-42`).

### 7.3 What is removed, and who used it

Removed from `genesis_tree` with no deprecated alias: `TreeLifecycleParticipant`,
`LifecycleProvider`, `LifecycleProviderCreate`, `TreeDependencyScope`, `TreeSnapshotReader`
and `TreeWatchingReader`. The files `lifecycle_provider.dart` and
`tree_lifecycle_participant.dart` are deleted.

Every user, by `git grep` on tracked files on 2026-12-26:

| Where | File and line | What it moves to |
|---|---|---|
| genesis, `feature/render-tree` | `packages/tree/lib/src/lifecycle_provider.dart`, `packages/tree/lib/src/tree_lifecycle_participant.dart` | deleted |
| genesis | `packages/tree/lib/genesis_tree.dart:38`, `:45` (the two exports) | deleted |
| genesis | `packages/tree/test/lifecycle_provider_test.dart` (the whole file; first use at `:6`) | deleted; the same cases are pinned for `LocatorMixin` in the test of `StateNotifierProvider` |
| genesis | `packages/tree/test/provider_lifecycle_regression_test.dart:67`, `:330`, `:335` | the failed-mount case is rewritten for a `StateNotifierProvider` |
| genesis | `packages/tree/test/watch_nullability_test.dart:152`, `:172`, `:193`, and the reader tests at `:367-421` | rewritten for `LocatorMixin.read` and `update(watch)` |
| genesis | `packages/tree/CHANGELOG.md:18`, `:38`, `:41`, `:42` | history, left as it is; the removal gets its own entry |
| genesis | `packages/lint/test/support/tree_rule_test.dart:50`, a stub of `TreeSnapshotReader`, and `packages/lint/test/no_stored_read_test.dart:425`, the test that a `read` of that class is silent | the stub and the test are rewritten for `LocatorMixin`, whose `read` the rule now reports (bead 11) |
| genesis | `docs/component-element-migration.md:64-65` | the sentence is corrected |
| grid, `main` at `b08fa814` | `packages/grid_core/test/structure/admission_test.dart:92`, a type name in a lint's list of types that keep state | the name is dropped from the list; `LocatorMixin` takes its place if the lint should cover a notifier |
| lenny, `main` at `1640973` | none | nothing |

No `lib` directory in genesis outside `packages/tree` names them, and nothing in the `lib` of
the grid or of lenny does.

Two repositories that the bead does not ask about do use them: `the_grid`
(`packages/grid_engine/lib/src/circuit/capability_host.dart:172`, `:206`, `:1406`;
`packages/grid_engine/lib/src/sdk/allocation.dart:445`; and 18 test files) and `power_station`
(four files under `packages/github_grid_assets/lib` and `packages/grid_assets/lib`, and one
test helper). Both were last committed on 2026-10-03 and both pin `genesis_tree: ^0.4.0`. They
move to nothing: they stay on the version they pin.

What the removal gives up:

- **`TreeDependencyScope.isCurrent`.** Late asynchronous work asked it whether a newer pass had
  superseded it. A notifier counts its own passes:

  ```dart
  var _pass = 0;

  @override
  void update(Locator watch) {
    final pass = ++_pass;
    final client = watch<Client>();
    client.fetch().then((result) {
      if (pass != _pass || !mounted) return;
      state = result;
    });
  }
  ```

- **Readers that expire with the call.** `read` stays on the notifier for its whole life, which
  is what lets a method use it. The refusal after the element has left the tree and the lint
  stand in for the expiry.
- **A lifecycle for an object that is not a notifier.** Such an object is created and disposed
  by `Provider`, follows other values through a `ProxyProvider`, or gets a provider of its own
  on `InheritedProvider`.
- **A lifecycle for an adopted object.** `LifecycleProvider.value` drove a participant that
  another owner held. `StateNotifierProvider.value` does not drive the mixin.

## 8. `select`, `Consumer` and `Provider.of` (Q1)

### 8.1 `select`

```dart
extension ProviderBuildContext on BuildContext {
  T watch<T>();
  T read<T>();

  /// The part of the nearest [T] that [selector] returns. The element
  /// rebuilds only when that part changes.
  R select<T, R>(R Function(T value) selector);
}
```

It is `provider`'s signature (`inherited_provider.dart:250`). It needs no new member on
`BuildContext`: the selector is the aspect of the dependency, which
`dependOnInheritedValueOfExactType` already takes (`element.dart:95`). `select` passes a
private aspect that carries the selector; the provider's element runs it against the value,
keeps the result with the dependent, and `select` returns that result. `InheritedProviderElement`
accepts such an aspect where `_ProviderInheritedElement` rejects every aspect today.

The rules:

- **From a build only.** The provider's element refuses a selector from a dependent that is
  not building, with a `StateError` in every build mode. For that, `BuildableElement` records
  while its `build` runs, package-internally. The guard's phase cannot serve: it is the same
  for the whole owner, and a first build under `mountRoot` has no phase. `provider` asserts
  (`:270-274`).
- **The comparison is `provider`'s**: `DeepCollectionEquality` (`:297`), so a selector that
  returns a new list with equal contents does not rebuild. `genesis_tree` takes
  `package:collection` as a dependency for it.
- **A dependent on the whole value stays one** (`:444`), including one that took it with `watch`
  in `didChangeDependencies`, which does not run again in each build.
- **The selectors held for a dependent are those of its last build.** When a dependent begins a
  rebuild, each inherited element it depends on is told, and a provider's element drops the
  selectors it holds for that dependent. The call is made where `Element.rebuild` already tells
  the owner (`element.dart:210`), over the dependencies the element already holds; `Element`
  gains no field. This is a change to the spine. `inherited.dart:231-236` records that such
  narrowing "would need a per-build dependency reset on `Element`, which the spine deliberately
  does not have"; `InheritedModel` keeps its recorded limit. `provider` clears with a flag that
  a microtask sets (`:457-464`), which does not work here, because several flushes can run
  with no microtask between them.
  A dependent that leaves the tree releases its selectors with its dependency.
- **A dependent that registered a selector in an earlier build and none in its last is not
  notified**, unless its last build threw. This is the opposite of `InheritedModelElement`,
  where no aspect means the whole value (`inherited.dart:242-246`).
- **A dependent whose last build threw is always notified.** Its build may have failed before
  it reached `select`, and nothing else would build it again when the value returns. `Element`
  records the failure already (`_buildFailed`, `element.dart:271`); the provider's element
  reads it package-internally. For the same reason a selector is registered before it runs,
  and one that has no result yet, because it threw or `T` was absent, counts as changed.
- **At a notification**, a dependent that holds only selectors and is already dirty is skipped,
  as in `provider` (`:483-489`). A dependent on the whole value is always told, dirty or not:
  a `State` that is dirty from `setState` still needs `didChangeDependencies`. For the others
  each selector runs against the new value, and the first result that differs rebuilds the
  dependent. A selector that throws rebuilds the dependent, whose build then meets the error.
  A value that goes absent rebuilds every dependent that selected.
- **Where it is refused.** A provider's own element is not a `BuildableElement`, so `select` in
  a proxy's `update` and in `buildWithChild` throws; they use `watch`. So does `select` on a
  context captured by the builder of a `Watch`, which gets no context of its own.
- **An absent `T` follows `watch<T>`**: a `StateError` for a non-nullable `T`, and the selector
  is given null for a nullable one.
- **`select` reaches a provider only.** On a plain `InheritedComponent<X?>`, which `watch`
  finds, it throws the `ArgumentError` every aspect gets there (`inherited.dart:73`).

### 8.2 `Consumer`

```dart
final class Consumer<T> extends SingleChildStatelessComponent {
  const Consumer({required this.builder, super.child, super.key});

  final Component Function(BuildContext context, T value, Component? child) builder;
}
```

It is `provider`'s `Consumer<T>` (`consumer.dart`): it calls `builder` with
`Provider.of<T>(context)` and its child. The child is optional, as in `provider`; a
`Consumer` with no child and outside a `MultiProvider` passes null to `builder`. For that it
overrides `build`, because `SingleChildStatelessComponent.build` throws when there is no child
(`single_child.dart:113-123`).

A `select` inside the builder of a `Consumer<T>` of the same `T` saves nothing: the `Consumer`
depends on the whole value.

### 8.3 `Provider.of`

`static T of<T>(BuildContext context, {bool listen = true})` is `provider`'s
(`provider.dart:306`). `watch<T>()` is `Provider.of<T>(context)` and `read<T>()` is
`Provider.of<T>(context, listen: false)`, as there (`:683`, `:727`).

With `listen: true` it has `watch`'s rules and no others. A `State` and a provider are held to
the phases by the guard, as today. A stateless component is not: a `watch` from one of its
event handlers registers a dependency, as on the branch today. `provider` asserts that a
listening call is made in a build or in a provider's `update` (`:307-310`); this design does
not add that check to `watch`.

### 8.4 What is not taken

| `provider` has | genesis | Why |
|---|---|---|
| `lazy` | No parameter. A provider's value is created at mount, always. | The owner: "Provider is life-cycle management." A provider's `create` is what mounting it does. `provider` creates at the first read unless `lazy` is false (`inherited_provider.dart:556`), so there a `create` runs inside whichever call reads first: another element's build, or an event handler. |
| `builder` on every provider | Not taken. | A callback for what a component beneath the provider does. |
| `Selector`, `Selector0` to `Selector6` | Not taken. | `select` does it without an element. |
| `Consumer2` to `Consumer6` | Not taken. | The ruling names `Consumer<T>`. |

The absence of `lazy` is the difference most likely to surprise a reader who knows `provider`.
The README of `genesis_tree` says it in the first paragraph about providers.

## 9. `MultiProvider`, and `.value` by name (Q2)

```dart
class MultiProvider extends Nest {
  const MultiProvider({
    required List<SingleChildComponent> providers,
    super.child,
    super.key,
  }) : super(children: providers);
}
```

`provider`'s is `MultiProvider({Key? key, required List<SingleChildWidget> providers, Widget?
child, TransitionBuilder? builder})`, and it extends `Nested` (`provider.dart:61`, `:125-129`).
`Nest` stays as the generic chain.

`provider`'s `MultiProvider` also merges the leading run of its providers so that each of
them costs one element (`_collapseProviders`, `:140-172`). The run ends at the first entry that
is not an `InheritedProvider` (`:147-163`), and the rest pass through unmerged; a
`StateNotifierProvider` of `flutter_state_notifier` ends it. In genesis after this design, a
provider in a chain is two elements: the chain's hook and the provider. Merging would make it
one. The owner ruled that
this is measured before it is built; section 12 has a spike for it.

`Provider.value` and `StateNotifierProvider.value` take `value:` by name, as `provider`
(`:271-273`) and `flutter_state_notifier` (`:173-175`) do. The grid has 93 positional
`Provider<...>.value(` calls in its `lib` directories to change, and 213 more in 50 other
files, mostly tests. genesis has one outside `packages/tree`:
`packages/typesetting/test/render_region_test.dart:426`.

## 10. `Availability<T>` stays in the grid (Q9)

`Availability<T>` (`grid/packages/grid/lib/src/availability.dart:42`) is used only in the
grid: by that file, by `grid_workflows/lib/src/harness/interactive.dart`, by one example and
by tests. `Failed(error, retryAt)` carries the grid's retry policy. After sections 3
and 4 the cluster needs nothing from it: a service that may be absent is a nullable provider,
and a live thing whose readiness changes is a value its owner provides. The grid's
`AvailabilityProvider` is already `Provider<Availability<T>>.value(...)`. Neither `provider`
nor `state_notifier` has a counterpart. The question returns when `Process` in the
command-line package (genesis-ax3) gives the type a second user.

## 11. Every name beside its counterpart

"Not taken" means genesis has no such name. Section 13 lists what is added, renamed and
removed as signatures.

| genesis | `provider` / `flutter_state_notifier` | Difference kept | Reason |
|---|---|---|---|
| `InheritedProvider<T>`, abstract, with `InheritedProviderState` | `InheritedProvider<T>` with a callback constructor, an `InheritedProvider.value` constructor (`inherited_provider.dart:82`) and a private `_DelegateState` | The state and its hooks are public; there is neither constructor. | An interface with protected hooks comes before a callback (the owner, 2026-12-24). |
| `InheritedProviderState.hasValue`, `.value`, `.setValue` | `InheritedContext<T>` with `value`, `hasValue`, `markNeedsNotifyDependents` (`:319-338`) | The members are on the state, and there is no context subtype. | A custom provider holds its state, not its element. |
| `InheritedProviderElement<T>`, one element | `_InheritedProviderElement` and `_InheritedProviderScopeElement`, two | One element. | Cost on the tree. |
| `Provider({create, dispose, child, key})` | `Provider({key, create, dispose, lazy, builder, child})` | No `lazy`, no `builder`. | Section 8.4. |
| `Provider.value({value, child, key})` | `Provider.value({key, value, updateShouldNotify, builder, child})` | No `updateShouldNotify` parameter, no `builder`. | The hook on the state is the interface; a parameter is a callback and waits until it is asked for. |
| `ProviderCreate<T>` | `Create<T>` | The name. | `Create` is a general name to put in every consumer's scope. |
| `ProviderDispose<T> = void Function(T value)` | `Dispose<T> = void Function(BuildContext context, T value)` | The name and the missing context. | Nothing is looked up at disposal; a context there throws on every member but `mounted`. |
| `Provider.of<T>(context, {listen})` | the same | Throws `StateError` for an absent `T`. No check that a listening call is made in a build. | `genesis#watch-nullability-follows-the-type-argument` D1; section 8.3. |
| `ProviderBuildContext.read`, `.watch`, `.select` | `ReadContext.read`, `WatchContext.watch`, `SelectContext.select` | One extension, not three. | The extension's name is written only in a `show` clause, and the grid has it there today. |
| `StateError`, one message that names both causes | `ProviderNotFoundException`, `ProviderNullException` | The type, and one error for two. | D1 of the nullability entry; section 4. |
| `ProxyProvider0<R>`, `ProxyProvider<T, R>` to `ProxyProvider6` | the same | No `lazy`, `builder` or `updateShouldNotify` parameter. A required input that is absent means no value; `provider` throws from `Provider.of`. | Section 8.4; D3 of the nullability entry. |
| `ProxyProviderBuilder<T, R>` to `ProxyProviderBuilder6` | the same | None. | |
| `MultiProvider({providers, child, key})` | `MultiProvider({key, providers, child, builder})` | No `builder`. No merging until it is measured. | Section 8.4; row 8 of section 1. |
| `Nest`, `SingleChildComponent`, `SingleChildStatelessComponent`, `SingleChildStatefulComponent`, `SingleChildState` | `Nested`, `SingleChildWidget`, `SingleChildStatelessWidget`, `SingleChildStatefulWidget`, `SingleChildState` (`package:nested`) | `Nest` for `Nested`; `Component` for `Widget`. | `Component` is genesis's word for `Widget` throughout. `Nest` stays by row 8. |
| not taken | `SingleChildBuilder` (`package:nested`) | | A callback component; this design adds no user for it. |
| `Consumer<T>` | `Consumer<T>` | None. | |
| not taken | `Consumer2` to `Consumer6`, `Selector`, `Selector0` to `Selector6` | | Section 8.4. |
| `StateNotifierProvider({create, child, key})` | `StateNotifierProvider({key, create, lazy, builder, child})` | No `lazy`, no `builder`. Two elements, not five. `read` is refused inside `update` in every mode, not under `assert` only (`:281-288`). `update(watch)` runs when a watched value changes and not on every rebuild of the parent. | Section 8.4; cost; release invariants; the mixin's `update` cannot see the new configuration. |
| `StateNotifierProvider.value({value, child, key})` | `StateNotifierProvider.value({key, value, builder, child})` | No `builder`. | Section 8.4. |
| `StateNotifier`, `RemoveListener`, `ErrorListener`, `StateNotifierListenerError`, `LocatorMixin`, `Locator`, `DependencyNotFoundException` | the same, exported from `state_notifier` | `flutter_state_notifier` hides `Locator` (`:10`), and `provider` declares the same typedef (`provider.dart:743`). genesis exports `state_notifier`'s. | genesis has one declaration of it. |
| not taken | `StateNotifierBuilder` | | A callback; `watch` beneath a `StateNotifierProvider.value` does it. |
| not taken | `ChangeNotifierProvider`, `ChangeNotifierProxyProvider` and its `0` and `2` to `6` forms, `ListenableProvider`, `ListenableProxyProvider` and its `0` and `2` to `6` forms, `ValueListenableProvider`, `FutureProvider`, `StreamProvider`, `DeferredInheritedProvider`, and the typedefs `StartListening`, `DeferredStartListening`, `ErrorBuilder` | | `state_notifier` is the one reactive primitive. A stream is `Watch`, which this design does not touch. |
| not taken | the typedefs `UpdateShouldNotify`, `ProviderBuilder`, `ShouldRebuild` | | They type parameters genesis does not take: `updateShouldNotify`, and the builders of `Selector`. |
| not taken | `Provider.debugCheckInvalidValueType` (`provider.dart:418`), which rejects a `Listenable` or a `Stream` given to a plain `Provider` | | genesis has no listenable provider to send the author to. A `StateNotifier` given to a plain `Provider` is provided as a value and nothing listens to it; the README says so. |
| not taken | `ReassembleHandler`, `ProviderBinding` | | Hot reload and Flutter's devtools. |
| none | none | `ProviderScope`, `AvailabilityRegistry` are removed. | Section 3.2. |

## 12. The order of work

The owner ruled that the factory builds this on `main` after `feature/render-tree` has landed
(genesis-7wr). Every bead below is filed **deferred** and **blocked on genesis-7wr**, after he
approves this document. Each is one decided change with its tests named. Together they are one
breaking release of `genesis_tree`: the next minor version after the release that lands the
branch.

**As filed on 2026-12-26, after the approval.** Three rows of the table below were each split
in two, where both halves could ship alone, and the release became a node of its own:

| Row | Bead | Waits on |
|---|---|---|
| 1 | genesis-4xu, `ProviderScope` and `AvailabilityRegistry` are removed | genesis-7wr |
| 3, in part | genesis-1hr, `.value` takes `value:` by name | genesis-4xu |
| 2 | genesis-sa5, the lookup finds an inherited element by its type | genesis-1hr |
| 3 | genesis-4ib, `InheritedProvider` and `Provider` on it | genesis-sa5 |
| 4 | genesis-edx, refined: the proxy family and `ProxyProvider0` | genesis-4ib |
| 5, in part | genesis-5ad, `StateNotifierProvider` as two elements | genesis-4ib |
| 5, in part | genesis-786, `LocatorMixin` driven and exported | genesis-5ad |
| 6 | genesis-gve, the lifecycle participant family is removed | genesis-786 |
| 7 | genesis-1i0, `context.select` | genesis-edx |
| 8, in part | genesis-9fp, `Provider.of` | genesis-4ib |
| 8, in part | genesis-3is, `Consumer<T>` | genesis-9fp |
| 9 | genesis-17j, `MultiProvider` | genesis-4ib |
| 10 | genesis-c0i, the spike | genesis-4ib, genesis-17j |
| 11 | genesis-uj9, `genesis_lint` | genesis-786, genesis-9fp |
| 12, in part | genesis-1qq, the versions, the CHANGELOG and the README | every build bead above |
| 12, in part | genesis-9uy, the release node, done with the owner | genesis-1qq |
| grid | grid-ayln, in the grid's store, a deferred draft | genesis-9uy |

The order differs from the table below in one place: `.value` by name is built second, before
the lookup changes, so that the beads form one chain up to genesis-4ib.

| # | Bead | Depends on | Sections |
|---|---|---|---|
| 1 | `ProviderScope` and `AvailabilityRegistry` are removed | genesis-7wr | 3.2 |
| 2 | The inherited lookup finds a provider by its type, and an inherited element may hold no value | 1 | 3.1 |
| 3 | `InheritedProvider` is the public base, and `Provider` stands on it: one element, a nullable type argument, `value:` by name | 2 | 4, 5, 6.1 |
| 4 | **genesis-edx, refined:** the proxy family stands on the base, `ProxyProvider0` is added, and a value comes and goes without a remount and is disposed when the flush ends | 3 | 6.2, 6.3 |
| 5 | `StateNotifierProvider` stands on the base as two elements and drives `LocatorMixin`; the locator names are exported | 3 | 7.1, 7.2 |
| 6 | `TreeLifecycleParticipant`, `LifecycleProvider` and `TreeDependencyScope` are removed | 5 | 7.3 |
| 7 | `context.select` | 4 | 8.1 |
| 8 | `Consumer<T>` and `Provider.of` | 3 | 8.2, 8.3 |
| 9 | `MultiProvider` | 3 | 9 |
| 10 | Spike: what a provider costs on the tree before and after, and what merging the providers of a `MultiProvider` would save | 3, 9 | 9 |
| 11 | `genesis_lint` knows `LocatorMixin.read`, `Provider.of` and `buildWithChild` | 5, 8 | 7.2 |
| 12 | The README, the migration notes and the release of `genesis_tree` | 1 to 9, 11 | all |

Notes on the order:

- **The scope goes first.** The registry serves no watcher on the branch as it is: a proxy that
  starts to provide remounts what is beneath it, and a move by a global key re-resolves by
  itself (section 3.2). Removing it first means the later beads never have to keep its
  announcements alive on a new element. Bead 1 carries one test for each case of section 3.2,
  among them a keyed provider that an inserted link pushes down a `Nest`
  (`[P]` becomes `[X, P]`), whose leaf survives and is resolved again. Among the tests of
  `packages/tree/test` it deletes those that pin the registry: the availability and registry
  groups of `provider_test.dart` (from `:776` and `:847`), the sibling cases of
  `proxy_provider_test.dart:655` and `state_notifier_provider_test.dart:442`,
  `binding_test.dart:511-546`, and `watch_nullability_test.dart:354-363` and `:547-606`. Five
  other files mount a scope only as a wrapper and lose it: `watch_nullability_test.dart:293`,
  `binding_frame_count_regression_test.dart:416`, `provider_lifecycle_regression_test.dart:247`,
  `global_key_test.dart:131` and `tree_lifecycle_phase_test.dart:259`.
- **Bead 3 changes every caller of `Provider.value`** in genesis, because the value is then
  given by name: `lifecycle_provider.dart:105`, `state_notifier_provider.dart:90` and `:176`,
  the tests of `packages/tree`, and `packages/typesetting/test/render_region_test.dart:426`.
  It leaves the proxy family on the private bases it has today; bead 4 moves the family and
  deletes those bases.
- **Beads 4, 5, 8 and 9 all follow bead 3** and are independent of each other. To keep them
  from colliding, bead 3 splits `provider.dart` along `provider`'s own file names:
  `inherited_provider.dart`, `provider.dart`, `proxy_provider.dart`, `consumer.dart`.
- **Bead 7 follows bead 4.** Until the proxy family is on the base, its element rejects every
  aspect, and `select` on a proxy's value would throw.
- **Bead 5 changes the test** "the library exports exactly four names of state_notifier" to
  seven.
- **Bead 7 touches the spine**: the call that tells an inherited element that a dependent began
  a rebuild (section 8.1).
- **Bead 10 measures and builds nothing else.** If merging saves enough, it files the bead that
  builds it.
- **Bead 11 waits on a docket** for `genesis#a-value-from-read-is-not-stored` (section 13.3).
- The decisions are filed in the register when the beads are built, `accepted`, with the owner
  in `decision-makers`. Section 13.3 lists the entries they amend.

In other repositories, each filed in its own store once bead 12 has released:

| Repository | What changes |
|---|---|
| grid | 306 positional `Provider<...>.value(` calls take `value:` (93 in `lib` directories, 213 in tests and examples); 49 `ProviderScope(` calls are deleted (six in `lib`); `admission_test.dart:92` drops `TreeLifecycleParticipant`. Its `ProvidingEffect` classes are the subject of grid-6158, whose draft has a step mount a provider and so builds on what a provider is here. |
| lenny | Nothing today. `grid_assets/leonard_grid_assets` pins `genesis_tree: ^0.4.0`; it gets a bead when it moves to the new version. |

Not part of this work: `ProcessProvider` and `Process` (genesis-ax3), a build that throws
(genesis-h23, which section 6.3 hands one case), the test harness (genesis-0g2).

## 13. Signatures added, renamed and removed

### 13.1 Added

```dart
// inherited_provider.dart
abstract class InheritedProvider<T> extends Component implements SingleChildComponent;
abstract class InheritedProviderState<T, P extends InheritedProvider<T>>;
final class InheritedProviderElement<T> extends InheritedElementBase with SingleChildElementMixin;
// members: section 5.1

// provider.dart
static T Provider.of<T>(BuildContext context, {bool listen = true});
R ProviderBuildContext.select<T, R>(R Function(T value) selector);
class MultiProvider extends Nest;                       // section 9

// proxy_provider.dart
final class ProxyProvider0<R> extends InheritedProvider<R>;   // section 6.2

// consumer.dart
final class Consumer<T> extends SingleChildStatelessComponent;  // section 8.2

// genesis_tree.dart, added to the export of package:state_notifier
LocatorMixin, Locator, DependencyNotFoundException

// element.dart, package-internal
bool InheritedElementBase.providesExactType<T>();
void InheritedElementBase.dependentRebuilding(Element dependent);   // section 8.1

// buildable_element.dart, package-internal
whether the element's build is running                              // section 8.1

// element.dart, package-internal
whether the element's last build threw (a reader for _buildFailed)   // section 8.1

// pubspec.yaml of genesis_tree
collection: a dependency
```

### 13.2 Changed and renamed

| Before | After |
|---|---|
| `final class Provider<T extends Object> extends _ProviderComponentBase<T>` | `final class Provider<T> extends InheritedProvider<T>` |
| `const Provider.value(T value, {child, key})` | `const Provider.value({required T value, child, key})` |
| `typedef ProviderCreate<T extends Object>`, `ProviderDispose<T extends Object>` | the same without the bound |
| `final class ProxyProvider<T, R extends Object>` to `ProxyProvider6` | the same without the bound on `R`, extending `InheritedProvider<R>` |
| `ProxyProviderUpdate<T, R>`, `ProxyProvider2Update` to `ProxyProvider6Update` | `ProxyProviderBuilder<T, R>`, `ProxyProviderBuilder2` to `ProxyProviderBuilder6` |
| `final class StateNotifierProvider<Controller extends StateNotifier<Value>, Value extends Object> extends SingleChildStatelessComponent` | `final class StateNotifierProvider<Controller extends StateNotifier<Value>, Value> extends InheritedProvider<Controller>` |
| `const StateNotifierProvider.value(Controller value, {child, key})` | `const StateNotifierProvider.value({required Controller value, child, key})` |
| `T? InheritedElementBase.getValueAs<T>()`, null means no match | null means the element holds no value; the match is `providesExactType<T>()` |
| `watch<T>()` and `read<T>()` throw for a `T` with no provider in scope | they throw as well when the provider holds no value, and the message names both causes |

### 13.3 Removed

```dart
final class ProviderScope
final class AvailabilityRegistry                       // @visibleForTesting
final class LifecycleProvider<T extends TreeLifecycleParticipant>
typedef LifecycleProviderCreate<T extends TreeLifecycleParticipant>
mixin TreeLifecycleParticipant
abstract interface class TreeSnapshotReader
abstract interface class TreeWatchingReader
abstract interface class TreeDependencyScope
```

Register entries this amends, each through the docket when the beads are built:

| Entry | What changes |
|---|---|
| `genesis#watch-nullability-follows-the-type-argument` | D2's mechanism: a provided value may be absent while its provider is found. D3: a proxy that lacks an input stays mounted and holds no value. Its sentence "The `AvailabilityRegistry`'s pending-by-type watch is unchanged" ends. Its surfaces name the two deleted files. |
| `genesis#state-notifier-is-the-reactive-primitive-of-genesis` | D3 held the locator back "until genesis has designed it". The new entry is that design. |
| `genesis#a-kept-handle-is-watched-and-nothing-is-looked-up-at-disposal` | D5 gains the case of a value that goes absent. Its surfaces gain the new provider files. |
| `genesis#a31-branch-purity-invariant-lazy-dependent-set-decider-nico` and Decision 3 of `genesis#adr-0001-foundations` | Inherited-value propagation, the exception they sanction, gains one call: an element that begins a rebuild tells the inherited elements it depends on (section 8.1). `Element` gains no field. |
| `genesis#lifecycle-phase-guard-is-public-tree-api` | Unchanged in force. `InheritedProviderElement` is one more driver that uses the guard, and `LifecycleProvider` is one fewer. |
| `genesis#a-binding-drives-the-frame-and-each-renderer-has-its-own-vocabulary` | D5 says "The provider registry and the notifier provider deliver through it when the tree has a binding". The registry is removed, and the delivery of a notifier's change moves into the base of every provider. |
| `genesis#a-value-from-read-is-not-stored` | Its Confirmation says the entry is falsified by a report "on a `read` declared outside `genesis_tree`". `LocatorMixin.read` is declared in `state_notifier`, so bead 11 needs that clause changed before it reports there. |
| `genesis#a-failed-build-leaves-no-element-unheld-and-is-finished` | Its surfaces name `lifecycle_provider.dart`, which is deleted, and `provider.dart`, which is split. |

## 14. Proposals that no ruling covers

These follow from the rulings but the owner did not rule on them. He approves them with the
document or changes them.

1. **`ProviderScope` has no case left** (section 3.2). A reading of the code and its tests. The
   adversarial review tried to break it and could not: a key on the watcher's ancestor, a key
   on the provider, a keyed link pushed down a `Nest`, links of one type, and the elements of
   the other genesis packages that own children.
2. **A provider with no value shadows an outer one** (section 3.1). The owner approved it as
   part of Q7; it is listed because it changes what a withholding proxy does today.
3. **`buildWithChild` on the state** (section 5.1). It exists so that `StateNotifierProvider`
   is two elements and not three, and the proxy family runs `update` in it.
4. **When a change of value takes effect** (section 5.4): at once in the provider's own
   rebuild, later otherwise; every rebuild takes a waiting value first; an immediate change
   discards one that is waiting; `setValue` throws after unmount.
5. **A provider that disposes its values notifies for every value that is not identical**
   (section 5.4). The proxy family does. It costs a rebuild of the dependents when `update`
   returns an equal new value, and it closes a fault the branch has today, where the old value
   is disposed and nobody is told.
6. **With a `create`, a proxy's `update` receives null only after it returned null itself**:
   `create` runs again when a lost input returns (section 6.2). Without this, the ruling on Q8
   makes `previous!` throw after a loss.
7. **An inherited element is told when a dependent begins a rebuild** (section 8.1). `select`
   needs it, and it is a change to the spine.
8. **`LocatorMixin.update(watch)` does not run on a rebuild of the parent** (section 11).
   `flutter_state_notifier` runs it then.
9. **`read<T>()` on a notifier throws `DependencyNotFoundException<T>`** both when no provider
   is in scope and when it holds no value, and a `StateError` for a call the lifecycle refuses
   (section 7.2).
10. **`package:collection` becomes a dependency of `genesis_tree`** for `select`'s comparison
    (section 8.1). The alternative is the same comparison written in `genesis_foundation`.
11. **One error message for both causes of absence** (section 4). Two messages need a new
    member on `BuildContext`, which every implementer of it would have to add.
12. **The typedef names**: `ProxyProviderBuilder` taken from `provider`; `ProviderCreate` and
    `ProviderDispose` kept (section 11).
13. **One extension, `ProviderBuildContext`**, where `provider` has three (section 11).
14. **The hook for a new configuration is named `didUpdateComponent`**, after Flutter's
    `State.didUpdateWidget` (section 5.1). The recommendation the owner approved under Q3 called
    it `didUpdateProvider`. genesis's `State` has no such hook today.
15. **`StateNotifierProvider` refuses a notifier that already has a listener** (section 7.1),
    and does not set the notifier's `onError`, which `flutter_state_notifier` points at
    Flutter's error reporting (`:252-258`). An error from a listener goes to the zone, as
    `state_notifier` does when `onError` is null (`state_notifier.dart:232-236`), and the
    assignment to `state` then throws `StateNotifierListenerError` to its caller (`:239-241`),
    as it always does.
16. **`watch` outside a build is not refused for a stateless component** (section 8.3). It is
    today's behaviour and `provider` asserts against it.

## 15. Review

Three reviewers read the first draft against the code on 2026-12-26, before the owner did: one
checked every claim about `provider`, `state_notifier`, `flutter_state_notifier` and `nested`
against their source; one checked every claim about genesis, the grid and lenny and repeated
the search for users; one tried to break the design, and read the revision a second time. What
they found is in the text above. The largest changes they caused: bead 1 moved to the front; a
provider that disposes its values always notifies (proposal 5); `create` runs again after a
loss (proposal 6); `select` got its mechanism in the spine and its rule for a build that threw
(proposal 7); the rules for a waiting value and for which values are disposed (section 5.4);
and one case of a flush that throws went to genesis-h23 (section 6.3).
