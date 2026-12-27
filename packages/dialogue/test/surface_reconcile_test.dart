import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/dialogue_fixture.g.dart';
import 'src/document_surface.dart';

/// v1 surface: a document over a form node + 4 keyed children, mixing node/field, including a
/// nested subtree (n_addr → f_street).
Map<String, Object?> v1() => {
  'version': 'v0.9',
  'updateComponents': {
    'surfaceId': 'main',
    'components': [
      {
        'id': 'root',
        'component': 'document',
        'children': ['form'],
      },
      {
        'id': 'form',
        'component': 'node',
        'name': 'form',
        'children': ['f_name', 'f_email', 'n_addr', 'f_age'],
      },
      {'id': 'f_name', 'component': 'field', 'name': 'Name', 'value': 'Nico'},
      {
        'id': 'f_email',
        'component': 'field',
        'name': 'Email',
        'value': 'a@b.c',
      },
      {
        'id': 'n_addr',
        'component': 'node',
        'name': 'address',
        'children': ['f_street'],
      },
      {
        'id': 'f_street',
        'component': 'field',
        'name': 'Street',
        'value': '1 Main',
      },
      {'id': 'f_age', 'component': 'field', 'name': 'Age', 'value': '40'},
    ],
  },
};

/// v2 re-emission: f_name prop changed; f_age removed; f_phone inserted;
/// n_addr (3→1) and f_email (1→2) reordered; the nested f_street is carried
/// inside the moved n_addr subtree.
Map<String, Object?> v2() => {
  'version': 'v0.9',
  'updateComponents': {
    'surfaceId': 'main',
    'components': [
      {
        'id': 'root',
        'component': 'document',
        'children': ['form'],
      },
      {
        'id': 'form',
        'component': 'node',
        'name': 'form',
        'children': ['f_name', 'n_addr', 'f_email', 'f_phone'],
      },
      {
        'id': 'f_name',
        'component': 'field',
        'name': 'Name',
        'value': 'Nicholas',
      },
      {
        'id': 'n_addr',
        'component': 'node',
        'name': 'address',
        'children': ['f_street'],
      },
      {
        'id': 'f_street',
        'component': 'field',
        'name': 'Street',
        'value': '1 Main',
      },
      {
        'id': 'f_email',
        'component': 'field',
        'name': 'Email',
        'value': 'a@b.c',
      },
      {'id': 'f_phone', 'component': 'field', 'name': 'Phone', 'value': '555'},
    ],
  },
};

/// Counts its disposals into [onDispose].
class _Disposable extends StatefulComponent {
  const _Disposable(this.onDispose, {super.key});

  final void Function() onDispose;

  @override
  State<_Disposable> createState() => _DisposableState();
}

class _DisposableState extends State<_Disposable> {
  @override
  Component build(BuildContext context) => const Field('live', 'live');

  @override
  void dispose() {
    component.onDispose();
    super.dispose();
  }
}

/// Keeps every error the tree reports to it.
class _RecordingBuildOwner extends BuildOwner {
  final errors = <TreeErrorDetails>[];

  @override
  void reportError(TreeErrorDetails details) => errors.add(details);
}

/// Throws from its build.
class _Bomb extends StatelessComponent {
  const _Bomb({super.key});

  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

/// Throws when it mounts, which it does not hold itself.
class _InitBomb extends StatefulComponent {
  const _InitBomb({super.key});

  @override
  State<_InitBomb> createState() => _InitBombState();
}

class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');

  @override
  Component build(BuildContext context) => const Field('never', 'never');
}

/// A root node over [children], each an id and its component.
UpdateComponents _form(Map<String, Map<String, Object?>> children) =>
    parseUpdateComponents({
      'version': 'v0.9',
      'updateComponents': {
        'surfaceId': 'main',
        'components': [
          {
            'id': 'root',
            'component': 'node',
            'name': 'form',
            'children': children.keys.toList(),
          },
          for (final MapEntry(:key, :value) in children.entries)
            {'id': key, ...value},
        ],
      },
    });

void main() {
  test('mount: deserialize -> buildComponentTree -> mountRoot gives the '
      'document of the message, and every component id is a Component key', () {
    final surface = DocumentSurface();
    final root = surface.mount(v1());

    // Names, values, nesting and order.
    expect(
      surface.document.toString(),
      '{"form":{"Name":"Nico","Email":"a@b.c",'
      '"address":{"Street":"1 Main"},"Age":"40"}}',
    );

    expect(root.key, const ValueKey('root'));
    expect(elementById(root, 'root'), same(root));
    for (final (id, name) in [
      ('form', 'form'),
      ('f_name', 'Name'),
      ('f_email', 'Email'),
      ('n_addr', 'address'),
      ('f_street', 'Street'),
      ('f_age', 'Age'),
    ]) {
      final component = elementById(root, id).component;
      expect(component.key, ValueKey(id));
      expect(switch (component) {
        Node(:final name) || Field(:final name) => name,
        _ => null,
      }, name);
    }
  });

  group(
    'reconcile by key (the crux: identity preserved across re-emission)',
    () {
      const kept = ['root', 'form', 'f_name', 'f_email', 'n_addr', 'f_street'];

      test(
        'kept ids = same Element; prop-change = same Element; remove unmounts; '
        'insert is fresh; deep identity in a moved subtree',
        () {
          final surface = DocumentSurface();
          final root = surface.mount(v1());
          final before = {for (final id in kept) id: elementById(root, id)};
          final ageBefore = elementById(root, 'f_age');

          surface.document.clear();
          surface.apply(v2());
          surface.binding.pump();

          // The changed value, the new order, the removed and the inserted id.
          expect(
            surface.document.toString(),
            '{"form":{"Name":"Nicholas","address":{"Street":"1 Main"},'
            '"Email":"a@b.c","Phone":"555"}}',
          );

          // The root survived: stable key "root", canUpdate held.
          expect(surface.surface.rootElement, same(root));

          // Kept ids are the same instances: the one whose prop changed, the
          // reordered ones, and f_street deep inside the moved n_addr.
          for (final MapEntry(key: id, value: element) in before.entries) {
            expect(elementById(root, id), same(element), reason: id);
            expect(element.mounted, isTrue, reason: id);
          }

          // Removed id: old instance unmounted.
          expect(ageBefore.mounted, isFalse);

          // Inserted id: fresh and mounted.
          final phone = elementById(root, 'f_phone');
          expect(phone.mounted, isTrue);
          expect(phone, isNot(same(ageBefore)));
        },
      );

      // Freshly deserialized components are never identical() to the mounted
      // ones, so the wire path does not benefit from the reconcile's skip.
      test('re-applying a structurally-identical v2 still reconciles by key, '
          'yet identity is still preserved', () {
        final surface = DocumentSurface();
        final root = surface.mount(v1());
        surface.apply(v2());
        final before = {
          for (final id in [...kept, 'f_phone']) id: elementById(root, id),
        };
        final nameComponent = before['f_name']!.component;

        surface.apply(v2());

        // The component object IS a new instance: nothing was skipped...
        expect(
          elementById(root, 'f_name').component,
          isNot(same(nameComponent)),
        );
        // ...and every element is the one it was.
        for (final MapEntry(key: id, value: element) in before.entries) {
          expect(elementById(root, id), same(element), reason: id);
          expect(element.mounted, isTrue, reason: id);
        }
      });
    },
  );

  test('an apply whose removed component throws on disposal returns', () {
    final owner = _RecordingBuildOwner();
    final surface = DialogueSurface(
      owner: owner,
      registry: ComponentRegistry(
        catalogName: componentRegistry.catalogName,
        catalogVersion: componentRegistry.catalogVersion,
        entries: {
          ...componentRegistry.entries,
          'live': RegistryEntry(
            container: false,
            knownProps: const {},
            build: (props, children, key) =>
                _Disposable(() => throw StateError('dispose'), key: key),
          ),
        },
      ),
    );
    final root = surface.mount(
      _form({
        'a': {'component': 'live'},
      }),
    );
    final removed = elementById(root, 'a');
    final message = _form({
      'b': {'component': 'field', 'name': 'B', 'value': 'b'},
    });

    surface.apply(message);

    expect(surface.appliedMessage, same(message));
    expect(removed.mounted, isFalse);
    expect(elementById(root, 'b').mounted, isTrue);
    final report = owner.errors.single;
    expect(
      report.exception,
      isA<StateError>().having((e) => e.message, 'message', 'dispose'),
    );
    expect(report.context, 'finalizing the tree');
  });

  test('an apply that throws part way has disposed what it removed', () {
    var disposed = 0;
    final surface = _surfaceWithBomb(
      onDispose: () => disposed++,
      bomb: (key) => _InitBomb(key: key),
    );
    surface.mount(
      _form({
        'a': {'component': 'live'},
      }),
    );
    expect(
      () => surface.apply(
        _form({
          'a': {'component': 'field', 'name': 'A', 'value': 'a'},
          'z': {'component': 'bomb'},
        }),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(disposed, 1);
  });

  test('an apply with a component whose build throws returns, is reported and '
      'shows the rest', () {
    var disposed = 0;
    final owner = _RecordingBuildOwner();
    final surface = _surfaceWithBomb(
      owner: owner,
      onDispose: () => disposed++,
      bomb: (key) => _Bomb(key: key),
    );
    final root = surface.mount(
      _form({
        'a': {'component': 'live'},
      }),
    );
    final message = _form({
      'a': {'component': 'field', 'name': 'A', 'value': 'a'},
      'z': {'component': 'bomb'},
      'b': {'component': 'field', 'name': 'B', 'value': 'b'},
    });

    surface.apply(message);

    expect(surface.appliedMessage, same(message));
    final report = owner.errors.single;
    expect(
      report.exception,
      isA<StateError>().having((e) => e.message, 'message', 'bomb'),
    );
    expect(report.context, startsWith('building _Bomb'));
    expect(disposed, 1);
    expect(elementById(root, 'a').component, isA<Field>());
    expect(elementById(root, 'b').component, isA<Field>());
    final shown = <Component>[];
    elementById(root, 'z').visitChildren((child) => shown.add(child.component));
    expect(shown, [isA<ErrorComponent>()]);
  });
}

/// A surface whose registry also has `live`, which calls [onDispose] when it
/// is disposed, and `bomb`, which [bomb] makes.
DialogueSurface _surfaceWithBomb({
  required void Function() onDispose,
  required Component Function(Key? key) bomb,
  BuildOwner? owner,
}) => DialogueSurface(
  owner: owner,
  registry: ComponentRegistry(
    catalogName: componentRegistry.catalogName,
    catalogVersion: componentRegistry.catalogVersion,
    entries: {
      ...componentRegistry.entries,
      'live': RegistryEntry(
        container: false,
        knownProps: const {},
        build: (props, children, key) => _Disposable(onDispose, key: key),
      ),
      'bomb': RegistryEntry(
        container: false,
        knownProps: const {},
        build: (props, children, key) => bomb(key),
      ),
    },
  ),
);
