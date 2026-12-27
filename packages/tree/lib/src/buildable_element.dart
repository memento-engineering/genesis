/// EXPERIMENTAL: this API may change before 1.0.
library;

import 'package:meta/meta.dart';

import 'build_context.dart';
import 'component.dart';
import 'element.dart';

/// A element that composes by building a single child [Component] — the
/// ComponentElement analogue. Defines the rebuild hook as re-running [build],
/// so a config update re-runs the builder.
abstract class BuildableElement extends Element {
  /// Forwards [component] to [Element].
  BuildableElement(super.component);

  Element? _child;

  // True while the call of [build] runs, and not while the child it returned
  // is reconciled.
  bool _buildCallRunning = false;

  /// The mounted child element built by [build]. Exposed for testing.
  /// Do not use in production code.
  Element? get child => _child;

  /// Builds the child configuration. [context] is this element's capability
  /// handle — never the element itself.
  @protected
  Component build(BuildContext context);

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    // First build is unconditional (Flutter's _firstBuild): a freshly mounted
    // BuildableElement builds its subtree immediately, so mountRoot(component)
    // produces a tree without an external markNeedsRebuild. Subsequent
    // rebuilds flow through markNeedsRebuild + BuildOwner.flush, or through
    // update().
    performRebuild();
  }

  @override
  void performRebuild() {
    final Component built;
    _buildCallRunning = true;
    try {
      built = build(context);
    } finally {
      _buildCallRunning = false;
    }
    _child = updateChild(_child, built, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

/// Package-internal: whether the `build` call of [element] is running now.
///
/// False while its child is reconciled, and for every element that is not a
/// [BuildableElement].
@internal
bool isBuildCallRunning(Element element) =>
    element is BuildableElement && element._buildCallRunning;

/// Legacy name for [BuildableElement].
@Deprecated('Use BuildableElement instead.')
typedef ComponentBranch = BuildableElement;
