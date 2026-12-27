import 'package:genesis_foundation/genesis_foundation.dart';

import 'component.dart';
import 'element.dart';
import 'error_details.dart';

/// Stands where a build failed.
///
/// The counterpart of Flutter's `ErrorWidget`. An element that composes one
/// child puts it in the place of that child when its own build throws, and
/// when an error rises to it from beneath. The error is reported to
/// `BuildOwner.reportError` as well.
///
/// It is replaced at the next ordinary rebuild of the element above it: when
/// that element is marked, or is given another component. Nothing rebuilds
/// that element because its build failed.
///
/// It has no child and shows nothing, under every renderer.
class ErrorComponent extends Component {
  /// Creates the stand-in for what threw the error of [details].
  const ErrorComponent(this.details, {super.key});

  /// The report of the error, as `BuildOwner.reportError` receives it.
  final TreeErrorDetails details;

  @override
  Element createElement() => _ErrorElement(this);

  /// Adds the properties of [details] after those of every component.
  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    details.debugFillProperties(properties);
  }
}

class _ErrorElement extends Element {
  _ErrorElement(ErrorComponent super.component);
}
