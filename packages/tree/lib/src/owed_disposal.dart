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

/// Package-internal: when and where a provider first got one of its values.
/// The value may have been made from what was there then, and from nothing
/// that came later.
@internal
final class ValueOrigin {
  /// Notes a value that its provider gets now, beneath the providers of [above].
  ValueOrigin(Iterable<ValueKeepers> above) : _got = _count++ {
    this.above.addAll(above);
  }

  // Counts what happens to values, to tell which of two things came first.
  static int _count = 0;

  final int _got;

  // When the provider stopped holding the value. Null while it has not.
  int? _gone;

  /// Notes that the provider holds the value no longer.
  void end() => _gone = _count++;

  /// Notes that the provider holds the value, or is to hold it, again.
  void resume() => _gone = null;

  // Whether [other] was got later than this one, while this one was still held.
  bool _wasHeldWhenGot(ValueOrigin other) {
    final gone = _gone;
    return other._got > _got && (gone == null || gone > other._got);
  }

  /// The keepers of the providers that stood above. A later move of the
  /// value's provider cuts the way up to them.
  final Set<ValueKeepers> above = Set.identity();
}

/// Package-internal: the disposal of one value, which a provider owes.
@internal
final class OwedDisposal {
  /// Creates the disposal that [_dispose] runs, of a value that [keepers]
  /// may keep. [_origin] is absent for a disposal of no provider's value.
  OwedDisposal(this.keepers, this._dispose, [this._origin]);

  /// What keeps the value.
  final ValueKeepers keepers;

  final ValueOrigin? _origin;

  /// The keepers of the providers that this value is held to have stood
  /// beneath, as [standWhereGot] notes them. A later move of its provider cuts
  /// the way up to them, and the value may have been made from theirs. The
  /// relation is one of this value alone: another value of the same provider
  /// has its own.
  final Set<ValueKeepers> stoodUnder = Set.identity();

  /// Notes in [stoodUnder] the providers that stood above when the provider of
  /// this value got it.
  void standWhereGot() => stoodUnder.addAll(_origin?.above ?? const {});

  // Whether this value is an inner one of [outer] by where the two stood: it
  // stood beneath the provider of that one. When each was got beneath the
  // provider of the other, only one that was got while the other was still held
  // may have been made from it, and that one is the inner one. It takes one of
  // the two to have noted where it stood: the other may be held by a provider
  // that has not moved since, which notes nothing.
  bool _isInnerOf(OwedDisposal outer) {
    if (_wasGotBeneath(outer.keepers) && outer._wasGotBeneath(keepers)) {
      return (stoodUnder.contains(outer.keepers) ||
              outer.stoodUnder.contains(keepers)) &&
          _wasGotWhileHeld(outer);
    }
    return stoodUnder.contains(outer.keepers);
  }

  // Whether this value was got while [outer] was held, so that it may have
  // been made from that one.
  bool _wasGotWhileHeld(OwedDisposal outer) {
    final got = _origin;
    return got != null && (outer._origin?._wasHeldWhenGot(got) ?? false);
  }

  bool _wasGotBeneath(ValueKeepers provider) =>
      _origin?.above.contains(provider) ?? false;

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
      if (other.isDone || identical(other.keepers, disposal.keepers)) continue;
      final stoodInside = other._isInnerOf(disposal);
      // Where the providers stand now says the least. A value does not wait for
      // one of a provider it stood under, also when that provider has been
      // moved beneath its own since.
      final standsInside =
          !stoodInside &&
          !disposal.stoodUnder.contains(other.keepers) &&
          other.keepers._above().contains(disposal.keepers);
      if ((stoodInside || standsInside) &&
          // Where they stand now also gives way to an order that runs through
          // where others stood.
          !_isOwedBefore(disposal, other, throughStanding: standsInside)) {
        yield other;
      }
    }
  }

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
      final next = open.removeLast();
      for (final owed in next.keepers.disposals.followedBy([
        if (throughStanding)
          // Taking a wait away asks for more than adding one: a value that
          // cannot have been made from the next one is no way to it.
          for (final inner in _waiting)
            if (inner._isInnerOf(next) && inner._wasGotWhileHeld(next)) inner,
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
