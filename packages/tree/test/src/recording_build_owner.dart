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

/// Runs [frame], and returns what was thrown in it and reported to the owner
/// of [binding], a [RecordingBuildOwner], in the order it arrived.
///
/// What [frame] throws itself leaves this call, so a test that lists the
/// reports also asserts that nothing was thrown.
List<Object> reportedBy(TreeBinding binding, void Function() frame) {
  frame();
  final owner = binding.owner as RecordingBuildOwner;
  return [for (final report in owner.takeErrors()) report.exception];
}

/// Runs [frame] and throws the one error that was reported to [owner] in it,
/// if there was one. For a helper that reads what a painter refuses as a
/// throw.
void throwReported(RecordingBuildOwner owner, void Function() frame) {
  frame();
  final reports = owner.takeErrors();
  if (reports.isEmpty) return;
  final report = reports.single;
  Error.throwWithStackTrace(report.exception, report.stack!);
}
