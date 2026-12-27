// Build-owner scheduling and flush coverage.
import 'package:test/test.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'src/recording_build_owner.dart';

class _FakeS extends Component {
  const _FakeS({this.childConfig});
  final Component? childConfig;
  @override
  _FakeB createElement() => _FakeB(this);
}

class _FakeB extends Element {
  _FakeB(_FakeS super.component);
  int buildCount = 0;
  Element? childElement;

  @override
  void performRebuild() {
    buildCount++;
    final child = (component as _FakeS).childConfig;
    childElement = updateChild(childElement, child, 0);
  }
}

class _RedirtyS extends Component {
  const _RedirtyS();
  @override
  _RedirtyB createElement() => _RedirtyB(this);
}

class _RedirtyB extends Element {
  _RedirtyB(super.component);

  @override
  void performRebuild() {
    markNeedsRebuild(); // pathological: re-dirty self on every rebuild
  }
}

class _ObservingS extends Component {
  const _ObservingS();
  @override
  _ObservingB createElement() => _ObservingB(this);
}

class _ObservingB extends Element {
  _ObservingB(super.component);
  int? lastValue;

  @override
  void performRebuild() {
    lastValue = dependOnInheritedValueOfExactType<int>();
  }
}

class _CascadeComponent extends Component {
  const _CascadeComponent();

  @override
  _CascadeElement createElement() => _CascadeElement(this);
}

class _CascadeElement extends Element {
  _CascadeElement(super.component);

  final List<Element> _children = [];
  List<Component> nextChildSeeds = const [];
  void Function()? postReconcile;
  int buildCount = 0;

  List<Element> get mountedChildren => List.unmodifiable(_children);

  @override
  void performRebuild() {
    buildCount++;
    final updated = updateChildren(_children, nextChildSeeds);
    _children
      ..clear()
      ..addAll(updated);
    postReconcile?.call();
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    _children.forEach(visitor);
  }

  @override
  void forgetChild(Element child) {
    _children.remove(child);
    super.forgetChild(child);
  }
}

/// Records lifecycle events and the contexts the probes saw.
class _Ledger {
  final log = <String>[];
  final contexts = <String, BuildContext>{};

  int count(String entry) => log.where((e) => e == entry).length;
}

class _InitFailure implements Exception {}

class _DisposeFailure implements Exception {}

/// Records its life. Its `initState` throws [initError] when that is given,
/// and no element between it and the one above holds such an error.
class _Probe extends StatefulComponent {
  const _Probe(
    this.name,
    this.ledger, {
    this.child,
    this.initError,
    this.disposeError,
  });

  final String name;
  final _Ledger ledger;
  final Component? child;
  final Object? initError;
  final Object? disposeError;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    component.ledger.log.add('init:${component.name}');
    component.ledger.contexts[component.name] = context;
    final error = component.initError;
    if (error != null) throw error;
  }

  @override
  void dispose() {
    component.ledger.log.add('dispose:${component.name}');
    final error = component.disposeError;
    if (error != null) throw error;
    super.dispose();
  }

  @override
  Component build(BuildContext context) => component.child ?? const _FakeS();
}

class _Row extends MultiChildComponent {
  const _Row(List<Component> children) : super(children: children);
}

class _Resource {}

void main() {
  group('BuildOwner.mountRoot failure unwind', () {
    test('a third-level throw that nothing holds is rethrown and disposes '
        'every mounted State once, children first', () {
      final ledger = _Ledger();
      final failure = _InitFailure();
      final owner = BuildOwner();
      Object? caught;
      StackTrace? trace;
      try {
        owner.mountRoot(
          _Row([
            _Probe('a', ledger, child: _Probe('b', ledger)),
            _Row([_Probe('c', ledger, initError: failure)]),
          ]),
        );
      } catch (e, st) {
        caught = e;
        trace = st;
      }
      expect(caught, same(failure));
      expect(trace.toString(), contains('_ProbeState.initState'));
      for (final name in ['a', 'b', 'c']) {
        expect(ledger.count('init:$name'), 1, reason: name);
        expect(ledger.count('dispose:$name'), 1, reason: name);
      }
      expect(ledger.log.where((e) => e.startsWith('dispose:')), [
        'dispose:c',
        'dispose:b',
        'dispose:a',
      ]);
      for (final context in ledger.contexts.values) {
        expect(context.mounted, isFalse);
      }
    });

    test('an earlier sibling subtree under a container is torn down once', () {
      final ledger = _Ledger();
      final owner = BuildOwner();
      expect(
        () => owner.mountRoot(
          _Row([
            _Probe('w', ledger),
            _Row([
              _Probe('x', ledger, child: _Probe('x1', ledger)),
              _Probe('y', ledger, initError: _InitFailure()),
            ]),
          ]),
        ),
        throwsA(isA<_InitFailure>()),
      );
      for (final name in ['w', 'x', 'x1', 'y']) {
        expect(ledger.count('init:$name'), 1, reason: name);
        expect(ledger.count('dispose:$name'), 1, reason: name);
      }
      expect(ledger.contexts, hasLength(4));
      for (final context in ledger.contexts.values) {
        expect(context.mounted, isFalse);
      }
    });

    test('a Provider above the throwing child holds the error, and disposes '
        'its value once when the tree goes', () {
      final ledger = _Ledger();
      final failure = _InitFailure();
      final resource = _Resource();
      final disposed = <_Resource>[];
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        _Probe(
          'a',
          ledger,
          child: Provider<_Resource>(
            create: (_) => resource,
            dispose: disposed.add,
            child: _Row([
              _Probe('b', ledger),
              _Probe('c', ledger, initError: failure),
            ]),
          ),
        ),
      );
      expect(owner.takeErrors().single.exception, same(failure));
      expect(disposed, isEmpty);
      expect(ledger.log.where((e) => e.startsWith('dispose:')), [
        'dispose:c',
        'dispose:b',
      ]);

      owner.unmountRoot();
      expect(disposed, [same(resource)]);
      for (final name in ['a', 'b', 'c']) {
        expect(ledger.count('dispose:$name'), 1, reason: name);
      }
      expect(owner.errors, isEmpty);
    });

    test(
      'a Provider beside a later failing sibling disposes its value once',
      () {
        final ledger = _Ledger();
        final failure = _InitFailure();
        final resource = _Resource();
        final disposed = <_Resource>[];
        final owner = BuildOwner();
        expect(
          () => owner.mountRoot(
            _Row([
              Provider<_Resource>(
                create: (_) => resource,
                dispose: disposed.add,
                child: const _FakeS(),
              ),
              _Probe('y', ledger, initError: failure),
            ]),
          ),
          throwsA(same(failure)),
        );
        expect(disposed, [same(resource)]);
        expect(ledger.count('dispose:y'), 1);
      },
    );

    test('after a failure dispose and unmountRoot are no-ops and a healthy '
        'remount succeeds', () {
      final ledger = _Ledger();
      final owner = BuildOwner();
      expect(
        () => owner.mountRoot(
          _Row([
            _Probe('a', ledger),
            _Probe('b', ledger, initError: _InitFailure()),
          ]),
        ),
        throwsA(isA<_InitFailure>()),
      );
      final snapshot = List.of(ledger.log);
      expect(owner.dispose, returnsNormally);
      expect(owner.unmountRoot, returnsNormally);
      expect(ledger.log, snapshot);

      final root = owner.mountRoot(_Probe('z', ledger));
      expect(root.mounted, isTrue);
      owner.dispose();
      expect(ledger.count('dispose:z'), 1);
      expect(root.mounted, isFalse);
    });

    test('a throwing dispose does not mask the error of the mount', () {
      final ledger = _Ledger();
      final failure = _InitFailure();
      final owner = BuildOwner();
      expect(
        () => owner.mountRoot(
          _Row([
            _Probe('a', ledger),
            _Probe('b', ledger, disposeError: _DisposeFailure()),
            _Probe('c', ledger, initError: failure),
          ]),
        ),
        throwsA(same(failure)),
      );
      for (final name in ['a', 'b', 'c']) {
        expect(ledger.count('dispose:$name'), 1, reason: name);
      }
    });
  });

  group('BuildOwner.mountRoot', () {
    test('assigns owner to root element before mount', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS()) as _FakeB;
      expect(root.owner, same(owner));
      expect(root.depth, 0);
      owner.dispose();
    });

    test('child mounted via updateChild inherits owner and depth=1', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS(childConfig: _FakeS())) as _FakeB;
      root.performRebuild(); // mounts child
      expect(root.childElement?.owner, same(owner));
      expect(root.childElement?.depth, 1);
      owner.dispose();
    });

    test('throws if mountRoot called twice', () {
      final owner = BuildOwner();
      owner.mountRoot(_FakeS());
      expect(() => owner.mountRoot(_FakeS()), throwsA(isA<AssertionError>()));
      owner.dispose();
    });
  });

  group('scheduleRebuildFor + onNeedsFlush', () {
    test('fires onNeedsFlush exactly once on empty->non-empty', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS()) as _FakeB;
      int fired = 0;
      owner.onNeedsFlush = () => fired++;

      root.markNeedsRebuild();
      root.markNeedsRebuild(); // idempotent — already dirty
      expect(fired, 1);
      owner.dispose();
    });

    test('fires again after flush empties dirty set', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS(childConfig: _FakeS())) as _FakeB;
      root.performRebuild();
      final child = root.childElement!;
      int fired = 0;
      owner.onNeedsFlush = () => fired++;

      child.markNeedsRebuild();
      owner.flush();
      root.markNeedsRebuild();
      expect(fired, 2);
      owner.dispose();
    });
  });

  group('flush', () {
    test(
      'end-to-end: InheritedComponent value change -> rebuild reads new value',
      () {
        final owner = BuildOwner();
        final fakeS = _ObservingS();
        final root = owner.mountRoot(
          InheritedComponent<int>(value: 5, child: fakeS),
        );
        final ipElement = root as InheritedElement<int>;
        final fakeElement = ipElement.childElement as _ObservingB;
        fakeElement.performRebuild(); // register dependency
        root.update(InheritedComponent<int>(value: 7, child: fakeS));
        owner.flush();
        expect(fakeElement.lastValue, 7);
        owner.dispose();
      },
    );

    test(
      'depth ordering: parent rebuilt before child, no redundant child rebuild',
      () {
        final owner = BuildOwner();
        final child = _FakeS();
        final root = owner.mountRoot(_FakeS(childConfig: child)) as _FakeB;
        root.performRebuild(); // establish child
        final childElement = root.childElement! as _FakeB;

        root.markNeedsRebuild();
        childElement.markNeedsRebuild();

        final rootBuildsBefore = root.buildCount;
        final childBuildsBefore = childElement.buildCount;
        owner.flush();
        // Root must have been rebuilt exactly once during flush
        expect(root.buildCount - rootBuildsBefore, 1);
        // Child at most once — depth ordering prevents redundant rebuild
        // (under A9, the root's reconcile force-rebuilds the child once and
        // clears its dirty flag, so the drain skips it).
        expect(
          childElement.buildCount - childBuildsBefore,
          lessThanOrEqualTo(1),
        );
        owner.dispose();
      },
    );

    test('restored root may dirty an identical-skipped descendant', () {
      final owner = BuildOwner();
      final root =
          owner.mountRoot(const _CascadeComponent()) as _CascadeElement;
      root.nextChildSeeds = [_CascadeComponent(), _CascadeComponent()];
      root.rebuild(force: true);
      final first = root.mountedChildren[0] as _CascadeElement;
      final target = root.mountedChildren[1] as _CascadeElement;

      root.nextChildSeeds = [_CascadeComponent(), target.component];
      root.postReconcile = target.markNeedsRebuild;
      root.markNeedsRebuild();

      final rebuilt = owner.flush();

      expect(first.buildCount, 1, reason: 'the first child was force-updated');
      expect(target.buildCount, 1);
      expect(rebuilt, orderedEquals([root, target]));
      expect(root.mountedChildren.every((child) => child.mounted), isTrue);
      owner.dispose();
    });

    test('deeper cousin dirty from a later cascade sibling is rejected', () {
      final owner = RecordingBuildOwner();
      final root =
          owner.mountRoot(const _CascadeComponent()) as _CascadeElement;
      root.nextChildSeeds = [_CascadeComponent(), _CascadeComponent()];
      root.rebuild(force: true);
      final first = root.mountedChildren[0] as _CascadeElement;
      final laterSibling = root.mountedChildren[1] as _CascadeElement;
      first.nextChildSeeds = [_CascadeComponent()];
      first.rebuild(force: true);
      final target = first.mountedChildren.single as _CascadeElement;

      // The depth-2 target is force-updated earlier in this same cascade. It
      // would look valid against the depth-0 drained root, but it is not a
      // descendant of the later depth-1 sibling whose build dirties it.
      first.nextChildSeeds = [_CascadeComponent()];
      laterSibling.postReconcile = target.markNeedsRebuild;
      root.nextChildSeeds = [_CascadeComponent(), _CascadeComponent()];
      root.markNeedsRebuild();

      owner.flush();
      expect(
        owner.takeErrors().single.exception,
        isA<AssertionError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('element ${target.elementId}'),
            contains('element ${laterSibling.elementId}'),
            contains('descendant'),
            contains('may not be visited in this flush pass'),
          ),
        ),
      );
      expect(target.buildCount, 1, reason: 'already updated in this cascade');
      owner.dispose();
    });

    test(
      'pathological re-dirty: performRebuild that re-dirties self is refused '
      'and reported, and the flush ends',
      () {
        final owner = RecordingBuildOwner();
        final root = owner.mountRoot(_RedirtyS());
        root.markNeedsRebuild();
        expect(owner.flush(), [same(root)]);
        final report = owner.takeErrors().single;
        expect(report.exception, isStateError);
        expect(report.context, 'while rebuilding dirty elements');
        expect(owner.flush(), isEmpty);
        expect(owner.errors, isEmpty);
        owner.dispose();
      },
    );

    test('flush is a no-op when dirty set is empty', () {
      final owner = BuildOwner();
      owner.mountRoot(_FakeS());
      expect(() => owner.flush(), returnsNormally);
      expect(owner.flush(), isEmpty);
      owner.dispose();
    });
  });

  group('dispose / unmountRoot', () {
    test('unmountRoot unmounts the root element', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS());
      owner.unmountRoot();
      expect(root.mounted, isFalse);
    });

    test('dispose unmounts root and clears dirty set', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(_FakeS());
      root.markNeedsRebuild();
      owner.dispose();
      expect(root.mounted, isFalse);
    });
  });

  group('order within one depth', () {
    test('twelve dirty elements at one depth build in mount order', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final order = <int>[];
      final root =
          owner.mountRoot(
                _Row([for (var i = 0; i < 12; i++) _Counted(i, order)]),
              )
              as MultiChildElement;
      order.clear();

      // Marked in reverse, so the set's own order decides.
      for (final child in root.children.reversed) {
        child.markNeedsRebuild();
      }
      owner.flush();

      // Mount ids run 1..12: as strings, '10' sorts before '2'.
      expect(order, [for (var i = 0; i < 12; i++) i]);
    });
  });
}

class _Counted extends Component {
  const _Counted(this.index, this.order);
  final int index;
  final List<int> order;

  @override
  Element createElement() => _CountedElement(this);
}

class _CountedElement extends Element {
  _CountedElement(super.component);

  @override
  void performRebuild() {
    final config = component as _Counted;
    config.order.add(config.index);
  }
}
