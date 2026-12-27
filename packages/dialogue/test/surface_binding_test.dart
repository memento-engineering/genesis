// A surface that is given a TreeBinding mounts its tree through it, so the
// binding's frames reach the tree.
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/dialogue_fixture.g.dart';
import 'src/document_surface.dart';

UpdateComponents _form(String name) => UpdateComponents(
  surfaceId: 'main',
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

/// Counts the flushes its binding's frames run.
class _CountingOwner extends BuildOwner {
  int flushes = 0;

  @override
  List<Element> flush() {
    flushes++;
    return super.flush();
  }
}

void main() {
  test('a surface with a binding mounts through it, on its owner', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    final surface = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    );

    expect(identical(surface.owner, binding.owner), isTrue);
    final root = surface.mount(_form('Nico'));

    expect(identical(root, binding.rootElement), isTrue);
    expect(identical(surface.rootElement, root), isTrue);
    expect((root.component as Node).name, 'form');
    expect(TreeBinding.maybeOf(root.context), same(binding));
  });

  test('the first frame has run when mount returns', () {
    final owner = _CountingOwner();
    final binding = TreeBinding(owner: owner);
    addTearDown(binding.dispose);
    final surface = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    );

    surface.mount(_form('Nico'));

    expect(owner.flushes, 1);
  });

  test('apply reconciles by key under a binding and keeps the root', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    final surface = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    );
    final root = surface.mount(_form('Nico'));

    surface.apply(_form('Ada'));

    expect(identical(surface.rootElement, root), isTrue);
    expect(identical(binding.rootElement, root), isTrue);
    final field = elementById(root, 'f_name');
    expect((field.component as Field).value, 'Ada');
  });

  test('a second mount is refused, as without a binding', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    final surface = DialogueSurface(
      registry: componentRegistry,
      binding: binding,
    )..mount(_form('Nico'));

    expect(() => surface.mount(_form('Ada')), throwsStateError);
  });

  test('an owner that is not the binding\'s is refused', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);

    expect(
      () => DialogueSurface(
        registry: componentRegistry,
        owner: BuildOwner(),
        binding: binding,
      ),
      throwsArgumentError,
    );
    // The binding's own owner is accepted.
    DialogueSurface(
      registry: componentRegistry,
      owner: binding.owner,
      binding: binding,
    );
  });

  test('without a binding the tree is mounted on the bare owner', () {
    final surface = DialogueSurface(registry: componentRegistry);
    final root = surface.mount(_form('Nico'));
    addTearDown(surface.owner.dispose);

    expect(surface.binding, isNull);
    expect(TreeBinding.maybeOf(root.context), isNull);
  });
}
