/// EXPERIMENTAL: this API may change before 1.0.
library;

/// Package-internal: the JSON Pointer (RFC 6901) of the child that [token]
/// names beneath the value at [parent].
///
/// In [token] a `~` is written `~0` and a `/` is written `~1`.
String childPointer(String parent, String token) {
  // The tilde first: the other way round would escape the one in `~1`.
  final escaped = token.replaceAll('~', '~0').replaceAll('/', '~1');
  return '$parent/$escaped';
}
