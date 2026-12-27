import 'package:genesis_tree/genesis_tree.dart';

/// The owner of a console's tree: keeps each error the tree reports, so that
/// it is shown or fed back to the model and does not end the process.
class ConsoleBuildOwner extends BuildOwner {
  final List<TreeErrorDetails> _errors = [];

  @override
  void reportError(TreeErrorDetails details) => _errors.add(details);

  /// Returns the errors reported since the last call, in the order they
  /// arrived, and forgets them.
  List<TreeErrorDetails> takeErrors() {
    final taken = List.of(_errors);
    _errors.clear();
    return taken;
  }
}
