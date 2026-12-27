import 'package:genesis_foundation/genesis_foundation.dart';

/// What a tree reports about an error it caught.
///
/// The counterpart of Flutter's `FlutterErrorDetails`. A tree hands one to
/// `BuildOwner.reportError` for each error it caught, when the call that
/// caught it is about to return.
///
/// [debugFillProperties] describes it as typed properties and [toString] as
/// text.
final class TreeErrorDetails with Diagnosticable {
  /// Creates the report of [exception].
  const TreeErrorDetails({
    required this.exception,
    this.stack,
    this.library = 'genesis_tree',
    this.context,
    this.elements = const [],
  });

  /// What was thrown.
  final Object exception;

  /// Where [exception] was thrown from, or null when that is not known.
  final StackTrace? stack;

  /// The package that caught the error.
  final String library;

  /// What the tree was doing when it caught the error, such as
  /// `building Counter#4`, or null when there is nothing to say.
  final String? context;

  /// The element the error came from and those above it, nearest first, each
  /// as its short description, such as `Panel#2`. For a render step or a paint
  /// step it is the element of the root of the render tree whose step threw.
  /// Empty when no element is concerned.
  ///
  /// Whoever files the report puts at most twelve in it. This class neither
  /// cuts nor checks the list.
  final List<String> elements;

  /// Adds one property per field, each at [DiagnosticsLevel.error].
  ///
  /// A null [stack] and a null [context] add none. [elements] adds one also
  /// when it is empty: an object with one string per element, named by its
  /// index from 0.
  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    void addString(String name, String value) => properties.add(
      DiagnosticsProperty.string(
        name: name,
        level: DiagnosticsLevel.error,
        value: value,
      ),
    );

    addString('exception', exception.toString());
    if (stack case final stack?) addString('stack', stack.toString());
    addString('library', library);
    if (context case final context?) addString('context', context);
    properties.add(
      DiagnosticsProperty.object(
        name: 'elements',
        level: DiagnosticsLevel.error,
        properties: [
          for (final (index, element) in elements.indexed)
            DiagnosticsProperty.string(
              name: '$index',
              level: DiagnosticsLevel.error,
              value: element,
            ),
        ],
      ),
    );
  }

  /// The report as text: what was thrown, the [context], the [elements] one
  /// to a line, then the [stack]. A part that is null or empty is left out.
  /// The line of the context starts with `while`, once.
  @override
  String toString() {
    final context = this.context ?? '';
    return [
      exception.toString(),
      if (context.startsWith('while '))
        context
      else if (context.isNotEmpty)
        'while $context',
      for (final element in elements)
        if (element.isNotEmpty) 'in $element',
      (stack?.toString() ?? '').trimRight(),
    ].where((part) => part.isNotEmpty).join('\n');
  }
}
