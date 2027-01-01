import 'package:meta/meta.dart';

import 'element.dart';

/// Package-internal: what keeps the values of one provider from being
/// disposed. The element of the provider fills it.
@internal
final class ValueKeepers {
  /// Creates the keepers of a provider. [_above] returns the keepers of the
  /// providers above it, where it is now or where it left the tree.
  ValueKeepers([this._above = _none]);

  static List<ValueKeepers> _none() => const [];

  final List<ValueKeepers> Function() _above;

  /// The elements that left the tree, or moved in it, while they depended on
  /// the provider, and that may still call what they took there.
  final Set<Element> displaced = Set.identity();

  /// The disposals that providers among such elements still owed when they let
  /// go of this one.
  final Set<OwedDisposal> disposals = Set.identity();
}

/// Package-internal: the disposal of one value, which a provider owes.
@internal
final class OwedDisposal {
  /// Creates the disposal that [_dispose] runs, of a value that [keepers]
  /// may keep.
  OwedDisposal(this.keepers, this._dispose);

  /// What keeps the value.
  final ValueKeepers keepers;

  final void Function() _dispose;

  /// Whether it has run, also when it threw.
  bool get isDone => _isDone;
  bool _isDone = false;

  /// Disposes the value, once.
  void run() {
    if (_isDone) return;
    _isDone = true;
    _dispose();
  }
}

/// Package-internal: the disposals that wait, in the order they began to.
@internal
final class WaitingDisposals {
  final List<OwedDisposal> _waiting = [];

  /// Whether [disposal] is waiting here.
  bool contains(OwedDisposal disposal) => _waiting.contains(disposal);

  /// Lets [disposal] wait from now on, unless it waits already.
  void add(OwedDisposal disposal) {
    if (!_waiting.contains(disposal)) _waiting.add(disposal);
  }

  /// Takes [disposal] out, which is about to run.
  void remove(OwedDisposal disposal) => _waiting.remove(disposal);

  /// Whether something keeps [disposal] from running now.
  ///
  /// [queued] are disposals that run later in the same finalize. They keep it
  /// like those that wait, when they belong to a provider beneath its own.
  bool keeps(
    OwedDisposal disposal, {
    Iterable<OwedDisposal> queued = const [],
  }) =>
      disposal.keepers.displaced.isNotEmpty ||
      _keepersOf(disposal, queued).isNotEmpty;

  // The disposals that have to run before [disposal].
  Iterable<OwedDisposal> _keepersOf(
    OwedDisposal disposal, [
    Iterable<OwedDisposal> queued = const [],
  ]) sync* {
    for (final owed in disposal.keepers.disposals) {
      if (!owed.isDone) yield owed;
    }
    for (final other in _waiting.followedBy(queued)) {
      if (!other.isDone &&
          !identical(other.keepers, disposal.keepers) &&
          other.keepers._above().contains(disposal.keepers) &&
          !_isOwedBefore(disposal, other)) {
        yield other;
      }
    }
  }

  // Whether [other] waits for [disposal] because a provider that let go of it
  // owed [disposal]. Then the value of [disposal] goes first, whichever of the
  // two providers stands above the other now.
  bool _isOwedBefore(OwedDisposal disposal, OwedDisposal other) {
    final seen = Set<OwedDisposal>.identity();
    final open = [other];
    while (open.isNotEmpty) {
      for (final owed in open.removeLast().keepers.disposals) {
        if (owed.isDone) continue;
        if (identical(owed, disposal)) return true;
        if (seen.add(owed)) open.add(owed);
      }
    }
    return false;
  }

  /// The disposals that wait no longer, in the order they began to wait:
  /// those that nothing keeps, and those that only each other keep.
  List<OwedDisposal> get ready => [
    for (final disposal in _waiting)
      if (_isReady(disposal)) disposal,
  ];

  // No element keeps it, and whatever has to run before it waits for it in
  // turn. A disposal that an element keeps is never ready, and it holds up
  // only those that wait for it.
  bool _isReady(OwedDisposal disposal) =>
      disposal.keepers.displaced.isEmpty &&
      _allKeepersOf(disposal).every(
        (other) =>
            other.keepers.displaced.isEmpty &&
            _waiting.contains(other) &&
            _allKeepersOf(other).contains(disposal),
      );

  // Everything that has to run before [disposal], directly or through
  // another. It holds [disposal] itself when that is part of a circle.
  Set<OwedDisposal> _allKeepersOf(OwedDisposal disposal) {
    final all = Set<OwedDisposal>.identity();
    final open = [disposal];
    while (open.isNotEmpty) {
      for (final keeper in _keepersOf(open.removeLast())) {
        if (all.add(keeper)) open.add(keeper);
      }
    }
    return all;
  }
}
