// ignore_for_file: invalid_use_of_protected_member

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart' show takeDown;
import 'src/recording_build_owner.dart';

class _PhaseRecordingComponent extends Component {
  const _PhaseRecordingComponent({super.key});

  @override
  _PhaseRecordingElement createElement() => _PhaseRecordingElement(this);
}

class _PhaseRecordingElement extends Element {
  _PhaseRecordingElement(super.component);

  final List<TreeLifecyclePhase> phases = [];

  @override
  void performRebuild() {
    phases.add(owner!.lifecyclePhaseGuard.phase);
  }
}

class _LifecycleRecord {
  final Map<String, TreeLifecyclePhase> phases = {};
}

class _LifecycleProbeComponent extends StatefulComponent {
  const _LifecycleProbeComponent({required this.owner, required this.record});

  final BuildOwner owner;
  final _LifecycleRecord record;

  @override
  State<_LifecycleProbeComponent> createState() => _LifecycleProbeState();
}

class _LifecycleProbeState extends State<_LifecycleProbeComponent> {
  TreeLifecyclePhase get _phase => component.owner.lifecyclePhaseGuard.phase;

  @override
  void initState() {
    component.record.phases['initState'] = _phase;
  }

  @override
  void didChangeDependencies() {
    component.record.phases['didChangeDependencies'] = _phase;
  }

  @override
  Component build(BuildContext context) {
    component.record.phases['build'] = _phase;
    context.dependOnInheritedValueOfExactType<int>();
    return const _PhaseRecordingComponent();
  }

  @override
  void dispose() {
    component.record.phases['dispose'] = _phase;
  }
}

class _InitMessageComponent extends StatefulComponent {
  const _InitMessageComponent();

  @override
  State<_InitMessageComponent> createState() => _InitMessageState();
}

class _InitMessageState extends State<_InitMessageComponent> {
  @override
  void initState() {
    context.dependOnInheritedValueOfExactType<int>();
  }

  @override
  Component build(BuildContext context) => const _PhaseRecordingComponent();
}

class _DisposeMessageComponent extends StatefulComponent {
  const _DisposeMessageComponent();

  @override
  State<_DisposeMessageComponent> createState() => _DisposeMessageState();
}

class _DisposeMessageState extends State<_DisposeMessageComponent> {
  bool _registerDependency = true;

  @override
  Component build(BuildContext context) => const _PhaseRecordingComponent();

  @override
  void dispose() {
    if (_registerDependency) {
      _registerDependency = false;
      context.dependOnInheritedValueOfExactType<int>();
    }
  }
}

void main() {
  test(
    'TreeLifecyclePhaseGuard exposes all phases and restores nested scopes',
    () {
      var ownerIsBuilding = false;
      final guard = TreeLifecyclePhaseGuard(isBuilding: () => ownerIsBuilding);

      expect(TreeLifecyclePhase.values, [
        TreeLifecyclePhase.notInTreePhase,
        TreeLifecyclePhase.initState,
        TreeLifecyclePhase.didChangeDependencies,
        TreeLifecyclePhase.building,
        TreeLifecyclePhase.dispose,
      ]);
      expect(guard.phase, TreeLifecyclePhase.notInTreePhase);

      for (final explicitPhase in TreeLifecyclePhase.values) {
        guard.runInPhase<void>(explicitPhase, () {
          expect(guard.phase, explicitPhase);
        });
        expect(guard.phase, TreeLifecyclePhase.notInTreePhase);
      }

      ownerIsBuilding = true;
      expect(guard.phase, TreeLifecyclePhase.building);
      guard.runInPhase<void>(TreeLifecyclePhase.initState, () {
        expect(guard.phase, TreeLifecyclePhase.initState);
        guard.runInPhase<void>(TreeLifecyclePhase.didChangeDependencies, () {
          expect(guard.phase, TreeLifecyclePhase.didChangeDependencies);
        });
        expect(guard.phase, TreeLifecyclePhase.initState);
      });
      expect(guard.phase, TreeLifecyclePhase.building);

      expect(
        () => guard.runInPhase<void>(
          TreeLifecyclePhase.dispose,
          () => throw StateError('probe'),
        ),
        throwsStateError,
      );
      expect(guard.phase, TreeLifecyclePhase.building);

      ownerIsBuilding = false;
      expect(guard.phase, TreeLifecyclePhase.notInTreePhase);
    },
  );

  test('BuildOwner composes the existing flush marker as building', () {
    final owner = BuildOwner();
    addTearDown(owner.dispose);
    final element =
        owner.mountRoot(const _PhaseRecordingComponent())
            as _PhaseRecordingElement;

    expect(owner.lifecyclePhaseGuard.phase, TreeLifecyclePhase.notInTreePhase);
    element.markNeedsRebuild();

    expect(owner.flush(), [element]);
    expect(element.phases, [TreeLifecyclePhase.building]);
    expect(owner.lifecyclePhaseGuard.phase, TreeLifecyclePhase.notInTreePhase);
  });

  test('StatefulElement drives each callback through the owner guard', () {
    final owner = BuildOwner();
    final record = _LifecycleRecord();
    final provider =
        owner.mountRoot(
              InheritedComponent<int>(
                value: 7,
                child: _LifecycleProbeComponent(owner: owner, record: record),
              ),
            )
            as InheritedElement<int>;
    final element = provider.childElement as StatefulElement;

    expect(record.phases, {
      'initState': TreeLifecyclePhase.initState,
      'didChangeDependencies': TreeLifecyclePhase.didChangeDependencies,
      'build': TreeLifecyclePhase.building,
    });
    expect(provider.dependents, {element});
    expect(element.dependencies, {provider});
    expect(owner.lifecyclePhaseGuard.phase, TreeLifecyclePhase.notInTreePhase);

    owner.unmountRoot();

    expect(record.phases['dispose'], TreeLifecyclePhase.dispose);
    expect(owner.lifecyclePhaseGuard.phase, TreeLifecyclePhase.notInTreePhase);
  });

  test('the initState dependency assert message is byte-identical, and a '
      'dependency registered from dispose throws in every build mode', () {
    const initStateMessage =
        'dependOnInheritedValueOfExactType<int>() called from initState. '
        'initState never re-runs, so caching the value read here goes stale '
        'when the provider changes. For a one-shot read use '
        'getInheritedValueOfExactType<int>(); to cache and track the value, move '
        'the lookup to didChangeDependencies(), which re-runs on every change.';

    final initOwner = BuildOwner();
    final initElement = const _InitMessageComponent().createElement()
      ..owner = initOwner;
    expect(
      () => initElement.mount(null, null),
      throwsA(
        isA<AssertionError>().having(
          (error) => error.message,
          'message',
          initStateMessage,
        ),
      ),
    );
    takeDown(initElement);
    initOwner.dispose();

    final disposeOwner = RecordingBuildOwner();
    disposeOwner.mountRoot(const _DisposeMessageComponent());
    disposeOwner.unmountRoot();
    expect(
      disposeOwner.takeErrors().single.exception,
      isA<StateError>().having(
        (error) => error.message,
        'message',
        allOf(
          contains('dependOnInheritedValueOfExactType'),
          contains('while a State is being disposed'),
          contains('watch in didChangeDependencies'),
        ),
      ),
    );
    expect(
      disposeOwner.lifecyclePhaseGuard.phase,
      TreeLifecyclePhase.notInTreePhase,
    );
    disposeOwner.unmountRoot();
    expect(disposeOwner.errors, isEmpty);
  });

  group('a context lookup while a State is being disposed', () {
    for (final (name, lookup) in <(String, void Function(BuildContext))>[
      ('read', (context) => context.read<int?>()),
      ('watch', (context) => context.watch<int?>()),
      (
        'getInheritedValueOfExactType',
        (context) => context.getInheritedValueOfExactType<int>(),
      ),
      (
        'dependOnInheritedValueOfExactType',
        (context) => context.dependOnInheritedValueOfExactType<int>(),
      ),
    ]) {
      test('$name throws StateError', () {
        final owner = RecordingBuildOwner();
        owner.mountRoot(
          Provider<int>.value(value: 7, child: _LookupAtDispose(lookup)),
        );

        owner.unmountRoot();
        expect(
          owner.errors.single.exception,
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('while a State is being disposed'),
              contains('watch in didChangeDependencies'),
            ),
          ),
        );
        expect(
          owner.lifecyclePhaseGuard.phase,
          TreeLifecyclePhase.notInTreePhase,
        );
      });
    }

    test('an element that is still in the tree can read while another '
        'State is disposed', () {
      // A dispose that stops a service may be heard, synchronously, by a
      // listener in a State that is still in the tree. That one reads as it
      // always could.
      final owner = BuildOwner();
      late Element sibling;
      int? seen;
      final root =
          owner.mountRoot(
                InheritedComponent<int>(
                  value: 7,
                  child: _Pair(
                    _LookupAtDispose(
                      (_) => seen = sibling.getInheritedValueOfExactType<int>(),
                    ),
                  ),
                ),
              )
              as InheritedElement<int>;
      final pair = root.childElement as MultiChildElement;
      sibling = pair.children[1];

      pair.update(_Pair(null));
      owner.finalizeTree();
      expect(seen, 7);
      owner.dispose();
    });

    test('an element that is still in the tree cannot register a dependency '
        'while another State is disposed', () {
      final owner = RecordingBuildOwner();
      late BuildContext sibling;
      final root =
          owner.mountRoot(
                InheritedComponent<int>(
                  value: 7,
                  child: _Pair(
                    _LookupAtDispose(
                      (_) => sibling.dependOnInheritedValueOfExactType<int>(),
                    ),
                    second: _CaptureContext((context) => sibling = context),
                  ),
                ),
              )
              as InheritedElement<int>;
      final pair = root.childElement as MultiChildElement;
      final dropped = pair.children.first;

      pair.update(
        _Pair(null, second: _CaptureContext((context) => sibling = context)),
      );
      owner.finalizeTree();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(dropped.mounted, isFalse);
      owner.dispose();
      expect(owner.errors, isEmpty);
    });

    test('a raw lookup on an inactive element throws, outside a dispose '
        'too', () {
      final owner = BuildOwner();
      final root =
          owner.mountRoot(
                InheritedComponent<int>(
                  value: 7,
                  child: _Pair(const _PhaseRecordingComponent()),
                ),
              )
              as InheritedElement<int>;
      final pair = root.childElement as MultiChildElement;
      final dropped = pair.children.first;

      pair.update(_Pair(null));
      expect(dropped.mounted, isTrue);
      expect(
        () => dropped.getInheritedValueOfExactType<int>(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('inactive'),
          ),
        ),
      );
      owner.dispose();
    });
  });
}

final class _LookupAtDispose extends StatefulComponent {
  const _LookupAtDispose(this.lookup);
  final void Function(BuildContext context) lookup;

  @override
  State<_LookupAtDispose> createState() => _LookupAtDisposeState();
}

final class _LookupAtDisposeState extends State<_LookupAtDispose> {
  @override
  Component build(BuildContext context) => const _PhaseRecordingComponent();

  @override
  void dispose() => component.lookup(context);
}

final class _Pair extends MultiChildComponent {
  _Pair(Component? first, {Component? second})
    : super(
        children: [
          ?first,
          second ?? const _PhaseRecordingComponent(key: ValueKey('kept')),
        ],
      );
}

final class _CaptureContext extends StatefulComponent {
  const _CaptureContext(this.onContext) : super(key: const ValueKey('kept'));
  final void Function(BuildContext context) onContext;

  @override
  State<_CaptureContext> createState() => _CaptureContextState();
}

final class _CaptureContextState extends State<_CaptureContext> {
  @override
  Component build(BuildContext context) {
    component.onContext(context);
    return const _PhaseRecordingComponent();
  }
}
