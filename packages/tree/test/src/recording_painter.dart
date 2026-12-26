import 'package:genesis_tree/data.dart';
import 'package:meta/meta.dart';

/// A painter that calls [onPaint] with the context of each paint.
///
/// Make it outside any builder: a painter made in a build is another painter
/// after every build.
class RecordingPainter extends DataPainter {
  RecordingPainter(this.onPaint, {this.onShouldRepaint});

  final void Function(DataPaintingContext context) onPaint;

  /// Answers [shouldRepaint] with the painter this one replaces. Without it
  /// the answer is false.
  final bool Function(DataPainter previous)? onShouldRepaint;

  @override
  @protected
  void paint(DataPaintingContext context) => onPaint(context);

  @override
  @protected
  bool shouldRepaint(RecordingPainter previous) =>
      onShouldRepaint?.call(previous) ?? false;
}
