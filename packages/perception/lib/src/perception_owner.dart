import 'package:genesis_tree/genesis_tree.dart';

/// Owns the root element, holds the dirty set, and drives synchronous
/// depth-ordered harvest flushes — `PerceptionOwner` builds on [BuildOwner]
/// by extension.
///
/// The scheduler mechanics (dirty set, depth-ordered drain, the callback
/// that announces a flush is owed, id issuance) are all inherited; this class
/// adds the measurement domain's names for them. A `PerceptionOwner` is
/// usable anywhere a [BuildOwner] is expected.
class PerceptionOwner extends BuildOwner {
  /// Domain alias of [BuildOwner.onNeedsFlush]: called when a
  /// [flushHarvest] becomes owed, which includes a reconcile made outside a
  /// flush that dropped an element. See [BuildOwner.onNeedsFlush] for when it
  /// is called again.
  VoidCallback? get onNeedsHarvest => onNeedsFlush;
  set onNeedsHarvest(VoidCallback? callback) => onNeedsFlush = callback;

  /// Domain alias of [BuildOwner.flush]: drains the dirty set in depth order
  /// and returns the elements this call actually rebuilt, in flush order —
  /// the drained dirty set exposed to harvest backends. An element that its
  /// parent dropped is not harvested, and is unmounted before this returns
  /// unless another parent took it by its [GlobalKey].
  List<Element> flushHarvest() => flush();
}
