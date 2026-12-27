// The four pre-existing tree guards this file covers throw in RELEASE builds,
// not only under assertions. The mid-flush dirty-ancestry order guard is
// deliberately assertion-only. The three refusals that a notifier with
// LocatorMixin meets (`read` inside `update`, a kept `watch`, and `read` inside
// `dispose`) are covered too. This file is therefore run both ways:
//   dart test test/release_invariants_test.dart   (assertions ON)
//   dart run  test/release_invariants_test.dart   (assertions OFF)
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

bool get _assertionsEnabled {
  var enabled = false;
  assert(enabled = true);
  return enabled;
}

class _SiblingDirtyComponent extends Component {
  const _SiblingDirtyComponent();

  @override
  _SiblingDirtyElement createElement() => _SiblingDirtyElement(this);
}

class _SiblingDirtyElement extends Element {
  _SiblingDirtyElement(super.component);

  Element? dirtyTarget;
  int buildCount = 0;

  @override
  void performRebuild() {
    buildCount++;
    dirtyTarget?.markNeedsRebuild();
  }
}

/// A stateful component whose build calls setState — the pathological case that
/// drained forever in release.
class _SetStateDuringBuild extends StatefulComponent {
  const _SetStateDuringBuild();

  @override
  State<_SetStateDuringBuild> createState() => _SetStateDuringBuildState();
}

class _SetStateDuringBuildState extends State<_SetStateDuringBuild> {
  int _count = 0;

  @override
  Component build(BuildContext context) {
    setState(() => _count++);
    return Leaf('count-$_count');
  }
}

/// A leaf that records its own unmount into [log] — the lifecycle probe that
/// proves the duplicate-key guard runs before any mutation.
class _Probe extends Component {
  _Probe(this.tag, this.log, {super.key});

  final String tag;
  final List<String> log;

  @override
  _ProbeElement createElement() => _ProbeElement(this);
}

class _ProbeElement extends Element {
  _ProbeElement(_Probe super.component);

  @override
  void unmount() {
    log.add((component as _Probe).tag);
    super.unmount();
  }

  List<String> get log => (component as _Probe).log;
}

class _RetainedContext {
  BuildContext? value;
}

class _RetainedContextComponent extends StatefulComponent {
  const _RetainedContextComponent(this.retainedContext);

  final _RetainedContext retainedContext;

  @override
  State<_RetainedContextComponent> createState() => _RetainedContextState();
}

class _RetainedContextState extends State<_RetainedContextComponent> {
  @override
  Component build(BuildContext context) {
    component.retainedContext.value = context;
    return const Leaf('retained-context-child');
  }
}

void main() {
  test('setState during build is a StateError that the element holds, and the '
      'drain terminates', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    final root = owner.mountRoot(const _SetStateDuringBuild());

    expect(owner.flush(), [same(root)]);
    expect(
      owner.takeErrors().single.exception,
      isA<StateError>().having(
        (e) => e.message,
        'message',
        allOf(
          contains('element ${root.elementId}'),
          contains('setState during build'),
        ),
      ),
    );
    expect((root as BuildableElement).child!.component, isA<ErrorComponent>());
    expect(owner.flush(), isEmpty);
    expect(owner.errors, isEmpty);
  });

  test('sibling dirty during build is rejected only under assertions', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    final root =
        owner.mountRoot(
              const Node(
                'root',
                children: [_SiblingDirtyComponent(), _SiblingDirtyComponent()],
              ),
            )
            as NodeElement;
    final source = root.children[0] as _SiblingDirtyElement;
    final target = root.children[1] as _SiblingDirtyElement;
    source.dirtyTarget = target;
    source.markNeedsRebuild();

    if (_assertionsEnabled) {
      owner.flush();
      expect(
        owner.takeErrors().single.exception,
        isA<AssertionError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('element ${target.elementId}'),
            contains('element ${source.elementId}'),
            contains('descendant'),
          ),
        ),
      );
      expect(target.buildCount, 0);
    } else {
      expect(owner.flush(), orderedEquals([source, target]));
      expect(owner.errors, isEmpty);
      expect(target.buildCount, 1);
    }
  });

  test('duplicate sibling keys throw before any old element is unmounted', () {
    final owner = BuildOwner();
    addTearDown(owner.dispose);
    final log = <String>[];
    final root =
        owner.mountRoot(
              Node(
                'parent',
                children: [
                  _Probe('a', log, key: const ValueKey('k1')),
                  _Probe('b', log, key: const ValueKey('k2')),
                ],
              ),
            )
            as NodeElement;
    final before = List<Element>.of(root.children);

    expect(
      () => root.update(
        Node(
          'parent',
          children: [
            _Probe('a', log, key: const ValueKey('dup')),
            _Probe('b', log, key: const ValueKey('dup')),
          ],
        ),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('Duplicate child key'), contains('dup')),
        ),
      ),
    );

    expect(log, isEmpty, reason: 'no old element may be unmounted');
    expect(before.every((b) => b.mounted), isTrue);
    expect(root.children, orderedEquals(before));
  });

  test('Element.update with an incompatible component throws StateError', () {
    final owner = BuildOwner();
    addTearDown(owner.dispose);
    final root = owner.mountRoot(const Leaf('a', key: ValueKey('a')));

    expect(
      () => root.update(const Leaf('a', key: ValueKey('b'))),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('canUpdate'),
        ),
      ),
    );
  });

  test(
    'retained BuildContext rejects dependency registration outside every tree phase',
    () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final retainedContext = _RetainedContext();
      final provider =
          owner.mountRoot(
                InheritedComponent<int>(
                  value: 7,
                  child: _RetainedContextComponent(retainedContext),
                ),
              )
              as InheritedElement<int>;
      final element = provider.childElement as StatefulElement;

      expect(provider.dependents, isEmpty);
      expect(element.dependencies, isEmpty);
      expect(
        () => retainedContext.value!.dependOnInheritedValueOfExactType<int>(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'dependOnInheritedValueOfExactType<int>() called outside a tree '
                'lifecycle phase (TreeLifecyclePhase.notInTreePhase). '
                'Register inherited dependencies from '
                'didChangeDependencies() or build().',
          ),
        ),
      );
      expect(provider.dependents, isEmpty);
      expect(element.dependencies, isEmpty);
    },
  );

  // The one report that [owner] was given is of the key called [name].
  void expectDuplicate(RecordingBuildOwner owner, String name) {
    expect(
      owner.takeErrors().single.exception,
      isA<StateError>().having(
        (error) => error.message,
        'message',
        allOf(contains('Duplicate GlobalKey'), contains("'$name'")),
      ),
    );
    owner.flush();
    expect(owner.errors, isEmpty);
  }

  test('one GlobalKey at two places throws StateError naming the key when no '
      'element above holds it', () {
    const key = GlobalValueKey('twice');
    final owner = BuildOwner();
    expect(
      () => owner.mountRoot(
        const Node(
          'root',
          children: [
            Node('left', children: [Leaf('a', key: key)]),
            Node('right', children: [Leaf('b', key: key)]),
          ],
        ),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('Duplicate GlobalKey'), contains("'twice'")),
        ),
      ),
    );
  });

  test('a GlobalKey taken from a place that still declares it is reported '
      'when the tree is finalized', () {
    const key = GlobalValueKey('held');
    const kept = Node('kept', children: [Leaf('a', key: key)]);
    final owner = RecordingBuildOwner();
    final root =
        owner.mountRoot(const Node('root', children: [kept, Node('other')]))
            as NodeElement;

    // `kept` is the same instance, so it is not rebuilt and still declares
    // the key that `other` now takes.
    root.update(
      const Node(
        'root',
        children: [
          kept,
          Node('other', children: [Leaf('b', key: key)]),
        ],
      ),
    );
    owner.finalizeTree();
    expectDuplicate(owner, 'held');
  });

  test('one GlobalKey placed by a second parent in a flush is reported', () {
    const key = GlobalValueKey('second');
    late HostState host;
    Component tree(List<Component> right) => Node(
      'root',
      children: [
        const Node('left', children: [Leaf('a', key: key)]),
        Node('right', children: right),
      ],
    );
    final owner = RecordingBuildOwner()
      ..mountRoot(Host(tree(const []), (state) => host = state));

    host.show(tree(const [Leaf('a', key: key)]));
    owner.flush();
    expectDuplicate(owner, 'second');
  });

  // A provider above, so that a lookup that was allowed would find a value.
  for (final (name, lookup) in <(String, void Function(BuildContext))>[
    (
      'getInheritedValueOfExactType',
      (context) => context.getInheritedValueOfExactType<int>(),
    ),
    (
      'dependOnInheritedValueOfExactType',
      (context) => context.dependOnInheritedValueOfExactType<int>(),
    ),
    ('read', (context) => context.read<int>()),
    ('watch', (context) => context.watch<int>()),
  ]) {
    test('context.$name in State.dispose throws StateError', () {
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        InheritedComponent<int>(
          value: 7,
          child: Provider<int>.value(value: 7, child: _LookupAtDispose(lookup)),
        ),
      );
      owner.unmountRoot();
      expect(
        owner.errors.single.exception,
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('while a State is being disposed'),
        ),
      );
    });
  }

  // A provider above, so that a lookup that was allowed would find a value.
  BuildOwner mountBelowSeven(_Locating notifier) => BuildOwner()
    ..mountRoot(
      Provider<int>.value(
        value: 7,
        child: StateNotifierProvider<_Locating, String>(
          create: (_) => notifier,
          child: const Leaf('x'),
        ),
      ),
    );

  test('read inside update of a LocatorMixin throws StateError', () {
    Object? error;
    final notifier = _Locating(
      onUpdate: (notifier, _) => error = _errorOf(notifier.find<int>),
    );
    addTearDown(mountBelowSeven(notifier).dispose);
    expect(error, isA<StateError>());
    expect(notifier.find<int>(), 7);
  });

  test('a watch kept from update of a LocatorMixin throws StateError', () {
    late Locator kept;
    int? watched;
    final notifier = _Locating(
      onUpdate: (_, watch) {
        kept = watch;
        watched = watch<int>();
      },
    );
    addTearDown(mountBelowSeven(notifier).dispose);
    expect(watched, 7);
    expect(() => kept<int>(), throwsStateError);
  });

  test('read inside dispose of a LocatorMixin throws StateError', () {
    Object? error;
    final notifier = _Locating(
      onDispose: (notifier) => error = _errorOf(notifier.find<int>),
    );
    final owner = mountBelowSeven(notifier);
    addTearDown(owner.dispose);
    expect(notifier.find<int>(), 7);

    owner.unmountRoot();
    expect(error, isA<StateError>());
  });
}

/// What [callback] throws, or null.
Object? _errorOf(void Function() callback) {
  try {
    callback();
  } catch (error) {
    return error;
  }
  return null;
}

/// A notifier that takes its dependencies from the tree. [onDispose] runs
/// before the notifier is marked as disposed.
class _Locating extends StateNotifier<String> with LocatorMixin {
  _Locating({this.onUpdate, this.onDispose}) : super('');

  final void Function(_Locating notifier, Locator watch)? onUpdate;
  final void Function(_Locating notifier)? onDispose;

  T find<T>() => read<T>();

  @override
  void update(Locator watch) => onUpdate?.call(this, watch);

  @override
  void dispose() {
    onDispose?.call(this);
    super.dispose();
  }
}

class _LookupAtDispose extends StatefulComponent {
  const _LookupAtDispose(this.lookup);

  final void Function(BuildContext context) lookup;

  @override
  State<_LookupAtDispose> createState() => _LookupAtDisposeState();
}

class _LookupAtDisposeState extends State<_LookupAtDispose> {
  @override
  Component build(BuildContext context) => const Leaf('x');

  @override
  void dispose() => component.lookup(context);
}
