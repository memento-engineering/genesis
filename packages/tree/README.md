# genesis_tree

The engine: a framework-agnostic, **bare-VM** `Component` → `Element` keyed-reconcile
tree — Flutter's element/reconciliation model extracted to pure Dart, with no
`dart:ui` and no Flutter dependency.

`genesis_tree` is the shared substrate the rest of [genesis](https://github.com/memento-engineering/genesis)
is built on. It owns the spine and refuses everything else.

## The spine

| Type | Role |
|---|---|
| `Component` | immutable configuration (the Widget analogue) — `createElement()`, `key`, `canUpdate` |
| `Element` | the mounted, persistent node (the Element analogue) — identity, lifecycle, keyed reconcile, dirtiness, one abstract `performRebuild` hook |
| `BuildContext` | a **separate** capability handle passed to `build()` — never the `Element` itself, so a handle held across an async gap fails loudly instead of acting on a stale node |
| `BuildOwner` | the scheduler — drains the dirty set depth-ordered; `flush()` returns the elements it rebuilt |

Reconciliation is by **key/identity**, not structural diff: whole-(sub)tree
re-emission becomes an identity-preserving patch (matched keys keep their
`Element` instance and live state; an `identical()` component prunes its subtree).

## Keys

`Component.key` is a first-class `Key` (not a bare `Object`), so reconciliation
identity carries intent and type-safety:

- `ValueKey<T>(value)` — value `==`/`hashCode`; the type parameter is part of
  identity, so `ValueKey<int>(1)` never collides with `ValueKey<num>(1)`.
  `const Key('id')` is the ergonomic shorthand for `ValueKey<String>('id')`.
- `ObjectKey(value)` — identity equality, to tell apart two objects that are
  equal by `==`.

- `GlobalKey()`, `GlobalValueKey<T>(value)`, `GlobalObjectKey(value)` — a key
  that is unique in the whole tree of one `BuildOwner`. A component that
  carries one and leaves one parent for another in the same flush keeps its
  `Element`, its `State` and its subtree.

`Key` is **open** — define your own kinds by extending it.

**A global key moves an element; it does not find one.** A key has no member
that returns the element, the context or the state it names, so the tree stays
one-way: a value is reached by an inherited lookup, and a cross-boundary
reference is a handle passed down through the parent. One key names one place:
a key used at two places at once is an error, reported to
`BuildOwner.reportError`, in release builds too.

## Element lifecycle

An element is mounted once and is then **active**. When its parent drops it,
it becomes **inactive**: out of the tree, and still mounted. Before the flush
ends, either another parent takes it by its `GlobalKey` and it is active
again, or `BuildOwner` unmounts it. So:

- `State.dispose` runs when the flush ends, after the states beneath it.
  `State.deactivate` runs when the element leaves the tree, and
  `State.activate` if a `GlobalKey` puts it back.
- `Element.mounted` (and `BuildContext.mounted`) stays true while the element
  is inactive; `Element.active` says whether it is in the tree. An inactive
  element's `BuildContext` throws on every member but `mounted`.
- A reconcile made outside a flush (a direct `Element.update`) drops elements
  too; `BuildOwner.finalizeTree()` unmounts them without waiting for the next
  flush. It also gives a parent back a keyed child that a failed move took.
  While an element is still dirty that is all it does: the flush that builds
  that element unmounts what was dropped.
- `flush`, `finalizeTree` and `unmountRoot` throw when called from a build or
  a disposal. An `onNeedsFlush` callback schedules the flush; it does not
  call it.
- An element that owns children drops one with `deactivateChild`, overrides
  `forgetChild`, and does not unmount its children in `unmount`.

**A handle that is kept is watched.** A `State` that keeps something it found
through its context takes it with `watch` in `didChangeDependencies`, replaces
what it stored when that runs again, and calls the stored handle from
`dispose`. `read` is for a call made now. An element that has left the tree
looks nothing up: a lookup from `dispose` throws a `StateError`.

## When a build throws

An element that composes one child and shows nothing itself, such as that of a
stateless, stateful, hook or inherited component or of a provider, **holds** an
error: one of its own build, and one that rises to it from beneath. It drops
its whole child, puts a stand-in in the place of that child, and reports the
error to `BuildOwner.reportError`. The rest of the tree is built, and
`flush()` returns.

- The renderer above says what the stand-in is, through the protected method
  `RenderOwner.buildErrorComponent`. Beneath a `Document` it is a node named
  `error-<n>` with the fields `message` and `context`, and beneath the `Stage`
  of `genesis_typesetting` it is a line of text. With no renderer above it is
  an `ErrorComponent`, the counterpart of Flutter's `ErrorWidget`, which shows
  nothing and holds the report as its `details`.
- A stand-in that fails itself gets an `ErrorComponent`.
- An error of a hook, such as `State.initState` or
  `State.didChangeDependencies`, is not held by the element it belongs to. It
  rises to the nearest element above that holds. When a flush rebuilds an
  element and nothing between holds the error, the flush reports it and puts
  nothing in place.
- An element with a list of children, or with a render object, does not hold.
  An error of a child's hook passes it, so the siblings of that child go too.
  An error of a child's own build stays at the child, and the siblings keep
  their state.
- Nothing is retried. The stand-in is dropped at the next ordinary rebuild of
  the element above it, and what was beneath it is mounted fresh.
- When a subtree that is dropped had taken a child from another parent by its
  `GlobalKey`, that parent has the child back, with its state, when the flush
  ends.
- A root with nothing above the error to hold it still fails to mount:
  `mountRoot` and `attachRoot` throw, and nothing stays mounted. An
  `initState` of the root itself is such an error.

The default `reportError` hands the error to the current zone. Override it to
show or send the report.

## Composition layer (experimental)

A thin composition layer on the spine, **experimental** and subject to change
before 1.0:

- `StatelessComponent` / `StatefulComponent` + `State` — the build-a-child-Component elements;
- `InheritedComponent` — ambient values down the tree
  (`dependOnInheritedValueOfExactType` to subscribe,
  `getInheritedValueOfExactType` for a dependency-free snapshot — the
  `initState` read);
- `InheritedModel` — the same, scoped by ASPECT: a dependent subscribes
  with `dependOnInheritedValueOfExactType<T>(aspect: a)` and rebuilds only for
  changes `updateShouldNotifyDependent` reports as touching its aspects; omit
  the aspect to depend on the whole value;
- `Watch<T>` — a stream → rebuild builder;
- `HookComponent` — a **hooks-style** stateful primitive (`useState` → `StateCell`,
  `useStream`, `useEffect`, `useMemo`): one class, state declared inline in
  `build`, no separate `State` class. Additive — `State<T>` and `Watch` stay;
- `MultiChildComponent` — a config-declared multi-child container, keyed-reconciled
  through the engine's `updateChildren` (fans out horizontally);
- `SingleChildStatelessComponent` / `SingleChildStatefulComponent` + `Nest` — the
  single-child *chain* vocabulary: each link wraps the next, and `Nest` stacks
  a list of links into a vertical spine down to one leaf (composes vertically).

## Element purity invariant

`Element` stays exactly **identity + lifecycle + keyed reconcile + dirtiness +
one abstract rebuild hook**. It refuses the accretion that bloated Flutter's
`Element` — no rendering, gestures, `addPostFrameCallback`-shaped callbacks,
timers, or listeners on the base. Build, state, effects, and scheduling live
in composition subclasses or domains. The base carries two sanctioned
exceptions: inherited-value propagation (a structural tree-query, lazily
allocated) and the lifecycle above (`deactivate`, `activate`,
`deactivateChild`, `forgetChild`), without which an element cannot move.

## Frames and the render tree

Flutter's stack is `Widget` (immutable configuration), `Element` (persistent
identity and reconcile) and `RenderObject` (what is shown). `genesis_tree` has
all three layers:

| Layer | Type | What it is |
|---|---|---|
| Configuration | `Component` | an immutable description |
| Reconciliation | `Element` | mounted identity, state, providers, lifecycle |
| Rendering | `RenderObject` | what is shown: a projection of configuration and state |

The render tree **only shows**. Nothing reconciles against it and nothing
reads it to decide what runs. A renderer's painter walks it and produces an
**artifact**: a JSON document, a markdown page, a frame of terminal cells.
Services, processes and other things with a life of their own belong to
providers in the element tree; the render tree shows the state they project.

### The binding and the frame

A `TreeBinding` drives one `BuildOwner`. It claims the owner's
`onNeedsFlush`, mounts the root, and runs each frame in three steps:

1. **Build** — `BuildOwner.flush()`.
2. **Render** — every render tree is brought up to date with the elements.
3. **Paint** — every render tree that changed is painted.

```dart
final binding = TreeBinding();
binding.attachRoot(const App());
```

The first mark after a frame schedules the next one in a microtask;
`binding.pump()` runs one at once, which is what a test calls. A notifier
that changes while the tree is building, or a provider that mounts or
unmounts then, is held until the build step is over, and its watchers build
in the next frame. One binding serves any number of renderers in the same tree.

A render step, a paint step or a held change that throws is reported to
`BuildOwner.reportError`. The other renderers get their turn, and nothing is
drawn in place of what threw. Such a frame schedules at most one more:
one follow-up frame, for what was marked during it. A follow-up in which an
error is reported too schedules none, so a fault that happens every time never
loops.

A build that throws is reported in the same way, and the frame renders and
paints: what the renderer puts in place of the failed part is shown, and the
rest of the tree shows what it built. What an override of `reportError` throws still
leaves `pump()`, and such a frame schedules no other.

What a failed step left owed asks for no frame. It is served by the next frame
that runs: the next mark asks for one, and so does `binding.scheduleFrame()`.

### `package:genesis_tree/rendering.dart`

The base every renderer builds its own vocabulary on:

| Type | Role | Flutter's name |
|---|---|---|
| `RenderObject` | a node of a render tree: parent, children, owner, `markNeedsPaint()` | `RenderObject` |
| `RenderComponent` | configures one: `createRenderObject`, `updateRenderObject` | `RenderObjectWidget` |
| `RenderElement` | creates it at mount and attaches it under the nearest render object above | `RenderObjectElement` |
| `RenderOwner` | holds one render tree and what in it is out of date; a renderer subclasses it, paints in `performPaint` and says in `buildErrorComponent` what stands in place of a part whose build threw | `PipelineOwner` |

A render object's children are the render objects of the nearest render
elements beneath its own, in element order, however many other components
lie between. A `GlobalKey` move takes the render object along. A renderer's
root is a `RenderElement` that creates the renderer's own subclass of
`RenderOwner`, whose `performPaint(root)` paints the tree in each frame in
which it changed. Several roots can stand in one tree, each with a render tree
of its own.

### `package:genesis_tree/data.dart`

A renderer that ships with the package: a tree of named data, and painters
that write it or say what changed in it.

| Component | Shows |
|---|---|
| `Node(name, children: [...])` | a named group |
| `Field(name, value)` | a named scalar: null, a bool, a number, a string or an enum |
| `Sequence(name, children: [...])` | a named, ordered list |
| `JsonData(name, value)` | a decoded JSON value, an enum, or an object with a `toJson` method that takes no argument, as the three above: a map as a `Node`, a list as a `Sequence`, a scalar as a `Field`, and an object or an enum with a `toJson` by what that returns |
| `Document(painter: ..., child: ...)` | the root of one data tree, which the painter paints |

```dart
binding.attachRoot(
  Document(
    painter: JsonPainter(stdout),
    child: Node('station', children: [
      const Field('name', 'alpha'),
      Sequence('steps', children: [for (final s in steps) StepView(s)]),
    ]),
  ),
);
```

`JsonPainter`, `MarkdownPainter` and `XmlPainter` are each made with the sink
they write on, and write the whole document in each frame in which it changed.
They read the tree and nothing else, so the same tree gives the same bytes.
That also makes the data renderer a test surface: mount a `Document` with a
`JsonPainter` on a `StringBuffer` and compare what the buffer holds.

A part of a document whose build throws is shown as a node named `error-<n>`,
whose fields `message` and `context` say what was thrown and where, so a reader
can tell it from a part that is empty.

`ChangePainter` writes nothing. It keeps a copy of the document as plain
values, and `take()` says what changed since it was last called:

```dart
final changes = ChangePainter();
binding.attachRoot(
  Document(painter: changes, child: const StationView()),
);

// Now and then:
for (final entry in changes.take().entries) {
  final line = switch (entry) {
    DataInserted(:final index, :final datum) => 'add ${datum.name} at $index',
    DataRemoved(:final index, :final datum) => 'drop ${datum.name} at $index',
    DataMoved(:final from, :final to) => 'move $from to $to',
    DataRenamed(:final previousName, :final name) => '$previousName is $name',
    DataValueChanged(:final previousValue, :final value) =>
      '$previousValue is now $value',
  };
  print('${entry.parentPointer}: $line');
}
```

Frames merge: a datum that came and went between two calls is not in the
result, and a value that changed twice is one entry. A datum keeps its `id`
when it is renamed, reordered or moved by a `GlobalKey`, so a rename is told
from a removal beside an insertion. The entries turn the document as it was
into the document as it is when they are applied in order, each to the datum
with its `id` under the parent with its `parentId`; the JSON Pointer of the
parent is there to be read.

`take()` is for one reader. Several readers each keep the
`ChangePainter.current` they were last sent, which never changes, and compare
with `DocumentChanges.between(before, after)`. `IterableChanges` is the part
that compares two lists, and can be used on lists of any kind.

`JsonPatchFormatter` writes the changes as a JSON Patch (RFC 6902), for a
reader in another process:

```dart
const JsonPatchFormatter().format(changes.take(), stdout);
```

Say that the first of three steps is gone, the last was moved to the front and
the other one is done. The patch is then this, written on one line:

```json
[
  {"op": "remove", "path": "/station/steps/0"},
  {"op": "move", "from": "/station/steps/1", "path": "/station/steps/0"},
  {"op": "replace", "path": "/station/steps/1/status", "value": "done"}
]
```

The patch turns the document as it was into the document as it is, and the
first one applies to `{}`. It does not carry the old values, the order of a
group's children or the names of a list's items.

A painter of your own extends `DataPainter` and overrides two hooks:

```dart
import 'package:genesis_tree/data.dart';
import 'package:meta/meta.dart';

final class ChangeLog extends DataPainter {
  final List<String> lines = [];

  @override
  @protected
  void paint(DataPaintingContext context) {
    final root = context.root;
    if (root == null) {
      lines.add('empty');
    } else if (context.isWhole) {
      lines.add('all of ${root.name}');
    } else {
      lines.addAll([for (final datum in context.dirty) datum.name]);
    }
  }

  @override
  @protected
  bool shouldRepaint(ChangeLog previous) => true;
}
```

`context.root` is the datum at the top, or null when a document came to show
none. `context.dirty` holds the objects that changed since the last paint,
parents before children, with the whole of each subtree that joined. In the
first paint, after another painter took over and after a paint that threw,
`context.isWhole` is true and the painter reads the document from its root. A
painter that holds state is made once and kept by whoever reads it, not made
in a build method.

## Status

Pre-1.0. The spine (`Component`/`Element`/`BuildContext`/`BuildOwner`/keyed reconcile)
is stable in shape; the composition layer, `TreeBinding`, the render tree and the
data renderer are **experimental** and may change.

## License

[BSD-3-Clause](LICENSE).
