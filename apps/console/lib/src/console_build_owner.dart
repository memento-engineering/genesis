import 'package:genesis_tree/genesis_tree.dart';

/// The owner of a console's tree: keeps each error the tree reports, so that
/// it is shown or fed back to the model and does not end the process.
class ConsoleBuildOwner extends BuildOwner {
  final List<TreeErrorDetails> _errors = [];

  @override
  void reportError(TreeErrorDetails details) => _errors.add(details);

  /// How many reported errors wait to be taken.
  int get errorCount => _errors.length;

  /// Returns the errors that wait, in the order they arrived, and forgets
  /// them. The first [skip] of them are left waiting.
  List<TreeErrorDetails> takeErrors({int skip = 0}) {
    final taken = _errors.skip(skip).toList();
    _errors.length -= taken.length;
    return taken;
  }
}
