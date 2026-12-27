import 'package:genesis_tree/genesis_tree.dart';

/// A build owner that keeps every error the tree reports to it.
class RecordingBuildOwner extends BuildOwner {
  /// What was reported and not taken yet, in the order it arrived.
  final errors = <TreeErrorDetails>[];

  @override
  void reportError(TreeErrorDetails details) => errors.add(details);

  /// Returns [errors] and clears it.
  List<TreeErrorDetails> takeErrors() {
    final taken = List.of(errors);
    errors.clear();
    return taken;
  }
}
