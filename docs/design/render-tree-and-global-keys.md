# The render tree and global keys

**Status:** draft for the owner's approval. Nothing is built from it until he approves it.
**Replaced in part (2026-12-25):** the formatter contract and the `Report` row of section 7.1,
and all of section 7.3, are replaced by `docs/design/data-renderer-changes-and-perception-retired.md`
on the branch `design/genesis-26p`, which follows the owner's rulings of 2026-12-25 and awaits his
approval. `genesis_perception` is retired and does not move onto the render tree.
**Bead:** genesis-l71.
**Date:** 2026-12-24.
**Author:** drafted by an AI with Nico Spencer in the design session of 2026-12-24. His rulings
from that session are listed in section 1; everything else is a proposal.
**Read against:** `packages/tree` at `e3e4b48`, `packages/typesetting`, `packages/perception`,
and the grid repository's `packages/grid_core/lib/src/tree/effect.dart`.

The sample code in this document is a sketch. The types it uses do not exist yet and none of it
has been compiled.

---

## 1. What is ruled

The owner's rulings, from the bead and from the session that wrote this document.

| # | Ruling | Source |
|---|---|---|
| R1 | There are three layers with a clear boundary: configuration (`Component`), reconciliation (`Element`) and a third tree that shows. | bead |
| R2 | The third tree is a real tree of its own. It is not a set of objects hung on elements. | bead |
| R3 | The third tree shows and does nothing else. Nothing reconciles against it and nothing reads it to decide what runs. | bead |
| R4 | A process belongs to a service. The service is provided by a provider that wraps only the part of the tree that needs it. The third tree shows the state the domain projects. The framework knows nothing of processes. | bead |
| R5 | Nothing reads the context at disposal. No `dispose` is awaited. | bead |
| R6 | The spine takes Flutter's full inactive lifecycle. | session |
| R7 | `GlobalKey`, with a convenience key that takes its identity from a value. The registry is on `BuildOwner`, as in Flutter. There is no `GlobalKeyScope`. | session |
| R8 | Each renderer uses the vocabulary that fits it, on a shared base. | session |
| R9 | `genesis_typesetting` and `genesis_perception` both move onto the third tree, typesetting first. | session |
| R10 | The data vocabulary is taken from perception and vended from `genesis_tree` as an optional default renderer and as a test surface. `Sequence` is added to it. | session |
| R11 | The node cluster takes the `Render` names. "Artifact" is the end composite a renderer produces, not a node. | session |
| R12 | A handle that is taken from the context and kept is watched. A listener keeps its handle to the producer so that it can call the producer at its own disposal. This is the one correct pattern and it is documented as a principle. | session |
| R13 | `state_notifier` is genesis's reactive primitive, as `ChangeNotifier` and `ValueNotifier` are Flutter's. Its Locator interface stays hidden until it is designed (genesis-mcx). genesis has its own `StateNotifierProvider`. | session |
| R14 | The provider and notifier APIs align with the `provider` and `state_notifier` packages, so that an agent trained on Flutter finds what it expects. | session |
| R15 | The names `TreeBinding`, `GlobalValueKey`, `RenderOwner` and the two library names of section 9. | session |

## 2. The three layers

| Layer | Type | What it is | Flutter's name |
|---|---|---|---|
| Configuration | `Component` | immutable description | `Widget` |
| Reconciliation | `Element` | mounted identity, state, providers, lifecycle | `Element` |
| Rendering | `RenderObject` | what is shown: a projection of configuration and state | `RenderObject` |

A renderer reads a render tree and produces an artifact: a JSON document, a markdown page, a
frame of terminal cells.

A program on these layers is a Flutter application without a graphics renderer. Services and
domain objects are reference types that providers hold. Components read them through the
context. A render component builds a node from what its context can see.

## 3. The lifecycle of an element

### 3.1 Today

An `Element` is mounted once and unmounted once, with nothing between.

- `elementId` is `late final` and is assigned inside `mount` (`element.dart:37`, `:245`). A
  second `mount` throws.
- `_parent` is private (`:160`). Only `mount` and `unmount` write it.
- Reconcile calls `child.unmount()` at once, at four sites (`:324`, `:337`, `:391`, `:394`).
- A parent's `State.dispose` runs before its subtree is unmounted (`stateful.dart:142-148`). A
  provider's element works around that so that its value outlives its subtree
  (`provider.dart:17-22`).

### 3.2 Flutter's lifecycle, taken whole

| State | Meaning |
|---|---|
| initial | Created and not yet mounted. |
| active | In the tree. It builds and it can look up its ancestors. |
| inactive | Removed from its parent during this flush. Nothing is torn down: its `State`, its children and every value it provides are alive. It does not build. |
| defunct | Unmounted. Its `State` is disposed. It never returns. |

The moves between them:

| From | To | When |
|---|---|---|
| initial | active | `mount`. |
| active | inactive | Reconcile drops it. `updateChild` and `updateChildren` call `deactivateChild` where they call `unmount` today. `deactivate` runs on every element of the subtree. |
| inactive | active | A parent in the same flush builds a component that carries the same global key. `activate` runs on every element of the subtree. |
| inactive | defunct | The flush ends and nobody took it. `unmount` runs, children before parents. |

### 3.3 What changes, by file

| File | Change |
|---|---|
| `element.dart` | The four states. `deactivateChild`, `deactivate`, `activate`. `forgetChild`, by which a parent drops a child that another parent took while it was still attached. `updateChild` and `updateChildren` deactivate what they drop, and take an inactive element by its global key before they create one. `unmount` no longer tears down children: the end of the flush walks the subtree. |
| `build_owner.dart` | The registry of global keys. The set of inactive elements. `finalizeTree`, which unmounts them, deepest first and children before parents. `flush` ends with it. `unmountRoot` deactivates the root and finalizes at once. |
| `key.dart` | `GlobalKey`, `GlobalValueKey` and `GlobalObjectKey`. |
| `stateful.dart` | `State.deactivate` and `State.activate`, as in Flutter. `dispose` moves to the end of the flush. |
| Every element that owns children | Implements `forgetChild` and stops unmounting its children in `unmount`. In genesis: `BuildableElement`, `MultiChildElement`, `NestElement`, the provider elements, perception's `NodeElement`, typesetting's containers. In the grid: its own elements. |

What the implementation has to hold, each with its reason:

| Behaviour | Reason |
|---|---|
| `elementId` and `owner` do not change in a move. | The id is the element's identity for its whole life. |
| An inactive element does not rebuild. A dirty one keeps its flag and is scheduled again when it is activated. | Its ancestors are gone, so an inherited lookup has nothing to walk. |
| `deactivate` releases the element's inherited dependencies, including a miss parked with `ProviderScope`. `activate` calls `dependencyChanged()` on each element that had any. | The new position has other ancestors. `provider.dart:484` already names the case: "should reparenting ever exist". |
| `activate` sets the depth of every element in the subtree, and the owner files again any of them that sit in its dirty set. | The dirty set is ordered by depth (`build_owner.dart:23`). A depth that changes while an element is in it corrupts the order. |
| An element that is activated may build once more in the pass that activated it. | The one-build-per-pass guard (`build_owner.dart:39`, `:216`) would otherwise refuse the build its new ancestors require. A key is taken at most once per pass, so the pass stays bounded. |
| `mounted` is true while inactive. Every other member of the context handle throws while inactive. | The `State` is alive, so the element is not unmounted. |
| An inactive element left by a reconcile outside a flush, such as a direct `Element.update`, requests a flush through `onNeedsFlush`. `finalizeTree` is public for a caller that cannot wait. | Otherwise an inactive element would outlive the call that dropped it with nothing to end it. |

### 3.4 What changes for every consumer

This is the cost of taking the lifecycle whole. Each is a change in behaviour that lenny, the
grid and the genesis packages meet at the release that carries it.

| Today | After |
|---|---|
| `State.dispose` runs during the reconcile that drops the element. | It runs at the end of the flush. |
| A parent's `State.dispose` runs before its subtree is unmounted. | Children are disposed before their parents, as in Flutter. What a provider's element does specially today becomes the rule for everything. |
| A dropped element is unmounted at once and its context handle throws. | It is inactive until the flush ends: `mounted` is true and a lookup throws. |
| A test that calls `element.update` directly sees the disposal on return. | It sees it after `flush` or `finalizeTree`. |
| A `dispose` that notifies a listener above it dirties an element in the middle of the pass, which the owner refuses (`build_owner.dart:158-169`). | The pass is over when `dispose` runs, so the mark is accepted and builds in the next flush. |

## 4. Global keys

### 4.1 The types

```dart
/// A key whose identity holds across parents under one BuildOwner.
/// Equal only to itself. Held by whatever decides where the subtree goes,
/// usually a State.
class GlobalKey extends Key { ... }

/// A global key that takes its identity from a value's `==`. For a subtree
/// that data names, such as a step named by its bead id.
class GlobalValueKey<T> extends GlobalKey { ... }

/// A global key that takes its identity from an object, by `identical`.
class GlobalObjectKey extends GlobalKey { ... }
```

Any component carries a global key in its `key`, as in Flutter. `GlobalValueKey` and
`GlobalObjectKey` are subclasses of `GlobalKey` and mirror `ValueKey` and `ObjectKey` in
`key.dart`. Flutter ships only `GlobalObjectKey`, which compares by `identical`. Two equal id
strings built at run time are not identical, so an id needs the value form.

### 4.2 How a move happens

The registry is a map on `BuildOwner` from a global key to the element that carries it. When
reconcile has a component to mount whose key is a global key, it asks the registry for that
element before it creates one.

| The registry has | What happens |
|---|---|
| Nothing | An element is created, mounted and registered. |
| An inactive element whose component can be updated with the new one | It is activated under the new parent and updated. |
| An active element under another parent, because the new position is built before the old one is dropped | That parent forgets it and deactivates it. Then it is activated under the new parent and updated. |
| An element whose component cannot be updated with the new one | It is left alone. A new element is created. |

The owner holds the registry and the inactive set, so their order is fixed:

1. A take removes the element from the inactive set.
2. The end of the flush unmounts what is still inactive, deepest first.
3. Each unmount removes its key from the registry.
4. A key that was taken twice in the flush means one key at two positions. The owner throws a
   `StateError` that names the key, in release as well as debug.

### 4.3 Where a key is registered and who may look one up

This answers A40, which refused `GlobalKey` as "a hidden global side-channel" and ended: "If a
genuine global-lookup need ever appears it must be a separate, explicit, opt-in mechanism, never
the default `Key`."

- **Opt-in.** The default `Key` is unchanged. A global key is opted into by writing one. A tree
  that uses none pays one type check for each element it creates.
- **Bounded by the owner.** A key is unique under its `BuildOwner`, and an element never moves
  to another owner. Two subtrees written apart that take keys from values keep them apart in
  the value, for example by putting a station's name in it.
- **No lookup.** There is no `currentState`, `currentContext` or `currentElement`. A global key
  gives identity across parents and nothing else. Whatever needs to reach a distant part of the
  tree uses a provider.
- **Not observable between flushes.** An element is inactive only inside one flush. Code that
  runs between flushes finds it active or unmounted.

## 5. The frame

`BuildOwner.onNeedsFlush` is one callback (`build_owner.dart:31`), and `Stage` asserts that
nobody else has claimed it (`stage.dart:112-116`). Each renderer needs a step after the build.

A binding, built on `BuildOwner` and outside the tree, claims the callback and runs each frame
in order. Working name `TreeBinding`; it does what Flutter's `WidgetsBinding` does. Global keys
do not need it: they work on a bare `BuildOwner`.

| Step | What runs |
|---|---|
| 1. Build | `BuildOwner.flush()`: the dirty elements build, then whatever is still inactive is unmounted. It returns the elements it rebuilt. |
| 2. Render | Each render tree is brought up to date: children first (section 6.3), then that renderer's own passes, such as layout for typesetting. |
| 3. Paint | Each renderer whose tree changed produces its artifact. |

- The binding mounts the root component and provides itself to the tree, so a renderer's root
  finds it through the context when it mounts.
- A notification that arrives during the build from outside the element that is building is held
  by the binding and marks its dependents once the build is over. They build in the next frame.
  `ProviderScope` does this today with a private microtask (`provider.dart:470-472`); the
  binding gives it one place. Section 8.2 relies on it.
- `Stage` stops claiming the callback and stops driving frames. It stays the root of the
  terminal surface, the analogue of `RenderView`, and can sit below providers.

## 6. The render tree

### 6.1 The types

```dart
/// A node of the render tree. Knows its parent, its children and its owner.
/// Defines no layout and no format: a renderer's own subclasses do.
abstract class RenderObject {
  RenderObject? get parent;
  RenderOwner? get owner;
  void visitChildren(void Function(RenderObject child) visitor);
  void markNeedsPaint();
}

/// A component that configures a render object.
abstract class RenderComponent extends Component {
  RenderObject createRenderObject(BuildContext context);
  void updateRenderObject(BuildContext context, covariant RenderObject object) {}
}

/// The element between them. Creates the object at mount, updates it when its
/// configuration changes, and attaches it under the nearest render object above.
abstract class RenderElement extends Element { ... }

/// One per render tree. Holds what is dirty and runs the passes.
class RenderOwner { ... }
```

`RenderComponent` has two verbs, create and update. There is no start, adopt, detach or dispose,
and nothing returns a future. A render object holds what is shown and no resource.

### 6.2 How a render object finds its parent

`Element._parent` stays private. A render element with children wraps each child's component in
an inherited link that names it, and a render element that mounts reads the nearest link. This
is `RenderParentLink`, which typesetting has shipped since A23 (`render_element.dart:37`,
`:168-171`), moved into the base.

A render element overrides `deactivate` and `activate` to take its object out of its old parent
and attach it under its new one. Flutter's `RenderObjectElement` does the same.

### 6.3 The order of children

A render object's children are held as a list on the object, so a painter walks the render tree
and never touches an element.

The list is derived from element order. In the render step, a render element whose children are
dirty walks down from itself with `visitChildren`, stops at each nearest render element, and
hands the resulting list to its object. Children are dirty when:

- a render element beneath mounted, unmounted, was activated or was deactivated; or
- a multi-child element between the render element and its render children appears in the list
  `flush()` returned, which is how a reorder with no mount is seen.

Flutter threads a slot through every element instead. That does not fit here: a
`MultiChildComponent` is a container that is not a render component, so several render objects
can sit beneath one slot, which Flutter never allows.

### 6.4 The tree only shows

- `RenderElement.renderObject` is protected. The context has no way to reach a render object.
- There is no analogue of `LayoutBuilder`. No value flows from the render tree into a build.
- The grid-leasing notes on the bead ask three things of a parent. Each goes where R3 and R4 put
  it:

| Asked | Where it lives |
|---|---|
| Enumerate the processes beneath a station, ended ones included | The service holds them and projects the list. A component watches the list and builds a node for each. The render tree shows it. |
| Meter how many are live and what they hold | A value the service projects. Components watch it. |
| End the children when the parent ends | The provider's `dispose`, as its element unmounts. The service reports each end as state. |

## 7. Renderers

A renderer is a protocol on the base (its own `RenderObject` subclasses), a root component and
one or more painters. A painter turns a render tree into an artifact. One element tree can hold
several roots, each with its own render tree and `RenderOwner`, under the same providers. A
render element attaches only to a parent of its own protocol and throws at mount otherwise. A
root attaches to none.

### 7.1 The data renderer, in `genesis_tree`

The vocabulary is perception's `Node` and `Field`, and `Sequence`.

| Component | Render object | Holds |
|---|---|---|
| `Node(name, children)` | `RenderNode` | a named group |
| `Field(name, value)` | `RenderField` | a named scalar: null, bool, number, string or enum |
| `Sequence(name, children)` | `RenderSequence` | a named, ordered list |
| `Report(child)` | the root | one data tree |

Perception folds a node's children into a map by name (`serialize.dart:47`, `:49`), so two
children with the same name leave one entry. A list of steps needs `Sequence`.

A formatter is the data renderer's painter. Its contract:

- It reads a data render tree and nothing else: no element, no context, no clock.
- The same tree gives the same output.
- It writes to a sink it is handed.

```dart
sealed class RenderData extends RenderObject {
  String get name;
}

abstract interface class Formatter {
  void format(RenderData root, StringSink out);
}

final class JsonFormatter implements Formatter {
  const JsonFormatter();

  @override
  void format(RenderData root, StringSink out) =>
      out.write(jsonEncode({root.name: _value(root)}));

  Object? _value(RenderData node) => switch (node) {
    RenderField(:final value) => value,
    RenderSequence(:final children) => [for (final c in children) _value(c)],
    RenderNode(:final children) => {for (final c in children) c.name: _value(c)},
  };
}

final class MarkdownFormatter implements Formatter {
  const MarkdownFormatter();

  @override
  void format(RenderData root, StringSink out) => _write(root, out, 1);

  void _write(RenderData node, StringSink out, int depth) {
    switch (node) {
      case RenderField(:final name, :final value):
        out.writeln('- $name: $value');
      case RenderNode(:final name, :final children):
        out.writeln('${'#' * depth} $name');
        for (final child in children) {
          _write(child, out, depth + 1);
        }
      case RenderSequence(:final name, :final children):
        out.writeln('${'#' * depth} $name');
        _table(children, out); // one row per child, one column per field name
    }
  }
}
```

One tree, painted twice:

```json
{"station":{"name":"alpha","steps":[
  {"id":"grid-123","state":"live","pid":4012},
  {"id":"grid-456","state":"wanted","waitingFor":"lease"}]}}
```

```markdown
# station
- name: alpha
## steps
| id | state | pid | waitingFor |
|---|---|---|---|
| grid-123 | live | 4012 | |
| grid-456 | wanted | | lease |
```

An XML formatter is the same shape. When a command prints, once or on every frame, belongs to
the command-line package (genesis-ax3), not to the renderer.

The data renderer is also the test surface: a test mounts a tree and compares its JSON.

### 7.2 Typesetting

`RenderElement` in typesetting is both element and render object today
(`render_element.dart:80`). It splits:

- `Box`, `Text` and `Stage` become render components over cell render objects that hold `rect`
  and `flowHeight` and carry `layout` and `paint`.
- `StageBinding`'s dirty-paint set and frame pass become the `Stage` root's `RenderOwner`.
- The artifact is the ANSI frame.

This is a breaking release of `genesis_typesetting`.

### 7.3 Perception

`NodeElement` and `FieldElement` become render elements of the data renderer.
`serializePerceptionFragment` becomes the JSON formatter over the render tree. Perception keeps
its measurement rules and its own context. This is a breaking release that lenny follows, and it
comes after typesetting. The order of the release has to keep `Node` and `Field` from being
exported by two packages at once.

### 7.4 Later

A typesetting box that hosts a data tree and lays it out as a table or an outline would give any
data tree a terminal view without a second set of components. Flutter's
`RenderSliverToBoxAdapter` is the shape. Nothing in this design needs it.

## 8. Services, processes and providers

The render layer knows nothing of a process. This section says what the provider cluster has to
offer and shows the application code that results. `Process` and `ProcessProvider` belong to the
command-line component library (genesis-ax3).

### 8.1 What the provider cluster needs

| Need | Why | Tracked |
|---|---|---|
| A provider that holds no value while it stays mounted | A service comes and goes without the work beneath it being remounted. | genesis-edx, shaped by genesis-mcx |
| `StateNotifierProvider`: creates a notifier, disposes it, and provides both the notifier and the value it holds | The state-providing half of the grid's `ProvidingEffect` (R13). | genesis-oqz |
| A public base for a custom provider | `ProcessProvider` is one. The base is private today (`provider.dart:86`). | genesis-mcx |

**`state_notifier` (R13).** `genesis_tree` depends on `genesis_foundation` and `meta` today and
takes `state_notifier` 1.0.0 as its third dependency. That package depends on `meta` alone, and
the grid's `grid_core` already uses it (`ScopeFeed` is a `StateNotifier`).

- The package has no provider. It exports `StateNotifier`, `LocatorMixin`, `Locator`,
  `Listener`, `RemoveListener`, `ErrorListener`, `StateNotifierListenerError` and
  `DependencyNotFoundException`. Flutter's `StateNotifierProvider` lives in
  `flutter_state_notifier`, which is built on `provider`. genesis writes its own with the same
  name and the same shape: `StateNotifierProvider<Controller extends StateNotifier<Value>,
  Value>({create, child})` and `StateNotifierProvider.value`, providing both `Controller` and
  `Value`.
- Nothing in `genesis_tree` collides with those names today. `genesis_tree` exports
  `StateNotifier`, `RemoveListener`, `ErrorListener` and `StateNotifierListenerError` by name.
  `Listener` stays out, as it does in `flutter_state_notifier`: the name is too general to put
  in every consumer's scope.
- **The Locator interface stays hidden until it is designed.** The owner first ruled that
  genesis uses it, then on 2026-12-24: "let's hide the locator interface until we've designed
  it." `Locator`, `LocatorMixin` and `DependencyNotFoundException` are not exported, and
  `StateNotifierProvider` treats a notifier that mixes `LocatorMixin` in like any other.
- What the interface is: a notifier that mixes in `LocatorMixin` is given `read` when its
  provider creates it, has `initState()` called once, and has `update(watch)` called whenever
  something it watched changes. `read` is refused inside `update`.
- genesis already ships its own form of this: `TreeLifecycleParticipant` and
  `LifecycleProvider`, with `initState(reader)`, `didChangeDependencies(reader, scope)` and
  `dispose`. It hands a reader to each call and never leaves one on the object, and its `scope`
  tells late async work that it was superseded. The two overlap. The owner's first thought is
  to drop `TreeLifecycleParticipant`; genesis-mcx designs it (open point 1).

**Alignment with `provider` (R14).** What genesis has today: `Provider`, `Provider.value`,
`ProxyProvider` to `ProxyProvider6`, `read`, `watch`, and `Nest` where `provider` has
`MultiProvider`. A search of `packages/tree/lib` on 2026-12-24 found none of `select`,
`Consumer`, `Selector`, `InheritedProvider` or `MultiProvider`. The design bead genesis-mcx
decides which of those genesis takes; where it has the same thing, it uses the same name and signature.

### 8.2 The sample

A service owns every process it started until that process has ended. It projects the list.

```dart
sealed class ProcessState {
  const ProcessState();
}

final class Wanted extends ProcessState {
  const Wanted(this.reason);
  final String reason;
}

final class Starting extends ProcessState {
  const Starting();
}

final class Live extends ProcessState {
  const Live(this.pid);
  final int pid;
}

final class Ending extends ProcessState {
  const Ending();
}

final class Ended extends ProcessState {
  const Ended(this.report);
  final ProcessReport report; // exit status, wall time, processor time, peak memory
}

final class ProcessRecord {
  const ProcessRecord(this.address, this.state);
  final String address; // the domain's name for the process; the same after a move
  final ProcessState state;
}

/// The interface to the operating system. A reference type.
final class ProcessService extends StateNotifier<List<ProcessRecord>> {
  ProcessService() : super(const []);

  void want(String address, String reason) { ... } // recorded as Wanted
  void start(String address, List<String> command) { ... }
  void end(String address) { ... } // returns at once; Ended arrives as state

  @override
  void dispose() { ... } // ends whatever still lives
}
```

The service is provided where processes run, and a provider beneath it asks for one process.

```dart
StateNotifierProvider<ProcessService, List<ProcessRecord>>(
  create: (context) => ProcessService(),
  child: Station(
    children: [
      const ProcessList(),
      const ProcessProvider(
        key: GlobalValueKey('step/grid-123'),
        address: 'step/grid-123',
        command: ['dart', 'test'],
        child: StepStatus(),
      ),
    ],
  ),
)
```

`ProcessProvider` is the lifecycle of one process. It follows section 10: it watches the service,
keeps the handle, and calls the service through that handle at its own disposal.

```dart
final class _ProcessProviderState extends State<ProcessProvider> {
  ProcessService? _service;

  @override
  void didChangeDependencies() {
    final service = context.watch<ProcessService>();
    if (identical(service, _service)) return;
    // The service changed. This domain ends its process on the old one.
    _service?.end(component.address);
    _service = service;
    final waitingFor = component.waitingFor;
    if (waitingFor == null) {
      service.start(component.address, component.command);
    } else {
      service.want(component.address, waitingFor);
    }
  }

  @override
  Component build(BuildContext context) {
    final records = context.watch<List<ProcessRecord>>();
    final mine = records.firstWhere((r) => r.address == component.address);
    return InheritedComponent<ProcessState>(
      value: mine.state,
      child: component.child,
    );
  }

  @override
  void dispose() => _service?.end(component.address);
}
```

`start` changes the service's list while the tree is building. The binding holds that
notification until the build is over (section 5).

Two components project the state. Neither holds a process.

```dart
final class StepStatus extends StatelessComponent {
  const StepStatus({super.key});

  @override
  Component build(BuildContext context) {
    final state = context.watch<ProcessState>();
    return Node('step', children: [
      Field('state', switch (state) {
        Wanted() => 'wanted',
        Starting() => 'starting',
        Live() => 'live',
        Ending() => 'ending',
        Ended() => 'ended',
      }),
      if (state case Wanted(:final reason)) Field('waitingFor', reason),
      if (state case Live(:final pid)) Field('pid', pid),
      if (state case Ended(:final report)) Field('exitCode', report.exitCode),
    ]);
  }
}

/// Stays mounted beside the steps. Shows every process the service holds,
/// including one whose ProcessProvider is gone and that is still ending.
final class ProcessList extends StatelessComponent {
  const ProcessList({super.key});

  @override
  Component build(BuildContext context) {
    final records = context.watch<List<ProcessRecord>>();
    return Sequence('processes', children: [
      for (final record in records)
        Node('process', key: ValueKey(record.address), children: [
          Field('address', record.address),
          Field('state', record.state.runtimeType.toString()),
        ]),
    ]);
  }
}
```

A configuration change puts a component above the running step:

```dart
Throttle(
  limit: 2,
  child: const ProcessProvider(
    key: GlobalValueKey('step/grid-123'),
    address: 'step/grid-123',
    command: ['dart', 'test'],
    child: StepStatus(),
  ),
)
```

`Station` drops the `ProcessProvider` element, which becomes inactive. `Throttle` mounts in the
same flush and takes it by its key. The element and its `State` are the same objects before and
after. `didChangeDependencies` runs, finds the same service and returns. `dispose` does not run
and `end` is not called. `StepStatus` builds again and can watch whatever `Throttle` provides.

### 8.3 What the sample shows of the bead's requirements

| Requirement | Where it is met |
|---|---|
| No `dispose` is awaited | `dispose` calls `end`, which returns at once. The end is the state `Ending`, then `Ended`, held by the service. |
| The ended state is readable by something that stays mounted | `ProcessList` watches the service's list. |
| Wanted and not started is a state | `Wanted(reason)`, shown as `waitingFor`. |
| The ended state carries a report | `Ended(report)`. |
| An address that is the same after a move | The address is the domain's string. It is not an element id. |
| A probe that starts a process again and again | The probe is a service. Its readings are the value it projects. A run is not a node of any tree. |
| A command inside a process's group that the station did not start | It is named by the process's address and an ordinal, both domain strings. Nothing in genesis is involved. |

## 9. Names

| Thing | Name | Standing |
|---|---|---|
| The node, its component, its element and its owner | `RenderObject`, `RenderComponent`, `RenderElement`, `RenderOwner` | Ruled (R11, R15). Typesetting already has the middle two. Flutter's are `RenderObjectWidget`, `RenderObjectElement` and `PipelineOwner`. |
| What a renderer produces | artifact | Ruled (R11). |
| The keys | `GlobalKey`, `GlobalValueKey`, `GlobalObjectKey` | Ruled (R7, R15). |
| The frame driver | `TreeBinding` | Ruled (R15). |
| The notifier provider | `StateNotifierProvider` | Ruled (R13). |
| The libraries | `package:genesis_tree/rendering.dart` and `package:genesis_tree/data.dart` | Ruled (R15). Inside the `genesis_tree` package, as Flutter keeps `rendering` beside `widgets`. The spine imports neither. |

Two words change meaning and both need a sweep:

- **Artifact.** The README of `packages/tree`, ADR-0001 Decision 3 and about fifteen register
  entries use it for what an element owns. The grid's register uses it for the live process a
  leaf owns. After R11 it means what a renderer produces.
- **Effect.** The grid's lint keeps `@effect` for a call with a side effect. Nothing in the
  render layer is an effect.

## 10. The principle: a handle that is kept is watched

This is R12, stated as the pattern genesis documents and teaches (genesis-5zo carries it into
the `genesis_tree` skill). It is Flutter's own rule for a listener.

1. **To keep a handle, watch it.** A `State` that keeps a reference to something it found
   through the context takes it with `watch` in `didChangeDependencies` and stores it there.
2. **When it changes, replace it.** `didChangeDependencies` runs again when the provider's
   value is replaced and when the element moves under other ancestors. The `State` stores the
   new handle in place of the old one. That is usually all. Only a `State` that had left
   something with the old producer, such as a listener, takes it back through the old handle
   first and leaves it with the new one.
3. **At disposal, call the stored handle.** `dispose` reaches the producer through the handle it
   kept. It looks nothing up.
4. **`read` is for now.** `read` serves a call made in an event or an effect. Its result is used
   and dropped. It is never stored.

The sample is the case with something to take back, a listener:

```dart
final class _ListenerState extends State<Listener> {
  Producer? _producer;

  @override
  void didChangeDependencies() {
    final producer = context.watch<Producer>();
    if (identical(producer, _producer)) return;
    _producer?.removeListener(_onChange);
    _producer = producer..addListener(_onChange);
  }

  @override
  void dispose() => _producer?.removeListener(_onChange);
}
```

Why the handle must be watched: a handle read once in `initState` is right only for as long as
the element never moves and its provider never changes. With global keys an element does move.
Its `dispose` would then call a producer it no longer sits under.

What changes in the code:

- A lookup through the context during `State.dispose` throws. The phase guard already knows the
  dispose phase (`tree_lifecycle_phase.dart`) and today only asserts on a lookup that registers a
  dependency. `provider.dart:17-22` calls `context.read` from `State.dispose` "the
  substrate-endorsed last get-lookup"; that sentence goes. No register entry rules on it.
- A lint in `genesis_lint` reports a `read` whose result is stored in a field.
- A scan of the `lib` directories of genesis, the grid and lenny on 2026-12-24 (36 files with a
  `dispose` or an `unmount`, searched by pattern for a context read inside one) found none. It
  was a pattern search and is not proof.

## 11. Decisions this replaces or amends

Each is carried out with the register's verbs by the bead that makes the change. None is edited
by hand.

**genesis**

| Decision | What changes |
|---|---|
| ADR-0001 Decision 3, with A11 and A31 | The purity invariant refused "the accretion that bloated Flutter's `Element`". `Element` now takes Flutter's inactive lifecycle, and a render layer ships in `genesis_tree` outside the spine files. |
| A40 | `GlobalKey` exists, registered on `BuildOwner` and with no lookup. The default `Key` is unchanged. |
| A37 | The binding claims `onNeedsFlush`. `Stage` no longer does, and more than one root per owner is allowed. |
| A23, A24 and ADR-0004 Decision 2 | A typesetting element is no longer the render object. |
| A12 and A15 | Perception's node and field become render elements of the data renderer. |
| A22 | Fixtures use the data vocabulary from `genesis_tree`. |
| `lifecycle-phase-guard-is-public-tree-api` | The guard refuses a lookup in the dispose phase. |
| `mid-flush-dirty-must-target-a-descendant` | Read again: a mark made by a `dispose` now arrives after the pass. |
| `failed-root-mount-unwinds-what-it-mounted` | Read again: the unwind unmounts directly today. |
| `a-render-element-paints-at-most-once-per-frame` and `in-pass-frame-requests-buy-one-follow-up-for-work-left-over` | Read again when typesetting moves. The frame they describe becomes the binding's. |

Documents that are not decisions: the README section "The artifact layer — deliberately not
shipped" is replaced, and `docs/design/artifact-layer-extension-pattern.md` is marked as
overruled by this document (its section 6, "The layer has no required shape", is what R2
overrules).

**The grid.** These are the grid's to change, through its own register and beads. The clause
numbers were read from the two files' headings on 2026-12-24; the last two rows are named from
their titles and from the bead and were not read in full.

| Decision | What changes |
|---|---|
| `the-tree-is-the-context-and-effects-are-leaves` D3, "Effects are leaves" | A process is owned by a service that a provider holds, not by a leaf. |
| `circuits-are-recursive-and-daemons-are-providers` D2 and D6 | A daemon's process moves from the element that provides its availability to a service. D6 refines the D3 above and falls with it. |
| The same decision, D3, `Availability<T>` "lives in `grid`" | Decided by genesis-mcx: whether it moves to genesis. |
| `an-effect-leaf-that-holds-the-work-scopes-writer-returns-its-write-from-dispose-and-a-structural-check-holds-it` | R5: no `dispose` returns a future. |
| The clean-stop entries | A clean stop ends processes through their services. |

The predecessor's ADR-0009, "The Allocation Tree", is history and is not amended.

## 12. What moves from the grid

| In the grid today | Where it goes |
|---|---|
| `ProvidingEffect`, its state-providing half | The notifier provider in `genesis_tree` (genesis-oqz). |
| `ProvidingEffect` and `EffectComponent`, their process-owning half | Nowhere in genesis. Services in the grid, and `ProcessProvider` in the command-line library (genesis-ax3). |
| `EffectClosings` | Retired with the awaited `dispose`. |
| `Availability<T>` | Decided by genesis-mcx. |
| `CommandComponent` and its registry | The command-line library (genesis-ax3), after grid-sirn decides what the grid needs. |

## 13. Build beads

The owner approved this design on 2026-12-24 and ruled how it is built: "we would build this in
a long-lived feature branch and land it in one breaking change." The eight parts below are
built on the branch `feature/render-tree` by four implementation sessions, outside the station,
and one release lands the branch. Each bead exports its own id as its capability.

| Bead | Parts | Depends on |
|---|---|---|
| genesis-ztf, the spine | B1, B2, and B3 without the lint | none |
| genesis-5vo, the binding, the render tree and the data renderer | B4, B5, B6 | genesis-ztf |
| genesis-0pd, typesetting | B7 | genesis-5vo |
| genesis-26p, perception (captured, its questions open) | B8 | genesis-5vo, genesis-0pd |
| genesis-7wr, the release that lands the branch | versions, CHANGELOGs, publishing | all four |

Two additive changes go to the station on main: genesis-oqz (`state_notifier` and
`StateNotifierProvider`) and genesis-0vd (the lint of B3, which reports a value from `read`
stored in a field).

| # | Bead | Depends on |
|---|---|---|
| B1 | `Element` takes the inactive lifecycle: the four states, `deactivateChild`, `forgetChild`, `activate`, `deactivate`, and `finalizeTree` at the end of `flush`. Every element in genesis that owns children moves with it. | none |
| B2 | Global keys: `GlobalKey`, `GlobalValueKey` and `GlobalObjectKey`, the registry on `BuildOwner`, and reconcile takes an inactive element by its key | B1 |
| B3 | The principle of section 10: a context lookup at disposal throws, the lint, and `provider.dart` stops endorsing the read | none |
| B4 | A binding drives the frame: build, render, paint, and holds a notification that arrives during a build | none |
| B5 | The render tree: `RenderObject`, `RenderComponent`, `RenderElement`, `RenderOwner` | B1, B4 |
| B6 | The data renderer: `Node`, `Field`, `Sequence`, `Report`, and formatters for JSON, markdown and XML | B5 |
| B7 | `genesis_typesetting` on the render tree | B5 |
| B8 | `genesis_perception` on the data renderer, and lenny's move to it | B6, B7 |

B1 changes behaviour for every consumer (section 3.4). The grid and lenny each need a bead of
their own to move their elements and tests to it.

Beside them: genesis-mcx (the design of the provider cluster's alignment with `provider` and
`state_notifier`, the Locator interface included), genesis-edx (a provider that holds no value,
which waits on genesis-mcx), genesis-ax3 (the command-line
library, with `Process` and `ProcessProvider`) and genesis-5zo (the `genesis_tree` skill, which
teaches sections 8 and 10). To file: a test harness in the manner of `testWidgets` and a testing
package, which the owner set aside for another conversation.

What the grid's three design beads are expected to need. Each of those designs names its own
dependencies; this is a forecast.

| Grid bead | Expected to depend on |
|---|---|
| grid-6158, configuration that changes while a station runs | genesis-7wr (for B2), genesis-edx |
| grid-49zm, leasing a host's resources | genesis-edx, genesis-ax3, genesis-7wr (for B6) |
| grid-sirn, the command line on a reconciliation tree | genesis-7wr (for B6), genesis-ax3 |

## 14. The bead's eleven questions

| # | Question | Answered in |
|---|---|---|
| 1 | The names | 9 |
| 2 | The tree's structure, and what a parent does with its children | 6.2, 6.3, 6.4 |
| 3 | The owner and its pass, and several renderers | 5, 7 |
| 4 | What the layer knows of a process | 8 |
| 5 | The renderers, and whether typesetting and perception move | 7 |
| 5a | The word "artifact" | 9 |
| 6 | What a global key carries across a move | 3, 4.2, 8.2 |
| 7 | Where a key is registered and who may look one up | 4.3 |
| 8 | What replaces the read at disposal | 10 |
| 9 | The decisions replaced or amended | 11 |
| 10 | What moves from the grid | 8.1, 12 |
| 11 | The capabilities and what depends on them | 13 |

The bead's second acceptance criterion asks the design to name each change to `element.dart`
and its reason. Section 3.3 does.

## 15. Open points for the owner

1. **The Locator interface beside `TreeLifecycleParticipant`** (section 8.1). Two ways to give
   a provided object its lifecycle. The Locator interface is hidden until genesis-mcx designs
   it; the owner's first thought is to drop `TreeLifecycleParticipant`.
2. **A process that moves under another service.** In the sample, `ProcessProvider` ends the
   process on the old service and starts it on the new one. A domain could hand it over instead.
   That is the domain's choice and no part of genesis; it is named here so that the sample is
   not read as the rule.
