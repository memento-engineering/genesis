// Port of perception's inherited_perception_test.dart to tree vocabulary.
import 'package:test/test.dart';
import 'package:genesis_tree/genesis_tree.dart';

import 'src/fixtures.dart' show takeDown;

class _S extends Component {
  const _S({this.tag = ''});
  final String tag;
  @override
  _B createElement() => _B(this);
}

class _B extends Element {
  _B(_S super.component);
  bool marked = false;
  @override
  void markNeedsRebuild() {
    marked = true;
    super.markNeedsRebuild();
  }
}

/// Records what [look] gives on each build.
class _Asker extends StatelessComponent {
  const _Asker(this.seen, this.look);
  final List<int?> seen;
  final int? Function(BuildContext context) look;
  @override
  Component build(BuildContext context) {
    seen.add(look(context));
    return const _S();
  }
}

InheritedElement<String> _mountInherited(Element parent, String value) {
  final ip = InheritedComponent<String>(value: value, child: _S());
  final element = ip.createElement();
  element.mount(parent, 0);
  return element;
}

void main() {
  group('InheritedComponent construction', () {
    test('createElement returns InheritedElement<T>', () {
      final ip = InheritedComponent<String>(value: 'x', child: _S());
      expect(ip.createElement(), isA<InheritedElement<String>>());
    });

    test('value and child are preserved', () {
      final child = _S(tag: 'c');
      final ip = InheritedComponent<int>(value: 42, child: child);
      expect(ip.value, 42);
      expect(ip.child, same(child));
    });
  });

  group('dependOnInheritedValueOfExactType — lookup', () {
    late BuildOwner testOwner;
    late _B root;
    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
    });
    tearDown(() => testOwner.dispose());

    test('returns value from direct parent provider', () {
      final ip = _mountInherited(root, 'hello');
      final leaf = _B(_S())..mount(ip, 0);

      expect(leaf.dependOnInheritedValueOfExactType<String>(), 'hello');
    });

    test('returns value from grandparent provider (O(n) walk)', () {
      final ip = _mountInherited(root, 'deep');
      final mid = _B(_S())..mount(ip, 0);
      final leaf = _B(_S())..mount(mid, 0);

      expect(leaf.dependOnInheritedValueOfExactType<String>(), 'deep');
    });

    test('returns null when no ancestor of type T exists', () {
      final leaf = _B(_S())..mount(root, 0);
      expect(leaf.dependOnInheritedValueOfExactType<String>(), isNull);
    });

    test('skips InheritedComponent<OtherType> and finds correct type', () {
      final intIp = InheritedComponent<int>(value: 7, child: _S());
      final intElement = intIp.createElement();
      intElement.mount(root, 0);

      final strIp = InheritedComponent<String>(value: 'found', child: _S());
      final strElement = strIp.createElement();
      strElement.mount(intElement, 0);

      final leaf = _B(_S())..mount(strElement, 0);
      expect(leaf.dependOnInheritedValueOfExactType<String>(), 'found');
      expect(leaf.dependOnInheritedValueOfExactType<int>(), 7);
    });
  });

  group('getInheritedValueOfExactType — dependency-free lookup', () {
    late BuildOwner testOwner;
    late _B root;
    late InheritedElement<String> ip;
    late _B leaf;

    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
      ip = _mountInherited(root, 'snap');
      leaf = _B(_S())..mount(ip, 0);
    });
    tearDown(() => testOwner.dispose());

    test('returns the nearest ancestor value', () {
      expect(leaf.getInheritedValueOfExactType<String>(), 'snap');
    });

    test('returns value through intermediate elements (same walk)', () {
      final deep = _B(_S())..mount(leaf, 0);
      expect(deep.getInheritedValueOfExactType<String>(), 'snap');
    });

    test('returns null when no ancestor of type T exists', () {
      expect(leaf.getInheritedValueOfExactType<int>(), isNull);
    });

    test('does NOT register the caller as a dependent (either side)', () {
      leaf.getInheritedValueOfExactType<String>();
      expect(ip.dependents, isEmpty);
      expect(leaf.dependencies, isEmpty);
    });

    test('value change does NOT mark a get-only reader', () {
      leaf.getInheritedValueOfExactType<String>();
      ip.update(InheritedComponent<String>(value: 'changed', child: _S()));
      expect(leaf.marked, isFalse);
    });

    test('get after dependOn leaves the existing dependency intact', () {
      leaf.dependOnInheritedValueOfExactType<String>();
      leaf.getInheritedValueOfExactType<String>();
      expect(ip.dependents, contains(leaf));
      expect(leaf.dependencies, contains(ip));
    });
  });

  group('dependency registration', () {
    late BuildOwner testOwner;
    late _B root;
    late InheritedElement<String> ip;
    late _B leaf;

    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
      ip = _mountInherited(root, 'v');
      leaf = _B(_S())..mount(ip, 0);
    });
    tearDown(() => testOwner.dispose());

    test('lookup registers the caller as a dependent', () {
      leaf.dependOnInheritedValueOfExactType<String>();
      expect(ip.dependents, contains(leaf));
    });

    test('registration is idempotent — two calls, one entry', () {
      leaf.dependOnInheritedValueOfExactType<String>();
      leaf.dependOnInheritedValueOfExactType<String>();
      expect(ip.dependents.length, 1);
    });

    test('leaf dependencies contains the provider', () {
      leaf.dependOnInheritedValueOfExactType<String>();
      expect(leaf.dependencies, contains(ip));
    });
  });

  group('invalidation', () {
    late BuildOwner testOwner;
    late _B root;
    late InheritedElement<String> ip;
    late _B leaf;

    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
      ip = _mountInherited(root, 'old');
      leaf = _B(_S())..mount(ip, 0);
      leaf.dependOnInheritedValueOfExactType<String>();
    });
    tearDown(() => testOwner.dispose());

    test(
      'value change (updateShouldNotify=true) marks dependent needsRebuild',
      () {
        expect(leaf.marked, isFalse);
        ip.update(InheritedComponent<String>(value: 'new', child: _S()));
        expect(leaf.marked, isTrue);
      },
    );

    test(
      'equal value (updateShouldNotify=false) does NOT mark needsRebuild',
      () {
        ip.update(InheritedComponent<String>(value: 'old', child: _S()));
        expect(leaf.marked, isFalse);
      },
    );

    test('custom updateShouldNotify is honoured', () {
      const nn = _NeverNotify('a');
      final nnElement = nn.createElement();
      nnElement.mount(root, 1);
      final leaf2 = _B(_S())..mount(nnElement, 0);
      leaf2.dependOnInheritedValueOfExactType<String>();

      nnElement.update(const _NeverNotify('b'));
      expect(leaf2.marked, isFalse);
    });
  });

  group('dependent unmount cleanup', () {
    late BuildOwner testOwner;
    late _B root;
    late InheritedElement<String> ip;
    late _B leaf;

    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
      ip = _mountInherited(root, 'v');
      leaf = _B(_S())..mount(ip, 0);
      leaf.dependOnInheritedValueOfExactType<String>();
    });
    tearDown(() => testOwner.dispose());

    test('leaf unmount removes it from provider dependents (no leak)', () {
      expect(ip.dependents, contains(leaf));
      takeDown(leaf);
      expect(ip.dependents, isNot(contains(leaf)));
    });

    test('leaf unmount clears its own dependencies (no leak)', () {
      expect(leaf.dependencies, contains(ip));
      takeDown(leaf);
      expect(leaf.dependencies, isEmpty);
    });
  });

  group('InheritedElement unmount cleanup', () {
    late BuildOwner testOwner;
    late _B root;
    late InheritedElement<String> ip;
    late _B leaf;

    setUp(() {
      testOwner = BuildOwner();
      root = testOwner.mountRoot(_S()) as _B;
      ip = _mountInherited(root, 'v');
      leaf = _B(_S())..mount(ip, 0);
      leaf.dependOnInheritedValueOfExactType<String>();
    });
    tearDown(() => testOwner.dispose());

    test(
      'provider unmount removes itself from dependent dependencies (no leak)',
      () {
        expect(leaf.dependencies, contains(ip));
        takeDown(ip);
        expect(leaf.dependencies, isNot(contains(ip)));
      },
    );

    test('provider unmount clears its own dependents (no leak)', () {
      expect(ip.dependents, contains(leaf));
      takeDown(ip);
      expect(ip.dependents, isEmpty);
    });
  });

  // Every update here passes the identical child, so only a dependency can
  // rebuild the element that asked.
  group('an inherited element that holds no value', () {
    test('a depending lookup gives null, and a later value rebuilds the '
        'element that asked', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final seen = <int?>[];
      final asker = _Asker(
        seen,
        (context) => context.dependOnInheritedValueOfExactType<int?>(),
      );
      final root = owner.mountRoot(
        InheritedComponent<int?>(value: null, child: asker),
      );
      expect(seen, [null]);

      root.update(InheritedComponent<int?>(value: 1, child: asker));
      owner.flush();
      expect(seen, [null, 1]);
    });

    test('an inner one shadows an outer one that holds a value', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final depended = <int?>[];
      final got = <int?>[];
      final inner = InheritedComponent<int?>(
        value: null,
        child: _Asker(depended, (context) {
          got.add(context.getInheritedValueOfExactType<int?>());
          return context.dependOnInheritedValueOfExactType<int?>();
        }),
      );
      final root = owner.mountRoot(
        InheritedComponent<int?>(value: 1, child: inner),
      );
      expect(depended, [null]);
      expect(got, [null]);

      root.update(InheritedComponent<int?>(value: 2, child: inner));
      owner.flush();
      expect(depended, [null]);
      expect(got, [null]);
    });

    test('a held value that becomes null is read as null, and a value that '
        'returns is read again', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final seen = <int?>[];
      final asker = _Asker(
        seen,
        (context) => context.dependOnInheritedValueOfExactType<int?>(),
      );
      InheritedComponent<int?> beneathAnOuterValue(int? value) =>
          InheritedComponent<int?>(
            value: 9,
            child: InheritedComponent<int?>(value: value, child: asker),
          );
      final root = owner.mountRoot(beneathAnOuterValue(1));
      expect(seen, [1]);

      root.update(beneathAnOuterValue(null));
      owner.flush();
      expect(seen, [1, null]);

      root.update(beneathAnOuterValue(2));
      owner.flush();
      expect(seen, [1, null, 2]);
    });

    test('watch and read of a non-nullable type throw beneath one, and the '
        'error says that the nearest holds no value', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final errors = <String>[];
      final asker = _Asker([], (context) {
        for (final verb in [context.watch<int>, context.read<int>]) {
          try {
            verb();
          } on StateError catch (error) {
            errors.add(error.message);
          }
        }
        return null;
      });
      owner.mountRoot(
        Provider<int>.value(
          value: 1,
          child: InheritedComponent<int?>(value: null, child: asker),
        ),
      );
      expect(errors, [
        allOf(startsWith('watch<int>()'), contains('the nearest one holds no')),
        allOf(startsWith('read<int>()'), contains('the nearest one holds no')),
      ]);
    });

    test('a lookup without a dependency gives null and is not rebuilt', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final seen = <int?>[];
      final asker = _Asker(
        seen,
        (context) => context.getInheritedValueOfExactType<int?>(),
      );
      final root =
          owner.mountRoot(InheritedComponent<int?>(value: null, child: asker))
              as InheritedElement<int?>;
      expect(seen, [null]);
      expect(root.dependents, isEmpty);

      root.update(InheritedComponent<int?>(value: 1, child: asker));
      owner.flush();
      expect(seen, [null]);
    });

    test('an aspect asked of a plain one throws, as when it holds a value', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final root = owner.mountRoot(
        const InheritedComponent<int?>(value: null, child: _S()),
      );
      final leaf = _B(const _S())..mount(root, 0);
      expect(
        () => leaf.dependOnInheritedValueOfExactType<int?>(aspect: 'a'),
        throwsArgumentError,
      );
    });
  });

  group('Pure-Dart guard', () {
    test('InheritedElement is a Element', () {
      final ip = InheritedComponent<String>(value: 'x', child: _S());
      final element = ip.createElement();
      expect(element, isA<Element>());
    });
  });
}

class _NeverNotify extends InheritedComponent<String> {
  const _NeverNotify(String v) : super(value: v, child: const _S());
  @override
  bool updateShouldNotify(_) => false;
}
