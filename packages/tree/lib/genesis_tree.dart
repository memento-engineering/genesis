/// A domain-free Component/Element tree engine: Flutter's keyed-reconcile
/// model in pure Dart.
///
/// `Component` is immutable configuration, `Element` is its mounted identity,
/// and `BuildContext` remains a separate capability handle. `BuildOwner`
/// schedules synchronous rebuilds. Composition APIs remain experimental until
/// two consumers have built on them.
library;

export 'package:genesis_foundation/genesis_foundation.dart';
export 'package:state_notifier/state_notifier.dart'
    show
        DependencyNotFoundException,
        ErrorListener,
        Locator,
        LocatorMixin,
        RemoveListener,
        StateNotifier,
        StateNotifierListenerError;

export 'src/binding.dart';
export 'src/build_context.dart' hide createBuildContext, createTreeContext;
export 'src/build_owner.dart';
export 'src/buildable_element.dart' hide isBuildCallRunning;
export 'src/component.dart';
export 'src/consumer.dart';
export 'src/element.dart'
    hide
        InheritedBranchBase,
        InheritedElementBase,
        TeardownErrorCallback,
        buildFailedAtOrAbove,
        deactivateRecursively,
        describeElementChain,
        dropFailedChild,
        inactiveElementError,
        lastBuildFailed,
        markBuildFailed,
        mayBeStalePlaces,
        mountOrderOf,
        parentOf,
        unmountRecursively;
export 'src/error_component.dart';
export 'src/error_details.dart';
export 'src/hook_component.dart';
export 'src/inherited.dart';
export 'src/inherited_provider.dart'
    hide ProviderSelection, runInInitStatePhase;
export 'src/key.dart';
export 'src/lifecycle_provider.dart';
export 'src/multi_child.dart';
export 'src/provider.dart';
export 'src/proxy_provider.dart';
export 'src/single_child.dart';
export 'src/state_notifier_provider.dart';
export 'src/stateful.dart';
export 'src/stateless.dart';
export 'src/tree_lifecycle_participant.dart';
export 'src/tree_lifecycle_phase.dart';
export 'src/watch.dart';
