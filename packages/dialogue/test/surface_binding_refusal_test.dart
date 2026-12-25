// Guards a surface whose mount the binding refuses: it must be left as it
// was before the call, with nothing mounted and nothing to apply to.
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_perception/genesis_perception.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:test/test.dart';

import 'src/dialogue_fixture.g.dart';

UpdateComponents _form(String surfaceId, String name) => UpdateComponents(
  surfaceId: surfaceId,
  components: [
    const ComponentInstance(
      id: 'root',
      type: 'node',
      props: {'name': 'form'},
      childIds: ['f_name'],
    ),
    ComponentInstance(
      id: 'f_name',
      type: 'field',
      props: {'name': 'Name', 'value': name},
    ),
  ],
);

void main() {
  test('a surface refused because another root is attached stays unmounted '
      'and cannot apply', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    final attached = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    )..mount(_form('a', 'from a'));
    final refused = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    );

    expect(() => refused.mount(_form('b', 'from b')), throwsStateError);

    expect(refused.rootElement, isNull);
    expect(refused.surfaceId, isNull);
    expect(refused.appliedMessage, isNull);
    expect(() => refused.apply(_form('b', 'from b')), throwsStateError);
    late Element field;
    attached.rootElement!.visitChildren((child) => field = child);
    expect((field.component as Field).value, 'from a');
  });
}
