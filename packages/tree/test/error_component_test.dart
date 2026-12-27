import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

void main() {
  final details = TreeErrorDetails(
    exception: StateError('broken'),
    context: 'building Counter#4',
    elements: const ['Counter#4', 'Panel#2'],
  );

  test('has no child', () {
    final owner = BuildOwner();
    final element = owner.mountRoot(ErrorComponent(details));
    addTearDown(owner.dispose);

    expect(element.component, isA<ErrorComponent>());
    expect(element.debugDescribeChildren(), isEmpty);
  });

  test('describes itself, then its details', () {
    DiagnosticsBuilder described(Diagnosticable of) {
      final builder = DiagnosticsBuilder();
      of.debugFillProperties(builder);
      return builder;
    }

    final properties = described(ErrorComponent(details)).properties;
    expect(properties.first.name, 'componentType');
    expect(properties.skip(1), described(details).properties);
  });

  test('takes a key', () {
    const key = ValueKey('stand-in');
    expect(ErrorComponent(details, key: key).key, key);
  });
}
