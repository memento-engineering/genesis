/// Marks a class whose instances are derived, never constructed bare.
///
/// A value that composes down a tree — a service bundle, a posture, an
/// environment — is built inside its own library and reached everywhere else
/// through a `derive` or `copyWith` on the ambient value, so a field set
/// above is never silently dropped below. `genesis_lint`'s
/// `derive_dont_construct` rejects a constructor call of an annotated class
/// from any other library.
///
/// Use the [deriveOnly] constant rather than constructing this class.
final class DeriveOnly {
  /// Creates the marker; prefer the [deriveOnly] constant.
  const DeriveOnly();
}

/// Marks a class as constructed only inside its own library.
const deriveOnly = DeriveOnly();

/// Marked a method or function that starts, changes or stops something outside
/// the tree, such as a process, a write or a delivery.
///
/// No `genesis_lint` rule reads this mark; it stays declared until no consumer
/// uses it.
///
/// Use the [effect] constant rather than constructing this class.
final class EffectMarker {
  /// Creates the marker; prefer the [effect] constant.
  const EffectMarker();
}

/// The mark of a member that performs an effect; see [EffectMarker].
const effect = EffectMarker();

/// Marked a class, typically an Element, that owned effects through its
/// lifecycle.
///
/// No `genesis_lint` rule reads this mark; it stays declared until no consumer
/// uses it.
///
/// Use the [effectLeaf] constant rather than constructing this class.
final class EffectLeafMarker {
  /// Creates the marker; prefer the [effectLeaf] constant.
  const EffectLeafMarker();
}

/// The mark of a class that owns effects; see [EffectLeafMarker].
const effectLeaf = EffectLeafMarker();
