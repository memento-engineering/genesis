/// The receive side of the dialogue: a live surface that mounts an
/// `updateComponents` message onto a `genesis_tree` and reconciles
/// re-emissions by key.
///
/// Component ids become `Component` keys (tree keys == A2UI component ids), which
/// is what turns whole-tree re-emission into an identity-preserving patch:
/// the root survives because `id == "root"` is a stable key and `canUpdate`
/// holds; kept children are reconciled in place at their new index; removed
/// ids are unmounted; new ids are mounted fresh.
library;

import 'package:genesis_taxonomy/genesis_taxonomy.dart'
    show ComponentRegistry, buildComponentTree;
import 'package:genesis_tree/genesis_tree.dart';

import 'envelope.dart';

/// The id of the root component, by A2UI v0.9 convention (no `rootId` field).
const String rootComponentId = 'root';

/// A live, mountable surface driven by A2UI v0.9 `updateComponents` messages.
///
/// dialogue is registry-agnostic: the [ComponentRegistry] is injected via the
/// constructor, so the surface deserializes against whatever catalog the
/// consumer generated (the wire type names map to the consumer's `Component`
/// species). The surface roots its tree on a [BuildOwner]. A tree that holds
/// a renderer's root, such as a terminal stage, needs a frame to paint it:
/// give the surface a [TreeBinding] and it mounts the tree through that.
///
/// Lifecycle:
///
/// - [mount] builds the first tree from a message and roots it on the owner;
/// - [apply] reconciles a subsequent message against the mounted tree by key,
///   preserving identity.
final class DialogueSurface {
  /// Creates a surface that deserializes through [registry] onto [owner].
  ///
  /// [owner] defaults to a fresh [BuildOwner]. With a [binding], the surface
  /// mounts its tree through it, on the binding's owner, so renderers in the
  /// tree are painted by the binding's frames; [owner] is then left out, or
  /// is the binding's own.
  DialogueSurface({required this.registry, BuildOwner? owner, this.binding})
    : owner = binding?.owner ?? owner ?? BuildOwner() {
    if (binding != null && owner != null && !identical(owner, binding!.owner)) {
      throw ArgumentError.value(
        owner,
        'owner',
        'A surface with a binding roots its tree on the owner of that '
            'binding. Leave owner out, or pass binding.owner.',
      );
    }
  }

  /// The catalog-bound registry deserialization goes through (injected;
  /// dialogue hardcodes no component type names).
  final ComponentRegistry registry;

  /// The tree owner this surface roots its tree on.
  final BuildOwner owner;

  /// The binding this surface mounts its tree through, or null when it
  /// mounts on [owner] directly.
  final TreeBinding? binding;

  Element? _rootElement;

  /// The mounted root element, or null before [mount]. Exposed for inspection
  /// and rendering.
  Element? get rootElement => _rootElement;

  /// Legacy spelling for [rootElement].
  @Deprecated('Use rootElement instead.')
  Element? get rootBranch => rootElement;

  /// The surface id of the last mounted/applied message, or null before
  /// [mount].
  String? get surfaceId => _surfaceId;
  String? _surfaceId;

  /// The message the mounted tree was last built from, or null before
  /// [mount].
  ///
  /// It changes when the tree has taken a message, which is before [apply]
  /// unmounts what that message removed. A caller that keeps its own record
  /// of the applied message reads this when [apply] throws: an error thrown
  /// once the tree has the message, such as one that an override of
  /// [BuildOwner.reportError] throws, leaves the tree on the new message.
  UpdateComponents? get appliedMessage => _appliedMessage;
  UpdateComponents? _appliedMessage;

  /// Mounts [message] as the initial tree: deserializes the flat components
  /// into a keyed `Component` tree (root by `id == "root"`) through the registry,
  /// roots it on the owner, and returns the mounted root [Element]. With a
  /// [binding], the first frame has run when this returns; if that frame
  /// throws, the surface is mounted and the error propagates.
  ///
  /// A component whose build throws does not fail the mount: an
  /// [ErrorComponent] stands in place of what it builds, this returns with
  /// [message] applied, and the caller's owner has the report, through
  /// [BuildOwner.reportError]. An error that reaches the root with no
  /// component on the way to hold it is thrown, and nothing stays mounted.
  ///
  /// Throws if already mounted (call [apply] for subsequent messages).
  /// Deserialization faults (dangling child id, duplicate id, cycle, unknown
  /// type, bad props) surface as `genesis_taxonomy` `TaxonomyException`s.
  Element mount(UpdateComponents message) {
    if (_rootElement != null) {
      throw StateError(
        'DialogueSurface already mounted; use apply() to reconcile a '
        'subsequent updateComponents message',
      );
    }
    final rootComponent = buildComponentTree(
      registry,
      message.components,
      rootId: rootComponentId,
    );
    final binding = this.binding;
    final Element element;
    if (binding == null) {
      element = owner.mountRoot(rootComponent);
    } else {
      // A root that is attached already is somebody else's.
      final free = binding.rootElement == null;
      try {
        binding.attachRoot(rootComponent);
      } catch (_) {
        // A mount that throws, or that the binding refuses, leaves nothing
        // mounted. A first frame that throws leaves the root attached, so
        // the surface is mounted.
        final attached = binding.rootElement;
        if (free && attached != null) {
          _surfaceId = message.surfaceId;
          _appliedMessage = message;
          _rootElement = attached;
        }
        rethrow;
      }
      element = binding.rootElement!;
    }
    _surfaceId = message.surfaceId;
    _appliedMessage = message;
    return _rootElement = element;
  }

  /// Reconciles [message] against the mounted tree **by key**, preserving
  /// element identity.
  ///
  /// Builds the new keyed `Component` tree from the message and calls
  /// `rootElement.update(newRootComponent)`: the root id is `"root"` (a stable key)
  /// and its component type is immutable across re-emissions, so the root
  /// element updates in place, reconciling its children by key. Kept ids keep
  /// their `Element` instances (reordered at their new index, deep into moved
  /// subtrees); a prop-changed id keeps its instance with the new component;
  /// removed ids are unmounted (`.mounted == false`) before this returns;
  /// inserted ids are mounted fresh. When the update leaves an element
  /// dirty, the removed ids are unmounted by the flush that builds it.
  ///
  /// A component whose build throws does not fail the update: an
  /// [ErrorComponent] stands in place of what it built before, this returns
  /// with [message] applied, and the caller's owner has the report, through
  /// [BuildOwner.reportError].
  ///
  /// An error that reaches the root with no component on the way to hold it,
  /// such as that of a `State.initState` directly beneath the data components
  /// of a message, is thrown. What the update had already removed is unmounted
  /// before the error propagates, and [appliedMessage] keeps the earlier
  /// message.
  ///
  /// When the disposal of a removed component throws, this returns with
  /// [appliedMessage] on the new message, and the caller's owner has the report,
  /// through [BuildOwner.reportError].
  ///
  /// Honest limit (the reconcile fast path): the fast path skips only on
  /// `identical()` seeds, and freshly *deserialized* seeds are never
  /// identical — so re-applying a byte-identical message does not short-circuit
  /// the reconcile. Keyed identity preservation still holds; only the skip
  /// optimization does not fire on the wire path.
  ///
  /// Throws [StateError] if called before [mount], or if the message changes
  /// the root component type. The surface performs this compatibility check
  /// in release mode before it touches the mounted tree.
  void apply(UpdateComponents message) {
    final root = _rootElement;
    if (root == null) {
      throw StateError('DialogueSurface not mounted; call mount() first');
    }
    final newRootComponent = buildComponentTree(
      registry,
      message.components,
      rootId: rootComponentId,
    );
    if (!Component.canUpdate(root.component, newRootComponent)) {
      throw StateError(
        'DialogueSurface.apply: incompatible root component for component id '
        '"$rootComponentId" — the mounted root is ${root.component.runtimeType} '
        'and this message builds a ${newRootComponent.runtimeType}. The root '
        'component type is immutable across re-emissions: the surface has no '
        'teardown/remount path, so a root-type change is rejected here rather '
        'than corrupting the mounted tree. Re-emit the same root component '
        'type, or build a new surface.',
      );
    }
    try {
      root.update(newRootComponent);
    } catch (_) {
      // Nothing takes this update up again, so what it removed before it
      // threw is unmounted now. The update's own error is the one thrown;
      // those of the disposals are reported to the owner.
      try {
        owner.finalizeTree();
      } catch (_) {}
      rethrow;
    }
    // Committed only after a successful update: a throwing update must not
    // leave the surface metadata describing a message the tree never took.
    _surfaceId = message.surfaceId;
    _appliedMessage = message;
    // This reconcile ran outside a flush, so it ends its own work: what the
    // message removed is unmounted now, not at some later flush.
    owner.finalizeTree();
  }
}
