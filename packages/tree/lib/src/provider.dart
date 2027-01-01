import 'package:genesis_tree/genesis_tree.dart';

import 'inherited_provider.dart' show ProviderSelection;

/// Creates the value a [Provider] OWNS, from ambient tree state.
///
/// Runs exactly once per mount, inside `initState`. Lookups through [BuildContext]
/// here must be dependency-free — use the [ProviderBuildContext.read] verb (the
/// substrate asserts on a build-binding `dependOn` lookup in `initState`). This
/// is how a provider constructs its value from ambient configuration provided
/// by an ancestor.
typedef ProviderCreate<T> = T Function(BuildContext context);

/// Disposes a value a [Provider] CREATED.
///
/// Never called for an adopted ([Provider.value]) instance — ownership follows
/// construction: the tree disposes only what the tree created. Runs only after the provider's subtree is FULLY unmounted, so a
/// descendant `State` that kept a handle to the value (taken with `watch` in
/// `didChangeDependencies`) can still call it from its own `dispose`, and a
/// [Nest] chain disposes inner-before-outer (reverse creation order — a value
/// built from an ancestor-provided one goes down before its dependency).
///
/// A `State` never looks the value up at disposal: `watch` and `read` throw
/// from `State.dispose`, because an element that is being disposed has left
/// the tree. It calls the handle it stored.
typedef ProviderDispose<T> = void Function(T value);

/// Provides an ambient value of type [T] to its subtree.
///
/// It is one element in the tree, and it composes both ways:
///
/// - standalone, wrapping its own `child:`;
/// - as a link in a [MultiProvider], the form for several providers:
///
/// ```dart
/// MultiProvider(
///   providers: [
///     Provider<Settings>(create: (context) => Settings(...)),
///     Provider<Client>(create: (context) => Client(...)),
///   ],
///   child: Application(),
/// )
/// ```
///
/// **A value that may be absent.** Write the type argument as nullable:
/// `Provider<SomeService?>`. A null value is no value: the provider stays in
/// the tree and hides an outer one, `watch<SomeService?>()` beneath it returns
/// null, `watch<SomeService>()` throws, and [ProviderDispose] is not called
/// for it. `Provider<SomeService>` and `Provider<SomeService?>` are found by
/// the same lookups.
///
/// **Lifecycle.** A create-provider runs [ProviderCreate] exactly once per
/// mount, in `initState`; the tree owns the created value and disposes it at
/// unmount through [ProviderDispose] — AFTER the subtree is fully down, so
/// a handle that a descendant `State` kept is still live in its `dispose`,
/// and a [Nest] chain disposes inner-before-outer. The [ProviderDispose] is
/// the one of the configuration the provider was mounted with. A
/// [Provider.value] provider ADOPTS an instance held by another owner and
/// never disposes it.
///
/// **Failed mount.** An error of `create` leaves the provider, and the nearest
/// element above that has one child and shows nothing itself holds it: the
/// provider goes, with everything between the two, a stand-in takes
/// its place, and the error is reported to [BuildOwner.reportError]. In a
/// [Nest] that element is the link of the provider, so the earlier links stay
/// and keep what they created. The next rebuild of that element runs `create`
/// again. With no such element above, the error fails [BuildOwner.mountRoot],
/// and the unwind strands no owned value: every provider that is unmounted
/// disposes what it created, in reverse creation order, before the error
/// rethrows.
///
/// **Reconcile.** Same runtimeType + key updates in place. A `.value` update
/// provides the new instance, and rebuilds those who watch it when it is not
/// equal to the old one by `==`. A create-provider never re-runs `create` on
/// update. A type or key change is unmount + remount by substrate rules — the
/// provider's kind (create vs `.value`) is therefore fixed for the life of a
/// mounted element. An update from one to the other throws a [StateError],
/// which the element above holds: the provider is dropped, what it owns is
/// disposed, and the next rebuild of that element mounts it fresh.
///
/// **Availability.** Descendants bind with [ProviderBuildContext.watch] —
/// nullable when asked: `watch<T>()` throws [StateError] when no provider of
/// `T` is in scope, `watch<T?>()` returns null, which is how a caller declares
/// absence a designed posture.
/// A provider is seen by the elements beneath it and by no others. An element
/// that a [GlobalKey] moves beneath a provider reads again there; an element
/// beside a provider is never rebuilt for it.
///
/// Extend [InheritedProvider] for a provider that replaces its value by
/// itself.
final class Provider<T> extends InheritedProvider<T> {
  /// A provider whose value the TREE creates and owns: [create] runs once per
  /// mount and [dispose] (if any) runs at unmount with the created value, or
  /// later while something that a [GlobalKey] moved away may still call it.
  ///
  /// Never pass a pre-built instance through [create] — that falsely assigns
  /// ownership to the tree; adopt it with
  /// [Provider.value] instead.
  const Provider({
    required ProviderCreate<T> create,
    ProviderDispose<T>? dispose,
    super.child,
    super.key,
  }) : _adopts = false,
       _create = create,
       _dispose = dispose,
       _value = null;

  /// A provider ADOPTING [value] — an instance held by another owner. The tree
  /// never disposes it; a changed value on reconcile propagates to dependents.
  const Provider.value({required T value, super.child, super.key})
    : _adopts = true,
      _value = value,
      _create = null,
      _dispose = null;

  /// The nearest value of [T] above the element of [context].
  ///
  /// With [listen] true, the default, it binds that element to the provider
  /// that holds the value, so a changed value rebuilds the element. It is what
  /// [ProviderBuildContext.watch] calls and has the same rules, so it is
  /// refused in `State.initState`.
  ///
  /// With [listen] false it registers nothing. It is what
  /// [ProviderBuildContext.read] calls: the result is for a call made now, and
  /// is not stored.
  ///
  /// When no provider of [T] stands above the element, or the nearest one holds
  /// no value, a non-nullable [T] throws [StateError] and a nullable [T] gives
  /// null. The error names the verb the call stands for: `watch` when it
  /// listens and `read` when it does not.
  static T of<T>(BuildContext context, {bool listen = true}) {
    final value = listen
        ? context.dependOnInheritedValueOfExactType<T?>()
        : context.getInheritedValueOfExactType<T?>();
    if (value == null && null is! T) {
      final verb = listen ? 'watch' : 'read';
      throw _noValueError<T>(
        context,
        call: '$verb<$T>()',
        nullableCall: '$verb<$T?>()',
      );
    }
    return value as T;
  }

  /// The kind of this provider. Not read off [_value], which is null for an
  /// adopted null too.
  final bool _adopts;
  final ProviderCreate<T>? _create;
  final ProviderDispose<T>? _dispose;
  final T? _value;

  @override
  InheritedProviderState<T, Provider<T>> createState() =>
      _ProviderValueState<T>();
}

final class _ProviderValueState<T>
    extends InheritedProviderState<T, Provider<T>> {
  /// The callback of the configuration the provider was mounted with. Null
  /// for an adopted value, which the tree never disposes.
  ProviderDispose<T>? _dispose;

  @override
  void initState() {
    _dispose = component._dispose;
    final create = component._create;
    setValue(create != null ? create(context) : component._value as T);
  }

  @override
  void didUpdateComponent(Provider<T> oldComponent) {
    final adopts = component._adopts;
    if (adopts != oldComponent._adopts) {
      // Loud in every build mode: adopting a value over an owned one would
      // shadow it while its disposal stays armed.
      final (from, into) = adopts
          ? ('create:', '.value')
          : ('.value', 'create:');
      throw StateError(
        'Provider<$T> reconciled from $from into $into — the provider kind '
        'is fixed for the life of a mounted element (same runtimeType + key '
        'updates in place). Change the type or key to remount instead.',
      );
    }
    if (adopts) setValue(component._value as T);
  }

  @override
  bool updateShouldNotify(T previous, T current) =>
      !component._adopts || previous != current;

  @override
  void disposeValue(T value) => _dispose?.call(value);
}

/// Provides several values to one subtree, without nesting the providers by
/// hand.
///
/// ```dart
/// MultiProvider(
///   providers: [
///     Provider<Settings>(create: (context) => Settings(...)),
///     ProxyProvider<Settings, Client>(
///       update: (context, settings, previous) => Client(settings),
///     ),
///   ],
///   child: Application(),
/// )
/// ```
///
/// The first entry is outermost.
/// Each entry sees the values of the ones before it, and none of those after
/// it. The child sees them all.
///
/// It is a [Nest] under a name of its own, and adds nothing to it: any
/// [SingleChildComponent] may stand in the list, and a `MultiProvider` that is
/// itself a link of a chain may leave its child null, because the chain
/// supplies it.
class MultiProvider extends Nest {
  /// Creates a chain of [providers] over [child], the first outermost.
  ///
  /// Leave [child] null only where an enclosing [Nest] supplies it.
  const MultiProvider({
    required List<SingleChildComponent> providers,
    super.child,
    super.key,
  }) : super(children: providers);
}

// The error for [call], a lookup of a [T] that found no value. [nullableCall]
// is what to write where absence is acceptable.
StateError _noValueError<T>(
  BuildContext context, {
  required String call,
  required String nullableCall,
}) => StateError(
  '$call found no provider of $T in scope for element '
  '${context.elementId} (key ${context.key}), or the nearest one holds '
  'no value. Provide a value above this element '
  '(Provider<$T>), or write $nullableCall if absence is acceptable.',
);

/// Adds the provider lookup verbs to [BuildContext] — three verbs, one lookup
/// system: [watch] binds to the whole value, [select] binds to a part of it,
/// and [read] binds to nothing.
///
/// **Nullability follows the type argument.** Each verb is one lookup and one
/// cast. Every provider registers under the NULLABLE spelling of its type and
/// every lookup asks for that spelling, so `T` and `T?` resolve the same
/// `Provider<T>`. `watch<T>()` / `read<T>()` throw a [StateError] naming the
/// type and the requesting element when no provider of `T` is in scope, or when
/// the nearest one holds no value — a missing dependency is a composition
/// defect. `watch<T?>()` / `read<T?>()` return null for absence — nullable when
/// asked, which is how a caller declares absence a designed posture. `select`
/// follows the same rule: `select<T, R>` throws, and `select<T?, R>` hands its
/// selector null.
extension ProviderBuildContext on BuildContext {
  /// The build-time BINDING verb: the nearest [T], binding this element to the
  /// provider that holds it, so a changed value rebuilds this element.
  ///
  /// Nullable when asked: when no provider of [T] stands above this element, or
  /// the nearest one holds no value, a non-nullable [T] throws [StateError] and
  /// a nullable [T] gives null. An element that found none is not rebuilt when
  /// a provider mounts elsewhere in the tree. It reads again when it is next
  /// built, or when a [GlobalKey] moves it.
  ///
  /// Use [read] for a non-binding snapshot lookup from an effect path.
  T watch<T>() => Provider.of<T>(this);

  /// The effect-path SNAPSHOT verb: the nearest [T] without registering any
  /// dependency. A later change, mount, or unmount of the provider does not
  /// rebuild this element.
  ///
  /// Nullable when asked: when no provider of [T] stands above this element, or
  /// the nearest one holds no value, a non-nullable [T] throws [StateError] and
  /// a nullable [T] gives null.
  T read<T>() => Provider.of<T>(this, listen: false);

  /// The build-time verb for a PART of a value: what [selector] returns for
  /// the nearest [T], binding this element to that part, so that it is not
  /// rebuilt for a change of the rest.
  ///
  /// ```dart
  /// final name = context.select<User, String>((user) => user.name);
  /// ```
  ///
  /// When one value replaces another, [selector] runs against the new one, and
  /// this element is rebuilt when the result differs, or when [selector]
  /// throws. Results are compared with `==`, and lists, sets and maps by their
  /// contents, so a selector may return a new list each time. A value that
  /// arrives where none was held, or that goes absent, always rebuilds this
  /// element.
  ///
  /// Call it from a build only, as often as needed. The parts that count are
  /// those the last build selected. Everywhere else it throws a [StateError]:
  /// use [watch] in `didChangeDependencies`, or [read] for a call made now.
  /// (`State.initState` refuses it as it refuses [watch].) An element that also
  /// watches the whole value is rebuilt for every change of it.
  ///
  /// Nullable when asked: when no provider of [T] stands above this element, or
  /// the nearest one holds no value, a non-nullable [T] throws [StateError] and
  /// a nullable [T] gives [selector] null.
  ///
  /// Select data, and not an object that the provider disposes: this element
  /// is not told when an equal object takes its place, and would keep one that
  /// is disposed. Take such an object with [watch].
  ///
  /// The value must come from a provider. Over a plain [InheritedComponent] it
  /// throws an [ArgumentError].
  R select<T, R>(R Function(T value) selector) {
    final selection = ProviderSelection<T, R>(selector);
    dependOnInheritedValueOfExactType<T?>(aspect: selection);
    // No provider was reached, or it holds no value and T is not nullable.
    if (!selection.hasOutcome) selection.resolve(null);
    if (!selection.hasOutcome) {
      throw _noValueError<T>(
        this,
        call: 'select<$T, $R>(...)',
        nullableCall: 'select<$T?, $R>(...)',
      );
    }
    return selection.outcome;
  }
}
