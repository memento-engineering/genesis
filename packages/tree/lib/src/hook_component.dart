/// EXPERIMENTAL: this API may change before 1.0.
///
/// `HookComponent` is the hooks-style stateful primitive — one class, one [build],
/// state declared inline. It removes the `StatefulComponent` + separate `State<T>`
/// ceremony for the common case while keeping `State<T>` available for complex
/// lifecycles (additive, not a replacement). The `HookComponent` subclass is still the
/// reconciliation type-tag (`Component.canUpdate` keys on `runtimeType`); state lives
/// on the persistent [HookElement] and is reached only through the [HookBuildContext]
/// handle — never the element itself.
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'buildable_element.dart';
import 'build_context.dart';
import 'component.dart';
import 'element.dart' show describeElementChain, parentOf;
import 'error_details.dart';
import 'key.dart';

/// A cleanup callback returned by a [HookBuildContext.useEffect] effect, run before
/// the effect re-runs and on unmount.
typedef Dispose = void Function();

/// A [Component] whose element holds its state in hooks declared inline in [build] —
/// the hooks-style alternative to `StatefulComponent` + `State<T>`.
///
/// Subclass it and override [build], calling `context.useState` / `useStream` /
/// `useEffect` / `useMemo` to declare state. The subclass type is the reconcile
/// tag, so two `HookComponent`s of different subclasses never update into one another;
/// state persists on the element across config updates, keyed by call order.
abstract class HookComponent extends Component {
  /// Creates a sprout, optionally [key]ed.
  const HookComponent({super.key});

  /// Describes the child subtree, reading state inline via [context] hooks.
  ///
  /// Re-runs on mount and on every config update. Hooks must be called
  /// unconditionally and in the same order every build (the rules of hooks).
  /// A changed hook count or a type change at a position throws; a same-shape
  /// reorder (same count and types) cannot be detected, so keep call order
  /// stable.
  ///
  /// When it throws, the element holds the error and keeps the hooks this
  /// build reached, with their state. An effect the build reached does not
  /// run: it is owed to the next build that returns, whatever its keys.
  @protected
  Component build(HookBuildContext context);

  @override
  HookElement createElement() => HookElement(this);

  @override
  @Deprecated('Use createElement instead.')
  HookElement createBranch() => createElement();
}

/// A mutable state cell returned by [HookBuildContext.useState]. Setting [value]
/// marks the owning element for rebuild (the `setState` analogue).
class StateCell<T> {
  StateCell._(this._value, this._element);

  T _value;
  final HookElement _element;

  /// The current value.
  T get value => _value;

  /// Sets the value and marks the owning element for rebuild. Always schedules
  /// a rebuild (no equality gate), matching `State.setState`. The value is
  /// stored and nothing is scheduled once the element has unmounted — the
  /// same post-unmount silence as `setState`, deliberately *not* the context
  /// handle's throw, since a late async callback should not crash. While the
  /// element is inactive the mark is kept, and it builds with the new value
  /// if another parent takes it by a `GlobalKey`.
  set value(T next) {
    assert(
      !_element._debugInBuild,
      'StateCell.value set during HookComponent.build — set state from an event '
      'handler or effect, never during build (it would loop the rebuild).',
    );
    _value = next;
    _element.markNeedsRebuild();
  }

  /// Functional update: applies [update] to the current value, then [value]=.
  /// Prefer this in async handlers to avoid read-modify-write races.
  void set(T Function(T previous) update) => value = update(_value);
}

/// The build-time hook-dispatch handle passed to [HookComponent.build].
///
/// Extends [BuildContext] (throw-after-unmount inherited) with the hook
/// surface. Hooks may only be called inside [HookComponent.build], unconditionally and
/// in a stable order. A changed hook count or a type change at a position
/// throws; a call outside build asserts; a same-shape reorder is undetectable
/// (the positional-hooks caveat) — keep the order stable.
abstract class HookBuildContext implements BuildContext {
  /// Declares a persistent state [StateCell] seeded with [initial] on first build;
  /// later builds return the same cell (the new [initial] is ignored).
  StateCell<T> useState<T>(T initial);

  /// Subscribes to [source] and returns its latest value (or [initial] before
  /// the first event). Re-subscribes only when the source changes (by `==`,
  /// keeping the last value); cancels on unmount. Collapses `Watch`.
  T useStream<T>(Stream<T> source, {required T initial});

  /// Runs [effect] as a microtask-deferred passive effect. With [keys] omitted
  /// it runs after every build; `const []` runs once (mount); a non-empty list
  /// re-runs when the keys change element-wise. [effect] may return a [Dispose]
  /// cleanup, run before the next re-run and on unmount.
  void useEffect(Dispose? Function() effect, [List<Object?>? keys]);

  /// Returns a value computed by [create], recomputed only when [keys] change.
  /// Stabilizes derived identities (e.g. a stream) across rebuilds.
  T useMemo<T>(T Function() create, List<Object?> keys);
}

/// Mounted element for a [HookComponent]: a [BuildableElement] that owns the persistent
/// hook slots and dispatches hooks by call order.
class HookElement extends BuildableElement {
  /// Creates the element for [component].
  HookElement(HookComponent super.component);

  final List<_HookState> _hooks = [];
  int _cursor = 0;
  // Until a build has returned: a hook past those registered is new then.
  bool _firstBuild = true;
  bool _debugInBuild = false;
  List<_EffectHook>? _pendingEffects;

  // The effects that the running build reached and that are to run once it
  // has returned.
  final List<(_EffectHook, Dispose? Function())> _reachedEffects = [];
  late final HookBuildContext _hookContext = _createHookBuildContext(this);

  @override
  Component build(BuildContext context) {
    _cursor = 0;
    try {
      final child = _runBuild();
      for (final (hook, effect) in _reachedEffects) {
        hook
          ..owed = false
          ..pendingEffect = effect;
        (_pendingEffects ??= []).add(hook);
      }
      _firstBuild = false;
      return child;
    } catch (_) {
      // The hooks have taken the keys of this build, so the next one would
      // see no change. One that an earlier build left pending still runs.
      for (final (hook, _) in _reachedEffects) {
        hook.owed = true;
      }
      rethrow;
    } finally {
      _reachedEffects.clear();
    }
  }

  Component _runBuild() {
    assert(() {
      _debugInBuild = true;
      return true;
    }());
    final Component child;
    try {
      child = (component as HookComponent).build(_hookContext);
    } finally {
      assert(() {
        _debugInBuild = false;
        return true;
      }());
    }
    // Under-count (fewer hooks than registered) would silently misbind slots
    // on the next build, so it throws always — over-count and type drift
    // already throw in _slotAt.
    if (_cursor != _hooks.length) {
      throw StateError(
        'HookComponent.build called $_cursor hooks but ${_hooks.length} are '
        'registered — hooks must be called unconditionally and in the same '
        'order every build (no conditional or early-returned hooks).',
      );
    }
    return child;
  }

  @override
  void performRebuild() {
    super.performRebuild(); // build() fills _pendingEffects; child reconciles.
    _scheduleEffects();
  }

  @override
  void activate() {
    super.activate();
    // Effects that were waiting when the element was dropped run now that it
    // is back in the tree.
    _scheduleEffects();
  }

  @override
  void unmount() {
    // Reverse-order teardown (React convention): later hooks may depend on
    // earlier ones. Each dispose is guarded so one throwing user cleanup can't
    // strand a sibling's stream cancel or break the tree teardown: each error
    // is reported to the owner, none is thrown, and the element unmounts.
    for (var i = _hooks.length - 1; i >= 0; i--) {
      try {
        _hooks[i].dispose();
      } catch (error, stackTrace) {
        owner!.fileError(
          TreeErrorDetails(
            exception: error,
            stack: stackTrace,
            context: 'finalizing the tree',
            elements: describeElementChain(this, parentOf(this)),
          ),
        );
      }
    }
    _pendingEffects = null;
    super.unmount();
  }

  // --- hook dispatch (private; reached via _SproutContext, same library) ---

  // Whether the hook now called has no slot yet. A first build that threw
  // left those it reached, and the next build reads them.
  bool get _isNewHook => _firstBuild && _cursor == _hooks.length;

  StateCell<T> _useState<T>(T initial) {
    assert(_debugInBuild, _outsideBuildMessage('useState'));
    if (_isNewHook) {
      final cell = StateCell<T>._(initial, this);
      _hooks.add(_StateHook<T>(cell));
      _cursor++;
      return cell;
    }
    return _slotAt<_StateHook<T>>(_cursor++).cell;
  }

  T _useStream<T>(Stream<T> source, T initial) {
    assert(_debugInBuild, _outsideBuildMessage('useStream'));
    if (_isNewHook) {
      final hook = _StreamHook<T>(source, initial);
      hook.subscription = source.listen((event) {
        hook.value = event;
        markNeedsRebuild();
      });
      _hooks.add(hook);
      _cursor++;
      return hook.value;
    }
    final hook = _slotAt<_StreamHook<T>>(_cursor++);
    // Compare by `==`, not `identical`: `StreamController.stream` returns a new
    // wrapper each access but compares equal for the same controller, so `==`
    // correctly treats "the same stream" as unchanged. Derived streams (map,
    // where) compare unequal each build — memoize them via useMemo to keep one
    // subscription.
    if (hook.source != source) {
      unawaited(hook.subscription.cancel());
      hook.source = source;
      hook.subscription = source.listen((event) {
        hook.value = event;
        markNeedsRebuild();
      });
      // Keep the last value across the swap; the new stream's first event wins.
    }
    return hook.value;
  }

  void _useEffect(Dispose? Function() effect, List<Object?>? keys) {
    assert(_debugInBuild, _outsideBuildMessage('useEffect'));
    if (_isNewHook) {
      final hook = _EffectHook(keys);
      _hooks.add(hook);
      _cursor++;
      _reachedEffects.add((hook, effect));
      return;
    }
    final hook = _slotAt<_EffectHook>(_cursor++);
    final shouldRun = keys == null || hook.owed || !_keysEqual(hook.keys, keys);
    hook.keys = keys;
    if (shouldRun) _reachedEffects.add((hook, effect));
  }

  T _useMemo<T>(T Function() create, List<Object?> keys) {
    assert(_debugInBuild, _outsideBuildMessage('useMemo'));
    if (_isNewHook) {
      final value = create();
      _hooks.add(_MemoHook<T>(value, keys));
      _cursor++;
      return value;
    }
    final hook = _slotAt<_MemoHook<T>>(_cursor++);
    if (!_keysEqual(hook.keys, keys)) {
      hook.value = create();
      hook.keys = keys;
    }
    return hook.value;
  }

  /// Reuses the slot at [index], enforcing the rules of hooks: a higher index
  /// than registered (more hooks this build) or a type mismatch (different
  /// order) throws — always on, since both would otherwise corrupt state.
  T _slotAt<T extends _HookState>(int index) {
    if (index >= _hooks.length) {
      throw StateError(
        'HookComponent called more hooks this build than last (at position '
        '$index of '
        '${_hooks.length}) — hooks must be called unconditionally and in the '
        'same order every build.',
      );
    }
    final slot = _hooks[index];
    if (slot is! T) {
      throw StateError(
        'HookComponent hook order changed: position $index was '
        '${slot.runtimeType} '
        'last build but $T this build — hooks must be called in the same order '
        'every build (no conditional hooks).',
      );
    }
    return slot;
  }

  void _scheduleEffects() {
    final pending = _pendingEffects;
    if (pending == null || pending.isEmpty) return;
    _pendingEffects = null;
    // Passive effects run after the flush pass unwinds (microtask), so an
    // effect's markNeedsRebuild lands in a fresh dirty set and cannot trip
    // BuildOwner's "re-dirtied after built this pass" assert.
    scheduleMicrotask(() {
      // Skip if unmounted before the microtask drained (teardown already ran).
      if (!mounted) return;
      if (!active) {
        // Dropped, and not yet unmounted or taken back. An effect does not
        // run on an element that is out of the tree: keep it for [activate].
        _pendingEffects = [...pending, ...?_pendingEffects];
        return;
      }
      // A cleanup or an effect is user code and may take this element out
      // of the tree. Once it is unmounted, its teardown has run and nothing
      // more runs here; while it is only dropped, what has not run waits for
      // [activate].
      bool stopped() {
        if (!mounted) return true;
        if (active) return false;
        _pendingEffects = [...pending, ...?_pendingEffects];
        return true;
      }

      try {
        // Two-phase (React order): run ALL previous cleanups, then ALL
        // effects, so a cleanup that releases a resource runs before any
        // effect that re-acquires it.
        for (final hook in pending) {
          if (hook.pendingEffect == null) continue;
          if (stopped()) return;
          final cleanup = hook.cleanup;
          hook.cleanup = null;
          cleanup?.call();
        }
        for (final hook in pending) {
          final effect = hook.pendingEffect;
          if (effect == null) continue;
          if (stopped()) return;
          hook.pendingEffect = null;
          final cleanup = effect();
          if (mounted) {
            hook.cleanup = cleanup;
          } else {
            // The effect unmounted its own element: the teardown that would
            // have run this cleanup is over.
            cleanup?.call();
          }
        }
      } catch (_) {
        // One cleanup or effect threw. It is not tried again, but those
        // after it still run, in a microtask of their own.
        if (mounted) {
          _pendingEffects = [...pending, ...?_pendingEffects];
          if (active) _scheduleEffects();
        }
        rethrow;
      }
    });
  }

  static String _outsideBuildMessage(String hook) =>
      '$hook called outside HookComponent.build(). Hooks may only be called '
      'inside build (capturing the HookBuildContext and calling a hook later '
      'is a rules-'
      'of-hooks violation).';
}

bool _keysEqual(List<Object?>? a, List<Object?>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// Creates the HookBuildContext handle bound to [element] (wraps the canonical
// BuildContext). Private: build receives it lazily via the element.
HookBuildContext _createHookBuildContext(HookElement element) =>
    _HookBuildContext(element);

class _HookBuildContext implements HookBuildContext {
  _HookBuildContext(this._element) : _delegate = _element.context;

  final HookElement _element;
  final BuildContext _delegate;

  // BuildContext surface — delegated so throw-after-unmount is inherited.
  @override
  bool get mounted => _delegate.mounted;

  @override
  Key? get key => _delegate.key;

  @override
  String get elementId => _delegate.elementId;

  @override
  String get branchId => elementId;

  @override
  T? dependOnInheritedValueOfExactType<T>({Object? aspect}) =>
      _delegate.dependOnInheritedValueOfExactType<T>(aspect: aspect);

  @override
  T? dependOnInheritedSeedOfExactType<T>({Object? aspect}) =>
      dependOnInheritedValueOfExactType<T>(aspect: aspect);

  @override
  T? getInheritedValueOfExactType<T>() =>
      _delegate.getInheritedValueOfExactType<T>();

  @override
  T? getInheritedSeedOfExactType<T>() => getInheritedValueOfExactType<T>();

  @override
  void markNeedsRebuild() => _delegate.markNeedsRebuild();

  // Hook surface — forwarded to the element's private dispatch.
  @override
  StateCell<T> useState<T>(T initial) => _element._useState(initial);

  @override
  T useStream<T>(Stream<T> source, {required T initial}) =>
      _element._useStream(source, initial);

  @override
  void useEffect(Dispose? Function() effect, [List<Object?>? keys]) =>
      _element._useEffect(effect, keys);

  @override
  T useMemo<T>(T Function() create, List<Object?> keys) =>
      _element._useMemo(create, keys);
}

// --- hook slots ------------------------------------------------------------

sealed class _HookState {
  void dispose() {}
}

final class _StateHook<T> extends _HookState {
  _StateHook(this.cell);
  final StateCell<T> cell;
}

final class _StreamHook<T> extends _HookState {
  _StreamHook(this.source, this.value);
  Stream<T> source;
  T value;
  late StreamSubscription<T> subscription;

  @override
  void dispose() => unawaited(subscription.cancel());
}

final class _EffectHook extends _HookState {
  _EffectHook(this.keys);
  List<Object?>? keys;
  Dispose? cleanup;
  Dispose? Function()? pendingEffect;

  // Whether a build that threw reached it, so that the next build that
  // returns queues it whatever its keys.
  bool owed = false;

  @override
  void dispose() => cleanup?.call();
}

final class _MemoHook<T> extends _HookState {
  _MemoHook(this.value, this.keys);
  T value;
  List<Object?> keys;
}

/// Legacy name for [HookComponent].
@Deprecated('Use HookComponent instead.')
typedef Sprout = HookComponent;

/// Legacy name for [HookBuildContext].
@Deprecated('Use HookBuildContext instead.')
typedef SproutContext = HookBuildContext;

/// Legacy name for [HookElement].
@Deprecated('Use HookElement instead.')
typedef SproutBranch = HookElement;
