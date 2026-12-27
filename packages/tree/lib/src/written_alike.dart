/// EXPERIMENTAL: this API may change before 1.0.
library;

/// Package-internal: whether the scalars [a] and [b] are the same value to
/// the data renderer, which is when they are written alike.
///
/// `1` is not `1.0` and `0.0` is not `-0.0`, although each pair is equal, and
/// one NaN is another.
bool writtenAlike(Object? a, Object? b) {
  // Numbers by identity, which tells 1 from 1.0 and -0.0 from 0.0.
  if (identical(a, b)) return true;
  if (a is String) return a == b;
  return a is double && b is double && a.isNaN && b.isNaN;
}
