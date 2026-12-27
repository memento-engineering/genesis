// What an apply leaves when it moves a keyed child into a part of the tree
// that then fails: the parent the child was taken from has it back, whether a
// component held the error or the apply threw it.
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/dialogue_fixture.g.dart';
import 'src/document_surface.dart';

/// Keeps every error the tree reports to it.
class _RecordingBuildOwner extends BuildOwner {
  final errors = <TreeErrorDetails>[];

  @override
  void reportError(TreeErrorDetails details) => errors.add(details);
}

/// The child that moves. It logs the states it makes and disposes.
class _Kept extends StatefulComponent {
  const _Kept(this.log, {super.key});

  final List<String> log;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  @override
  void initState() {
    super.initState();
    component.log.add('init');
  }

  @override
  Component build(BuildContext context) => const Field('kept', 'kept');

  @override
  void dispose() {
    component.log.add('dispose');
    super.dispose();
  }
}

/// Throws when it mounts, which it does not hold itself.
class _FailsAtMount extends StatefulComponent {
  const _FailsAtMount();

  @override
  State<_FailsAtMount> createState() => _FailsAtMountState();
}

class _FailsAtMountState extends State<_FailsAtMount> {
  @override
  void initState() => throw StateError('mount');

  @override
  Component build(BuildContext context) => const Field('never', 'never');
}

/// Builds to [child], and holds an error from beneath it.
class _Holder extends StatelessComponent {
  const _Holder(this.child, {super.key});

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// Shows its children side by side, and holds no error.
class _Group extends MultiChildComponent {
  const _Group(List<Component> children, {super.key})
    : super(children: children);
}

/// A root node over [children], each an id and its component type.
UpdateComponents _form(Map<String, String> children) => parseUpdateComponents({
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
        {'id': key, 'component': value},
    ],
  },
});

/// The only child of [parent].
Element _onlyChild(Element parent) {
  final children = <Element>[];
  parent.visitChildren(children.add);
  return children.single;
}

void main() {
  late _RecordingBuildOwner owner;
  late List<String> log;
  late DialogueSurface surface;
  late UpdateComponents first;
  late Element oldParent;
  late Element kept;

  RegistryEntry entry(Component Function(Key? key) build) => RegistryEntry(
    container: false,
    knownProps: const {},
    build: (props, children, key) => build(key),
  );

  setUp(() {
    owner = _RecordingBuildOwner();
    addTearDown(owner.dispose);
    log = [];
    final keptKey = GlobalKey();
    Component child() => _Kept(log, key: keptKey);
    // The same instance in every message, so an apply does not build this
    // parent again and it does not ask for its child itself.
    final parent = _Holder(child());
    surface = DialogueSurface(
      owner: owner,
      registry: ComponentRegistry(
        catalogName: componentRegistry.catalogName,
        catalogVersion: componentRegistry.catalogVersion,
        entries: {
          ...componentRegistry.entries,
          'keeper': entry((key) => _Holder(parent, key: key)),
          'heldTaker': entry(
            (key) =>
                _Holder(_Group([child(), const _FailsAtMount()]), key: key),
          ),
          'bareTaker': entry(
            (key) => _Group([child(), const _FailsAtMount()], key: key),
          ),
        },
      ),
    );
    first = _form({'keeper': 'keeper'});
    oldParent = _onlyChild(elementById(surface.mount(first), 'keeper'));
    kept = _onlyChild(oldParent);
    expect(log, ['init']);
  });

  void expectChildIsBack() {
    expect(
      _onlyChild(elementById(surface.rootElement!, 'keeper')),
      same(oldParent),
    );
    // The same element, and no state was made or disposed.
    expect(_onlyChild(oldParent), same(kept));
    expect(kept.mounted, isTrue);
    expect(log, ['init']);
    expect(owner.needsFlush, isFalse);
  }

  final itsError = isA<StateError>().having(
    (error) => error.message,
    'message',
    'mount',
  );

  test('an apply returns when a component above the failure holds it, and the '
      'old parent has its keyed child back', () {
    final message = _form({'keeper': 'keeper', 'taker': 'heldTaker'});

    surface.apply(message);

    expect(surface.appliedMessage, same(message));
    expect(owner.errors.single.exception, itsError);
    final taker = elementById(surface.rootElement!, 'taker');
    expect(_onlyChild(taker).component, isA<ErrorComponent>());
    expectChildIsBack();
  });

  test('an apply throws when no component holds the failure, and the old '
      'parent has its keyed child back', () {
    final message = _form({'keeper': 'keeper', 'taker': 'bareTaker'});

    expect(() => surface.apply(message), throwsA(itsError));

    expect(surface.appliedMessage, same(first));
    expect(owner.errors, isEmpty);
    expectChildIsBack();
  });
}
