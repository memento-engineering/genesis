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

  // The disposals of the provider's own values that have not run.
  final Set<OwedDisposal> _owed = Set.identity();
}

/// Package-internal: the disposal of one value, which a provider owes.
@internal
final class OwedDisposal {
  /// Creates the disposal that [_dispose] runs, of a value that [keepers]
  /// may keep.
  OwedDisposal(this.keepers, this._dispose) {
    keepers._owed.add(this);
  }

  /// What keeps the value.
  final ValueKeepers keepers;

  /// The keepers of the providers that stood above this value's provider when
  /// it was moved, or dropped, while the value was owed. A move cuts the way up
  /// to them, and the value may have been made from theirs.
  final Set<ValueKeepers> stoodUnder = Set.identity();

  /// Notes that the provider of this value stands under those of [above] as it
  /// is moved or dropped.
  ///
  /// The first relation between two providers wins: one of which a value still
  /// owed stood under this provider is not noted. It has only been moved above
  /// since, and that value goes first.
  void standUnder(Iterable<ValueKeepers> above) => stoodUnder.addAll(
    above.where(
      (provider) =>
          !provider._owed.any((other) => other.stoodUnder.contains(keepers)),
    ),
  );

  final void Function() _dispose;

  /// Whether it has run, also when it threw.
  bool get isDone => _isDone;
  bool _isDone = false;

  /// Disposes the value, once.
  void run() {
    if (_isDone) return;
    _isDone = true;
    keepers._owed.remove(this);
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
          _isBeneath(other, disposal.keepers) &&
          // A value does not wait for one of a provider it stood under, also
          // when that provider has been moved beneath its own since.
          !disposal.stoodUnder.contains(other.keepers) &&
          !_isOwedBefore(
            disposal,
            other,
            // Where the providers stand now says the least: it also gives way
            // to an order that runs through where others stood.
            throughStanding: !other.stoodUnder.contains(disposal.keepers),
          )) {
        yield other;
      }
    }
  }

  // Whether the value of [disposal] is of a provider that is beneath that of
  // [keepers], or was while the value was owed.
  bool _isBeneath(OwedDisposal disposal, ValueKeepers keepers) =>
      disposal.stoodUnder.contains(keepers) ||
      disposal.keepers._above().contains(keepers);

  // Whether [other] waits for [disposal] because a provider that let go of it
  // owed [disposal]. Then the value of [disposal] goes first, whichever of the
  // two providers stands above the other now. With [throughStanding], the way
  // from one to the other also leads over a value that stood under a provider.
  bool _isOwedBefore(
    OwedDisposal disposal,
    OwedDisposal other, {
    required bool throughStanding,
  }) {
    final seen = Set<OwedDisposal>.identity();
    final open = [other];
    while (open.isNotEmpty) {
      final next = open.removeLast().keepers;
      for (final owed in next.disposals.followedBy([
        if (throughStanding)
          for (final inner in _waiting)
            if (inner.stoodUnder.contains(next)) inner,
      ])) {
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
