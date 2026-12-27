// Mounted-element lifecycle coverage for the tree spine.
import 'package:test/test.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'src/recording_build_owner.dart';

class _S extends Component {
  const _S({this.tag = '', super.key});
  final String tag;
  @override
  _B createElement() => _B(this);
}

class _B extends Element {
  _B(super.component);
  final calls = <String>[];
  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    calls.add('mount');
  }

  @override
  void update(Component newComponent) {
    super.update(newComponent);
    calls.add('update');
  }

  @override
  void unmount() {
    calls.add('unmount');
    super.unmount();
  }
}

void main() {
  group('Element lifecycle', () {
    test('mount: sets mounted=true, elementId non-empty', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S()) as _B;
      expect(element.mounted, isTrue);
      expect(element.elementId, isNotEmpty);
      expect(element.calls, equals(['mount']));
    });

    test('mount: elementId is stable after update', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S()) as _B;
      final id = element.elementId;
      element.update(_S(tag: 'x'));
      expect(element.elementId, equals(id));
    });

    test('mount: throws AssertionError on double-mount', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S()) as _B;
      expect(() => element.mount(null, null), throwsA(isA<AssertionError>()));
    });

    test('mount: throws AssertionError when no owner is available', () {
      final element = _B(_S());
      expect(() => element.mount(null, null), throwsA(isA<AssertionError>()));
    });

    test('unmount: sets mounted=false', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S()) as _B;
      owner.unmountRoot();
      expect(element.mounted, isFalse);
      expect(element.calls, equals(['mount', 'unmount']));
    });

    test('unmount: throws AssertionError if already unmounted', () {
      final element = _B(_S());
      expect(() => element.unmount(), throwsA(isA<AssertionError>()));
    });

    test('update: replaces config, records call', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S(tag: 'a')) as _B;
      element.update(_S(tag: 'b'));
      expect((element.component as _S).tag, equals('b'));
      expect(element.calls, equals(['mount', 'update']));
    });

    test('update: throws AssertionError if unmounted', () {
      final element = _B(_S());
      expect(() => element.update(_S()), throwsA(isA<AssertionError>()));
    });

    test('update: throws StateError when canUpdate=false (key mismatch)', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final element = owner.mountRoot(_S(key: ValueKey('a'))) as _B;
      expect(
        () => element.update(_S(key: ValueKey('b'))),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('elementId: owner-scoped issuance', () {
    test(
      'root gets id 0, child mounted via mount() inherits owner and gets id 1',
      () {
        final owner = BuildOwner();
        addTearDown(owner.dispose);
        final root = owner.mountRoot(_S()) as _B;
        final child = _B(_S())..mount(root, 0);
        expect(root.elementId, equals('0'));
        expect(child.elementId, equals('1'));
      },
    );

    test('two owners issue independent id sequences (both roots get id 0)', () {
      final owner1 = BuildOwner();
      final owner2 = BuildOwner();
      addTearDown(owner1.dispose);
      addTearDown(owner2.dispose);
      final branch1 = owner1.mountRoot(_S()) as _B;
      final branch2 = owner2.mountRoot(_S()) as _B;
      expect(branch1.elementId, equals('0'));
      expect(branch2.elementId, equals('0'));
    });
  });

  group('updateChild (single-child reconciliation)', () {
    late BuildOwner testOwner;
    late _B root;
    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
    });
    tearDown(() => testOwner.dispose());

    test('null component: unmounts child and returns null', () {
      final child = _B(_S())..mount(root, 0);
      expect(root.updateChild(child, null, 0), isNull);
      // The dropped element stays mounted, inactive, until the tree is finalized.
      testOwner.finalizeTree();
      expect(child.mounted, isFalse);
      expect(child.calls, containsAllInOrder(['mount', 'unmount']));
    });

    test('null child: mounts fresh element', () {
      final result = root.updateChild(null, _S(tag: 'new'), 0);
      expect(result, isNotNull);
      expect(result!.mounted, isTrue);
    });

    test(
      'canUpdate=true: updates in place, same object, elementId preserved',
      () {
        final child = _B(_S(tag: 'a'))..mount(root, 0);
        final oldId = child.elementId;
        final result = root.updateChild(child, _S(tag: 'b'), 0);
        expect(result, same(child));
        expect(result!.elementId, equals(oldId));
        expect(child.calls, equals(['mount', 'update']));
      },
    );

    test('canUpdate=false (key mismatch): unmounts old, mounts new', () {
      final child = _S(key: ValueKey('x')).createElement()..mount(root, 0);
      final result = root.updateChild(child, _S(key: ValueKey('y')), 0);
      expect(result, isNot(same(child)));
      // The dropped element stays mounted, inactive, until the tree is finalized.
      testOwner.finalizeTree();
      expect(child.mounted, isFalse);
      expect(result!.mounted, isTrue);
    });
  });

  group('updateChildren (multi-child keyed reconciliation)', () {
    late BuildOwner testOwner;
    late _B root;
    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
    });
    tearDown(() => testOwner.dispose());

    List<_B> mountAll(List<Component> seeds) {
      return seeds.indexed
          .map((r) => seeds[r.$1].createElement() as _B..mount(root, r.$1))
          .toList();
    }

    test('keyed reorder preserves element identity (fork #2)', () {
      final elements = mountAll([
        _S(tag: 'a', key: ValueKey('k-a')),
        _S(tag: 'b', key: ValueKey('k-b')),
        _S(tag: 'c', key: ValueKey('k-c')),
      ]);
      final ids = elements.map((b) => b.elementId).toList();

      final result = root.updateChildren(elements, [
        _S(tag: 'c2', key: ValueKey('k-c')),
        _S(tag: 'a2', key: ValueKey('k-a')),
        _S(tag: 'b2', key: ValueKey('k-b')),
      ]);

      expect(result[0].elementId, equals(ids[2])); // c reused
      expect(result[1].elementId, equals(ids[0])); // a reused
      expect(result[2].elementId, equals(ids[1])); // b reused
      expect(result.every((b) => b.mounted), isTrue);
    });

    test('unmatched key: old unmounted, new element mounted', () {
      final elements = mountAll([
        _S(key: ValueKey('k-a')),
        _S(key: ValueKey('k-b')),
      ]);
      final result = root.updateChildren(elements, [
        _S(key: ValueKey('k-a')),
        _S(key: ValueKey('k-c')),
      ]);

      expect(result[0], same(elements[0]));
      expect(result[1], isNot(same(elements[1])));
      // The dropped element stays mounted, inactive, until the tree is finalized.
      testOwner.finalizeTree();
      expect(elements[1].mounted, isFalse);
      expect(result[1].mounted, isTrue);
    });

    test('shorter new list: extra old elements are unmounted', () {
      final elements = mountAll([
        _S(key: ValueKey('k-a')),
        _S(key: ValueKey('k-b')),
      ]);
      final result = root.updateChildren(elements, [_S(key: ValueKey('k-a'))]);

      expect(result.length, equals(1));
      expect(result[0], same(elements[0]));
      // The dropped element stays mounted, inactive, until the tree is finalized.
      testOwner.finalizeTree();
      expect(elements[1].mounted, isFalse);
    });

    test('longer new list: extra seeds are mounted fresh', () {
      final elements = mountAll([_S(key: ValueKey('k-a'))]);
      final result = root.updateChildren(elements, [
        _S(key: ValueKey('k-a')),
        _S(key: ValueKey('k-b')),
      ]);

      expect(result.length, equals(2));
      expect(result[0], same(elements[0]));
      expect(result[1].mounted, isTrue);
    });

    test('unkeyed: elements updated positionally when types match', () {
      final elements = mountAll([_S(tag: 'a'), _S(tag: 'b')]);
      final ids = elements.map((b) => b.elementId).toList();

      final result = root.updateChildren(elements, [
        _S(tag: 'a2'),
        _S(tag: 'b2'),
      ]);

      expect(result[0].elementId, equals(ids[0]));
      expect(result[1].elementId, equals(ids[1]));
    });
  });

  group('the inactive interval', () {
    late RecordingBuildOwner owner;
    late List<String> log;
    late _SwitchState switcher;

    Element mount(Component child) =>
        owner.mountRoot(_Switch(child, (state) => switcher = state));

    // The element of the child a _Switch shows: _Switch builds a _Reconciled,
    // which holds the child.
    Element shown(Element root) {
      late Element found;
      (root as StatefulElement).child!.visitChildren((e) => found = e);
      return found;
    }

    setUp(() {
      owner = RecordingBuildOwner();
      log = [];
    });
    tearDown(() => owner.dispose());

    test('a dropped element is disposed when the flush ends, not during the '
        'reconcile that dropped it', () {
      final root = mount(_Logged('a', log)) as StatefulElement;
      final dropped = shown(root);
      String? stateAtReconcile;
      switcher.afterBuild = () {
        stateAtReconcile =
            'mounted=${dropped.mounted} active=${dropped.active} '
            'disposed=${log.contains('dispose a')}';
      };

      switcher.show(null);
      owner.flush();

      expect(stateAtReconcile, 'mounted=true active=false disposed=false');
      expect(log, ['deactivate a', 'dispose a']);
      expect(dropped.mounted, isFalse);
      expect(dropped.active, isFalse);
    });

    test('in a dropped subtree each child state is disposed before its '
        'parent state, and deactivated after it', () {
      mount(
        _Logged('a', log, child: _Logged('b', log, child: _Logged('c', log))),
      );

      switcher.show(null);
      owner.flush();

      expect(log, [
        'deactivate a',
        'deactivate b',
        'deactivate c',
        'dispose c',
        'dispose b',
        'dispose a',
      ]);
    });

    test('a direct update outside a flush that drops a child announces a '
        'flush, and finalizeTree unmounts the child', () {
      final root = mount(_Logged('a', log)) as StatefulElement;
      final dropped = shown(root);
      var announced = 0;
      owner.onNeedsFlush = () => announced++;

      // ignore: invalid_use_of_protected_member
      (root.state as _SwitchState)._child = null;
      root.update(root.component);

      expect(announced, 1);
      expect(dropped.mounted, isTrue);
      expect(dropped.active, isFalse);
      expect(log, ['deactivate a']);

      owner.finalizeTree();
      expect(dropped.mounted, isFalse);
      expect(log, ['deactivate a', 'dispose a']);
    });

    test(
      'a flush with nothing dirty unmounts what a direct update dropped',
      () {
        final root = mount(_Logged('a', log)) as StatefulElement;
        final dropped = shown(root);
        // ignore: invalid_use_of_protected_member
        (root.state as _SwitchState)._child = null;
        root.update(root.component);

        expect(owner.flush(), isEmpty);
        expect(dropped.mounted, isFalse);
      },
    );

    test('unmountRoot returns with nothing mounted and nothing inactive', () {
      final root = mount(_Logged('a', log, child: _Logged('b', log)));
      final all = <Element>[];
      void walk(Element e) {
        all.add(e);
        e.visitChildren(walk);
      }

      walk(root);
      expect(all.length, greaterThan(3));

      owner.unmountRoot();

      expect(all.where((e) => e.mounted), isEmpty);
      expect(all.where((e) => e.active), isEmpty);
      expect(log, ['deactivate a', 'deactivate b', 'dispose b', 'dispose a']);
      // Nothing is left for a later finalize.
      log.clear();
      owner.finalizeTree();
      expect(log, isEmpty);
    });

    test('a dispose that marks an element above it dirty is accepted, and '
        'that element builds in the next flush', () {
      late _SwitchState above;
      final root = owner.mountRoot(
        _Switch(const _S(), (state) => above = state),
      );
      var builds = 0;
      above.afterBuild = () => builds++;
      above.show(_OnDispose(() => above.show(const _S(tag: 'after'))));
      owner.flush();
      expect(builds, 1);

      var announced = 0;
      owner.onNeedsFlush = () => announced++;
      above.show(null);
      owner.flush();

      // The dispose ran after the build pass and marked `above` again.
      expect(builds, 2);
      expect(announced, 2, reason: 'once for show(null), once for the dispose');
      expect(root.dirty, isTrue);

      owner.flush();
      expect(builds, 3);
      expect((shown(root).component as _S).tag, 'after');
    });

    test('while an element is inactive its context is mounted and throws on '
        'every other member', () {
      final root = mount(_Logged('a', log)) as StatefulElement;
      final context = shown(root).context;
      Object? atReconcile;
      bool? mountedAtReconcile;
      switcher.afterBuild = () {
        mountedAtReconcile = context.mounted;
        try {
          context.read<int?>();
        } catch (error) {
          atReconcile = error;
        }
      };

      switcher.show(null);
      owner.flush();

      expect(mountedAtReconcile, isTrue);
      expect(
        atReconcile,
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('while its element is inactive'),
        ),
      );
      expect(context.mounted, isFalse);
      expect(() => context.elementId, throwsStateError);
    });

    test('a mark on an inactive element builds nothing and announces '
        'nothing', () {
      final root = mount(_Logged('a', log)) as StatefulElement;
      final dropped = shown(root);
      var announced = 0;
      switcher.afterBuild = () {
        owner.onNeedsFlush = () => announced++;
        dropped.markNeedsRebuild();
      };

      switcher.show(null);
      final rebuilt = owner.flush();

      expect(rebuilt, isNot(contains(dropped)));
      expect(announced, 0);
      expect(log, ['deactivate a', 'dispose a']);
    });

    test('every unmount that is owed runs when one dispose throws, and its '
        'error is reported', () {
      mount(
        _Logged(
          'a',
          log,
          child: _Logged(
            'b',
            log,
            throwOnDispose: true,
            child: _Logged('c', log),
          ),
        ),
      );

      switcher.show(null);
      owner.flush();
      expect(
        owner.takeErrors().single.exception,
        isA<StateError>().having((e) => e.message, 'm', 'dispose b'),
      );
      expect(log, [
        'deactivate a',
        'deactivate b',
        'deactivate c',
        'dispose c',
        'dispose b',
        'dispose a',
      ]);
    });
  });
}

/// Builds the child it was last told to show, or a bare leaf for null.
class _Switch extends StatefulComponent {
  const _Switch(this.child, this.onCreate);
  final Component? child;
  final void Function(_SwitchState state) onCreate;

  @override
  State<_Switch> createState() {
    final state = _SwitchState();
    onCreate(state);
    return state;
  }
}

class _SwitchState extends State<_Switch> {
  Component? _child;
  void Function()? afterBuild;

  void show(Component? child) => setState(() => _child = child);

  @override
  void initState() => _child = component.child;

  @override
  Component build(BuildContext context) => _Reconciled(
    _child ?? const _S(tag: 'empty', key: ValueKey('empty')),
    () => afterBuild?.call(),
  );
}

/// Reconciles [child], then calls [after] while the flush is still running.
class _Reconciled extends Component {
  const _Reconciled(this.child, this.after);
  final Component child;
  final void Function() after;

  @override
  Element createElement() => _ReconciledElement(this);
}

class _ReconciledElement extends Element {
  _ReconciledElement(super.component);
  Element? _child;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    final config = component as _Reconciled;
    _child = updateChild(_child, config.child, 0);
    config.after();
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log, {this.child, this.throwOnDispose = false});
  final String name;
  final List<String> log;
  final Component? child;
  final bool throwOnDispose;

  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void deactivate() => component.log.add('deactivate ${component.name}');

  @override
  Component build(BuildContext context) => component.child ?? const _S();

  @override
  void dispose() {
    component.log.add('dispose ${component.name}');
    if (component.throwOnDispose) throw StateError('dispose ${component.name}');
  }
}

class _OnDispose extends StatefulComponent {
  const _OnDispose(this.onDispose);
  final void Function() onDispose;

  @override
  State<_OnDispose> createState() => _OnDisposeState();
}

class _OnDisposeState extends State<_OnDispose> {
  @override
  Component build(BuildContext context) => const _S();

  @override
  void dispose() => component.onDispose();
}
