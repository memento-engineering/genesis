/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'dart:async';

import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:meta/meta.dart';

import 'binding.dart';
import 'build_context.dart';
import 'build_owner.dart';
import 'buildable_element.dart' show isBuildCallRunning;
import 'component.dart';
import 'element.dart';
import 'error_details.dart';
import 'holding_element.dart';
import 'key.dart';
import 'owed_disposal.dart';
import 'single_child.dart';
import 'tree_lifecycle_phase.dart';

/// The base of every provider: a component that provides one value of type [T]
/// to its subtree, and whose value may be absent for a time.
///
/// EXPERIMENTAL: this API may change before 1.0.
///
/// Write a provider of your own by extending this class and
/// [InheritedProviderState]. The state makes the value, replaces it and lets
/// it go, in protected hooks that the tree calls. The element is not
/// extended.
///
/// ```dart
/// final class ClockProvider extends InheritedProvider<DateTime> {
///   const ClockProvider({super.child, super.key});
///
///   @override
///   InheritedProviderState<DateTime, ClockProvider> createState() =>
///       _ClockProviderState();
/// }
///
/// final class _ClockProviderState
///     extends InheritedProviderState<DateTime, ClockProvider> {
///   late final Timer _timer;
///
///   @override
///   void initState() {
///     setValue(DateTime.now());
///     _timer = Timer.periodic(
///       const Duration(seconds: 1),
///       (_) => setValue(DateTime.now()),
///     );
///   }
///
///   @override
///   void dispose() => _timer.cancel();
/// }
/// ```
///
/// Descendants bind with `context.watch<T>()`, or with `context.watch<T?>()`
/// where the value may be absent. A provider that holds no value stays where
/// it is: it hides an outer provider of the same type, and whoever watches it
/// is rebuilt when a value arrives.
///
/// It is one element in the tree. It wraps its own [child], or takes its place
/// as a link of a [Nest], which supplies the child.
abstract class InheritedProvider<T> extends Component
    implements SingleChildComponent {
  /// Creates a provider over [child], which is null when the provider is
  /// placed in a [Nest].
  const InheritedProvider({this.child, super.key});

  @override
  final Component? child;

  /// Creates the state that holds the value for one mounted element.
  @protected
  @factory
  InheritedProviderState<T, InheritedProvider<T>> createState();

  @override
  @nonVirtual
  InheritedProviderElement<T> createElement() =>
      InheritedProviderElement<T>(this);
}

/// The state of an [InheritedProvider]: it holds the value and decides when
/// the value changes and when it ends.
///
/// EXPERIMENTAL: this API may change before 1.0.
///
/// The value is absent until [setValue] is called, and again after
/// [clearValue].
///
/// **The order of the hooks.**
///
/// - At mount: [initState], [didChangeDependencies], [buildWithChild]. Then
///   the child is mounted.
/// - A watched value changed: [didChangeDependencies], [buildWithChild].
/// - The configuration changed: [didUpdateComponent], [buildWithChild].
/// - Both in one rebuild: [didUpdateComponent], [didChangeDependencies],
///   [buildWithChild].
/// - Any other rebuild, such as a new child from a [Nest], a move by a
///   [GlobalKey] or the delivery of a change: [buildWithChild].
/// - At unmount, after the whole subtree is unmounted: [dispose], then
///   [disposeValue] for the value held, then for one that was still waiting,
///   each unless something keeps it.
///
/// A provider that a [GlobalKey] moves keeps its state and its value. When it
/// had watched something, [didChangeDependencies] runs at the new place too.
///
/// **When one throws.** An error of [initState], [didUpdateComponent] or
/// [didChangeDependencies] leaves the provider: the nearest element above that
/// has one child and shows nothing itself holds it, and drops the provider
/// with what is between the two. When the provider was built only because a
/// value it watched changed, the error is reported, the provider stays, and
/// the hook runs again at its next rebuild. An error of [buildWithChild] is
/// held by the provider, which stays with its value: a stand-in
/// takes the place of what it describes.
///
/// **When a change takes effect.** A change made inside [initState],
/// [didUpdateComponent], [didChangeDependencies] or [buildWithChild] takes
/// effect at once, and the elements that watch the value rebuild in the same
/// flush. A change made at any other time waits, and nothing happens inside
/// the call. It is taken when it is delivered shortly after, or by the next
/// rebuild of the provider, whichever comes first. Of several changes made
/// before that, the last one counts. A rebuild takes a waiting change before
/// it runs any hook, so the hooks read the new value from [value].
///
/// **When a value ends.** A value that was replaced or cleared reaches
/// [disposeValue] when the flush has ended, after the states that the flush
/// dropped. One that waited and was superseded before anybody could read it
/// reaches it at once.
///
/// **What keeps a value.** An element that a [GlobalKey] moved away from the
/// provider, or that left the tree with such a move, may still call the value
/// it took. The value waits until that element has rebuilt at its new place
/// without an error, or has unmounted; another provider among such elements
/// also keeps it until the values it owed by then are disposed. So
/// [disposeValue] may run after [dispose], and in a later flush. A value of an
/// outer provider waits for the values of inner providers that wait. Taking
/// the tree down leaves no value waiting.
abstract class InheritedProviderState<T, P extends InheritedProvider<T>> {
  InheritedProviderElement<T>? _element;

  InheritedProviderElement<T> _elementFor(String member) {
    final element = _element;
    if (element == null) {
      throw StateError(
        '$runtimeType.$member used before the state was given to an element. '
        'Use it from initState on, not from the constructor.',
      );
    }
    return element;
  }

  /// The current configuration.
  P get component => _elementFor('component').component as P;

  /// The capability handle of the provider's place in the tree.
  ///
  /// `watch` is refused by an assertion in [initState]: use `read` there, and
  /// `watch` in the hooks that run again. Every lookup through the handle
  /// throws a [StateError] once the provider has left the tree, so from
  /// [dispose] and [disposeValue] too.
  BuildContext get context => _elementFor('context').context;

  /// Whether a value is held.
  ///
  /// Like [value] it answers for the change last taken, not for one that
  /// still waits.
  bool get hasValue => _element?._held != null;

  /// The value held, which is what descendants read.
  ///
  /// It answers for the value last taken: after a [setValue] that waits it is
  /// still the earlier one. Throws a [StateError] when [hasValue] is false.
  T get value {
    final held = _elementFor('value')._held;
    if (held == null) {
      throw StateError(
        '$runtimeType.value read while the provider of $T holds no value. '
        'Check hasValue first.',
      );
    }
    return held;
  }

  /// Provides [value] from now on.
  ///
  /// Takes effect at once inside a hook that runs in a rebuild of the
  /// provider, and waits otherwise; the class comment says how long. A value
  /// identical to the one held changes nothing, and discards a change that
  /// waits. Null is no value: `setValue(null)` is [clearValue].
  ///
  /// Throws a [StateError], and takes nothing, from the start of [dispose]
  /// on. A caller that is not told of the end, such as a callback of a
  /// future, must be stopped in [dispose].
  @protected
  void setValue(T value) =>
      _elementFor('setValue()')._change(value, 'setValue');

  /// Provides no value from now on. The provider stays where it is.
  ///
  /// Takes effect when [setValue] would, and throws when [setValue] would.
  /// Where no value is held it changes nothing, and discards a change that
  /// waits.
  @protected
  void clearValue() => _elementFor('clearValue()')._change(null, 'clearValue');

  /// Called exactly once, before anything else.
  ///
  /// A value set here is read by the first build of the child.
  @protected
  void initState() {}

  /// Called after [initState], and in every later rebuild before which a
  /// value that this state watched has changed.
  @protected
  void didChangeDependencies() {}

  /// Called when the provider was given a new configuration, which is
  /// [component] by now. [oldComponent] is the one this state saw last.
  @protected
  void didUpdateComponent(covariant P oldComponent) {}

  /// Whether those who watch the value rebuild now that [current] takes the
  /// place of [previous].
  ///
  /// Asked only when one value replaces another that is not identical to it.
  /// A value that arrives where none was held, and one that is cleared,
  /// always rebuild them. When this returns false the new value is held all
  /// the same, and the next lookup returns it.
  ///
  /// When this returns true, a descendant that selected a part of the value
  /// is rebuilt only when that part changed.
  ///
  /// A state whose [disposeValue] disposes the value returns true for every
  /// value. A dependent that is not told keeps [previous], which is about to
  /// be disposed.
  @protected
  bool updateShouldNotify(T previous, T current) => previous != current;

  /// Describes what stands between the provider and [child], in every rebuild
  /// of the provider. Returns [child] itself unless it is overridden.
  @protected
  Component buildWithChild(BuildContext context, Component child) => child;

  /// Lets go of [value], which this provider no longer holds.
  ///
  /// Never called with null, and called once for each time a value was held.
  /// A value that is held again, or waits to be, when its disposal is due is
  /// left alone. A build that throws in the flush delays none.
  @protected
  void disposeValue(T value) {}

  /// Package-internal: whether the state takes over the disposal of [value],
  /// which is due now, because it has reserved that very value.
  ///
  /// Asked once, when the disposal queued for a value that is neither held nor
  /// waiting is due. After true the queued disposal is dropped, and the state
  /// disposes the value itself unless it provides it again.
  @internal
  bool takesOverDisposalOf(T value) => false;

  /// Called once, when the provider has left the tree for good and its whole
  /// subtree is unmounted. [value] can still be read, and [disposeValue] runs
  /// for it afterwards, later while something keeps it.
  @protected
  void dispose() {}
}

/// Package-internal: runs [callback] in the phase in which a state of a
/// provider is initialised, so that a `watch` in it is refused, and restores
/// the phase that was current before.
@internal
T runInInitStatePhase<T>(
  InheritedProviderState<Object?, InheritedProvider<Object?>> state,
  T Function() callback,
) => state
    ._elementFor('create')
    .owner!
    .lifecyclePhaseGuard
    .runInPhase<T>(TreeLifecyclePhase.initState, callback);

/// Package-internal: one selector of a dependent, and what it returned or
/// threw. The aspect with which `select` looks a provider up.
@internal
final class ProviderSelection<T, R> {
  /// Creates a selection that has no outcome yet.
  ProviderSelection(this._selector);

  final R Function(T value) _selector;
  ({R value})? _result;
  ({Object error, StackTrace stackTrace})? _failure;

  /// Whether the selector has returned or thrown.
  bool get hasOutcome => _result != null || _failure != null;

  /// Runs the selector against [value] and keeps what it returns or throws.
  ///
  /// Null is no value: when [T] is not nullable the selector does not run,
  /// and there is no outcome. Never throws.
  void resolve(Object? value) {
    if (value == null && null is! T) return;
    try {
      _result = (value: _selector(value as T));
    } catch (error, stackTrace) {
      _failure = (error: error, stackTrace: stackTrace);
    }
  }

  /// Whether the selector returns something else for [value] than the result
  /// kept, which stays as it is.
  ///
  /// True when no result is kept, and when the selector or the comparison
  /// throws. The build that follows meets the error.
  bool isChangedBy(Object? value) {
    final result = _result;
    if (result == null) return true;
    try {
      return !const DeepCollectionEquality().equals(
        result.value,
        _selector(value as T),
      );
    } catch (_) {
      return true;
    }
  }

  /// What the selector returned. Throws what the selector threw, and a
  /// [StateError] when [hasOutcome] is false.
  R get outcome {
    final failure = _failure;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
    final result = _result;
    if (result == null) throw StateError('The selector has not run.');
    return result.value;
  }
}

/// The mounted element of an [InheritedProvider].
///
/// EXPERIMENTAL: this API may change before 1.0.
///
/// It answers the lookups of its subtree, runs the hooks of the
/// [InheritedProviderState] in their order, and decides when a change of the
/// value takes effect and when a value is disposed. A provider extends the
/// component and the state, never this class.
final class InheritedProviderElement<T> extends InheritedElementBase
    with SingleChildElementMixin, HoldingElementMixin {
  /// Creates the element and its state for [component].
  InheritedProviderElement(InheritedProvider<T> component) : super(component) {
    _state = component.createState();
    _state._element = this;
  }

  late final InheritedProviderState<T, InheritedProvider<T>> _state;

  final Set<Element> _dependents = {};

  // What each dependent selected in its last build. A dependent has a key
  // exactly when it has never asked for the whole value since it was linked,
  // so one without a key depends on the whole value.
  final Map<Element, List<ProviderSelection<Object?, Object?>>> _selections =
      {};
  TreeBinding? _binding;

  InheritedProvider<T> get _typed => component as InheritedProvider<T>;

  // --- The value ---

  // The value last taken. Null means that none is held.
  T? _held;

  // Whether a change waits, and the value it asks for: null for a clear.
  bool _changeWaits = false;
  T? _waiting;
  bool _deliveryScheduled = false;

  // The disposals handed to the owner that have not run: of values that were
  // replaced, and of values of this provider that something keeps.
  final Map<T, OwedDisposal> _owedDisposals = Map.identity();

  // Where each value that is held, waits to be taken or is owed was first got.
  final Map<T, ValueOrigin> _origins = Map.identity();

  // What keeps the values of this provider.
  late final ValueKeepers _keepers = ValueKeepers(
    () => _leftFrom ?? _keepersAbove(),
  );

  // Where this element stood when it was deactivated: its way up is cut when
  // it is dropped. Null while it is in the tree.
  List<ValueKeepers>? _leftFrom;

  List<ValueKeepers> _keepersAbove() => [
    for (var above = parentOf(this); above != null; above = parentOf(above))
      if (above is InheritedProviderElement<Object?>) above._keepers,
  ];

  // True while the hooks of a rebuild of this element run and while it
  // describes its child, and not while that child is reconciled. The phase of
  // the owner's guard does not say whose hook is running.
  bool _hooksRunning = false;

  // True from the start of the state's dispose on.
  bool _finished = false;

  void _change(T? next, String member) {
    if (_finished) {
      throw StateError(
        '${_state.runtimeType}.$member() called while the provider is being '
        'disposed or after it. Stop what calls it in dispose().',
      );
    }
    if (_hooksRunning) {
      _take(next);
    } else {
      _wait(next);
    }
  }

  // Holds [next] from now on and tells the dependents, all of which are
  // beneath this element, which is rebuilding. No change waits afterwards:
  // either [next] is the one that waited, or a hook asks for it, and then the
  // rebuild has taken what waited already.
  void _take(T? next) {
    final previous = _held;
    if (identical(previous, next)) {
      _changeWaits = false;
      _waiting = null;
      return;
    }
    // Asked before anything is changed: when it throws, the held value and
    // the waiting one stay as they are.
    final notify =
        previous == null ||
        next == null ||
        _state.updateShouldNotify(previous, next);
    if (previous != null) _origins[previous]?.end();
    _noteOrigin(next);
    _held = next;
    _changeWaits = false;
    _waiting = null;
    // Each of these may announce a flush, and the callback of the driver may
    // throw. The value is held by now, so the next rebuild finds nothing to
    // change and tells nobody: everyone is told here, and the first error
    // leaves last.
    Object? firstError;
    StackTrace? firstStackTrace;
    void attempt(VoidCallback work) {
      try {
        work();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    if (previous != null) attempt(() => _oweDisposal(previous));
    if (notify) {
      for (final dependent in List.of(_dependents)) {
        attempt(() {
          if (_isAffected(dependent, previous, next)) {
            dependent.dependencyChanged();
          }
        });
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }

  // Whether [dependent] is told that [next] took the place of [previous].
  bool _isAffected(Element dependent, T? previous, T? next) {
    final selections = _selections[dependent];
    if (selections == null) return true;
    // A build that threw may not have reached all of its lookups.
    if (lastBuildFailed(dependent) || holdsErrorOfItsOwnBuild(dependent)) {
      return true;
    }
    // A dirty one rebuilds anyway, and one whose last build selected nothing
    // does not use the value any more.
    if (dependent.dirty || selections.isEmpty) return false;
    // A value that arrives and one that goes absent are always told.
    if (previous == null || next == null) return true;
    return selections.any((selection) => selection.isChangedBy(next));
  }

  // Keeps [next] until the delivery or the next rebuild takes it.
  void _wait(T? next) {
    final superseded = _waiting;
    if (identical(next, _held)) {
      _changeWaits = false;
      _waiting = null;
    } else {
      _noteOrigin(next);
      _changeWaits = true;
      _waiting = next;
      _scheduleDelivery();
    }
    // Nobody has read it, so it goes at once: unless it is the very value
    // asked for now, or one that was held earlier in this flush. A state that
    // the flush drops may have kept that one, and its disposal is queued.
    if (superseded == null ||
        identical(superseded, next) ||
        _owedDisposals.containsKey(superseded)) {
      return;
    }
    _origins.remove(superseded);
    _state.disposeValue(superseded);
  }

  // Notes where [value] is first got, which is where it may have been made.
  void _noteOrigin(T? value) {
    if (value == null) return;
    _origins
        .putIfAbsent(value, () => ValueOrigin(_leftFrom ?? _keepersAbove()))
        .resume();
  }

  void _scheduleDelivery() {
    if (_deliveryScheduled) return;
    _deliveryScheduled = true;
    final binding = _binding;
    if (binding != null) {
      binding.deferMark(_deliver);
    } else {
      scheduleMicrotask(_deliver);
    }
  }

  void _deliver() {
    _deliveryScheduled = false;
    if (!_changeWaits || !mounted) return;
    markNeedsRebuild();
  }

  // Disposes [value] when the flush has ended. One disposal for each value,
  // so that one disposal that throws does not stop another. A value that is
  // replaced or goes absent stays one of the place where it was got.
  void _oweDisposal(T value) {
    final owed = _owedDisposals[value];
    final disposal = owed ?? _owedDisposalOf(value);
    disposal.standWhereGot();
    if (owed == null) owner!.disposeAfterFinalize(disposal);
  }

  // The one disposal owed for [value].
  OwedDisposal _owedDisposalOf(T value) => _owedDisposals.putIfAbsent(
    value,
    () => OwedDisposal(_keepers, () {
      _owedDisposals.remove(value);
      if (identical(value, _held) || identical(value, _waiting)) return;
      // One taken over may be provided again, and is still of where it was got.
      if (_state.takesOverDisposalOf(value)) return;
      _origins.remove(value);
      _state.disposeValue(value);
    }, _origins[value]),
  );

  // --- Lookup ---

  // Every provider registers under the nullable spelling of its type, which
  // is the one every lookup verb asks for.
  static bool _isSameType<A, B>() => A == B;

  @override
  bool providesExactType<U>() => _isSameType<U, T?>();

  @override
  U? getValueAs<U>() => providesExactType<U>() ? _held as U? : null;

  @override
  void addDependent(Element element, {Object? aspect}) {
    if (aspect is ProviderSelection<Object?, Object?>) {
      _addSelection(element, aspect);
      return;
    }
    if (aspect != null) {
      throw ArgumentError.value(
        aspect,
        'aspect',
        '${component.runtimeType} provides no aspects of $T. Depend without '
            'an aspect, or provide the value with an InheritedModel.',
      );
    }
    _dependents.add(element);
    // For good: a later selector does not narrow it.
    _selections.remove(element);
  }

  void _addSelection(
    Element element,
    ProviderSelection<Object?, Object?> selection,
  ) {
    // The selectors kept are those of the last build, so only a build may
    // add one.
    if (!isBuildCallRunning(element)) {
      throw StateError(
        'select called outside a build, for element ${element.elementId}. A '
        'selected part belongs to one build of the element. To keep the '
        'value, call watch in didChangeDependencies; for a call made now, '
        'use read.',
      );
    }
    if (_dependents.add(element)) _selections[element] = [];
    // Before the selector runs, which may throw: the element is rebuilt at
    // the next change then too.
    _selections[element]?.add(selection);
    selection.resolve(_held);
  }

  @override
  void dependentRebuilding(Element dependent) =>
      _selections[dependent]?.clear();

  @override
  void dependentDisplaced(Element dependent) =>
      _keepers.displaced.add(dependent);

  @override
  void displacedDependentReleased(Element dependent) {
    _keepers.displaced.remove(dependent);
    // What a provider still owes may call the value it took here as it closes.
    if (dependent is InheritedProviderElement<Object?>) {
      _keepers.disposals
        ..removeWhere((disposal) => disposal.isDone)
        ..addAll(dependent._owedDisposals.values);
    }
  }

  @override
  void removeDependent(Element element) {
    _selections.remove(element);
    if (_dependents.remove(element)) element.removeDependency(this);
  }

  // --- What the state watches ---

  bool _owesDidChangeDependencies = true;

  @override
  U? dependOnInheritedValueOfExactType<U>({Object? aspect}) {
    owner!.lifecyclePhaseGuard.checkCanDependOnInheritedValueOfExactType<U>();
    return super.dependOnInheritedValueOfExactType<U>(aspect: aspect);
  }

  @override
  void dependencyChanged() {
    _owesDidChangeDependencies = true;
    markNeedsRebuild();
  }

  // --- Lifecycle ---

  bool _firstBuild = true;

  // The configuration the state saw last, while it has not been told of the
  // one it has now.
  InheritedProvider<T>? _oldComponent;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _binding = TreeBinding.above(this);
    performRebuild();
  }

  @override
  void update(Component newComponent) {
    // One that is pending still is what a rebuild that failed did not hand
    // over. The same configuration given again, as when a reconcile does not
    // skip an element whose last rebuild failed, is no change.
    if (!identical(component, newComponent) &&
        Component.canUpdate(component, newComponent)) {
      _oldComponent ??= _typed;
    }
    super.update(newComponent);
  }

  @override
  void performRebuild() {
    owner!.lifecyclePhaseGuard.runInPhase<void>(
      TreeLifecyclePhase.building,
      () {
        // What a hook throws leaves this element. What describes the child is
        // held here, like an error from beneath.
        _whileHooksRun(_runHooks);
        rebuildChild(() => _whileHooksRun(_describeChild));
      },
    );
  }

  R _whileHooksRun<R>(R Function() work) {
    _hooksRunning = true;
    try {
      return work();
    } finally {
      _hooksRunning = false;
    }
  }

  void _runHooks() {
    final guard = owner!.lifecyclePhaseGuard;
    if (_changeWaits) _take(_waiting);
    if (_firstBuild) {
      _firstBuild = false;
      guard.runInPhase<void>(TreeLifecyclePhase.initState, _state.initState);
    }
    final oldComponent = _oldComponent;
    if (oldComponent != null) {
      _state.didUpdateComponent(oldComponent);
      _oldComponent = null;
    }
    if (_owesDidChangeDependencies) {
      guard.runInPhase<void>(
        TreeLifecyclePhase.didChangeDependencies,
        _state.didChangeDependencies,
      );
      // After the call: one that throws is owed again.
      _owesDidChangeDependencies = false;
    }
  }

  Component _describeChild() {
    final child = injectedChild ?? _typed.child;
    if (child == null) {
      throw StateError(
        '${component.runtimeType} has no child to wrap: set `child:` for '
        'standalone use, or place it in a `Nest` (which supplies each link '
        'its downstream).',
      );
    }
    return _state.buildWithChild(context, child);
  }

  @override
  void deactivate() {
    _leftFrom = _keepersAbove();
    super.deactivate();
  }

  @override
  void activate() {
    _leftFrom = null;
    super.activate();
    _binding = TreeBinding.above(this);
    markNeedsRebuild();
  }

  @override
  void unmount() {
    _finished = true;
    _reportErrorOf(
      () => owner!.lifecyclePhaseGuard.runInPhase<void>(
        TreeLifecyclePhase.dispose,
        _state.dispose,
      ),
    );
    final held = _held;
    _held = null;
    _disposeAtUnmount(held);
    final waiting = _waiting;
    _changeWaits = false;
    _waiting = null;
    _disposeAtUnmount(waiting);
    // Normally empty: every dependent is beneath this element, and released
    // its dependency when it was deactivated.
    for (final dependent in List.of(_dependents)) {
      dependent.removeDependency(this);
    }
    _dependents.clear();
    _selections.clear();
    super.unmount();
  }

  // The one disposal of [value], so that it is not disposed a second time and
  // keeps its place when it waits already.
  void _disposeAtUnmount(T? value) {
    if (value == null) return;
    final disposal = _owedDisposalOf(value);
    // The value held by a provider that was moved since it got it was made
    // where that was, not where the provider leaves the tree.
    if (_hasMovedSince(_origins[value])) disposal.standWhereGot();
    _reportErrorOf(() => owner!.disposeAtUnmount(disposal));
  }

  bool _hasMovedSince(ValueOrigin? origin) {
    if (origin == null) return false;
    final above = _leftFrom ?? _keepersAbove();
    return above.length != origin.above.length ||
        !above.every(origin.above.contains);
  }

  // Runs [work], one of the calls owed at unmount. What it throws is
  // reported to the owner, so that the calls after it still run.
  void _reportErrorOf(VoidCallback work) {
    try {
      work();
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
}
