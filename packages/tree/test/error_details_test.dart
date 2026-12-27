import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

void main() {
  List<DiagnosticsProperty> propertiesOf(TreeErrorDetails details) {
    final builder = DiagnosticsBuilder();
    details.debugFillProperties(builder);
    return builder.properties;
  }

  DiagnosticsProperty string(String name, String value) =>
      DiagnosticsProperty.string(
        name: name,
        level: DiagnosticsLevel.error,
        value: value,
      );

  group('with every field given', () {
    final details = TreeErrorDetails(
      exception: StateError('broken'),
      stack: StackTrace.fromString('#0 somewhere\n#1 above\n'),
      library: 'genesis_other',
      context: 'building Counter',
      elements: const ['Counter#4', 'Panel#2'],
    );

    test('describes one property per field, each at the error level', () {
      expect(propertiesOf(details), [
        string('exception', 'Bad state: broken'),
        string('stack', '#0 somewhere\n#1 above\n'),
        string('library', 'genesis_other'),
        string('context', 'building Counter'),
        DiagnosticsProperty.object(
          name: 'elements',
          level: DiagnosticsLevel.error,
          properties: [string('0', 'Counter#4'), string('1', 'Panel#2')],
        ),
      ]);
    });

    test('writes the exception, the context, the elements and the stack, in '
        'that order', () {
      expect(
        details.toString(),
        'Bad state: broken\n'
        'while building Counter\n'
        'in Counter#4\n'
        'in Panel#2\n'
        '#0 somewhere\n'
        '#1 above',
      );
    });
  });

  group('with only the exception given', () {
    const details = TreeErrorDetails(exception: 'broken');

    test('describes the exception, the library and the elements', () {
      expect(propertiesOf(details), [
        string('exception', 'broken'),
        string('library', 'genesis_tree'),
        const DiagnosticsProperty.object(
          name: 'elements',
          level: DiagnosticsLevel.error,
          properties: [],
        ),
      ]);
    });

    test('writes the exception alone', () {
      expect(details.toString(), 'broken');
    });
  });

  test('writes the word while once when the context starts with it', () {
    const details = TreeErrorDetails(
      exception: 'broken',
      context: 'while rebuilding dirty elements',
    );
    expect(details.toString(), 'broken\nwhile rebuilding dirty elements');
  });

  test('leaves an empty part out of the text', () {
    const details = TreeErrorDetails(
      exception: 'broken',
      stack: StackTrace.empty,
      context: '',
      elements: ['', 'Panel#2'],
    );
    expect(details.toString(), 'broken\nin Panel#2');
  });
}
