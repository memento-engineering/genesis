// MultiChildComponent/MultiChildElement — the composition-layer container that
// keyed-reconciles a config-declared List<Component> of children (the
// MultiChildRenderObjectElement analogue). The keyed-reconcile engine itself
// (Element.updateChildren) is proven separately via the Node test fixture; these
// tests pin the public composition-layer surface: mount-all / order,
// visitChildren, stable identity for matched children across rebuilds,
// mount-new / unmount-removed, the identical-skip fast path, the nested topology
// the_grid adopts (Grid -> Rig -> ...), and transparent composition with the
// single-child component elements.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A container whose children are declared directly in config — the generic
/// composition-layer multi-child shape, here standing in for a the_grid
/// topology node.
class _Container extends MultiChildComponent {
  const _Container(List<Component> children, {super.key})
    : super(children: children);
}

/// A second container kind — distinct `runtimeType`, so it must NOT reconcile
/// into a [_Container] even at the same slot/key.
class _OtherContainer extends MultiChildComponent {
  const _OtherContainer(List<Component> children, {super.key})
    : super(children: children);
}

// Build counter for the identical-skip / rebuild-on-update proofs. Reset per
// test in setUp.
int _builds = 0;

/// A stateless component child that records each build — lets a test observe
/// whether a reconcile rebuilt the subtree or skipped it.
class _Counting extends StatelessComponent {
  const _Counting(this.tag, {super.key});
  final String tag;
  @override
  Component build(BuildContext context) {
    _builds++;
    return Leaf(tag);
  }
}

// Captures the live State of the most recently mounted [_Bump] so a test can
// drive setState without reaching into the (protected) element state.
_BumpState? _capturedBump;

/// A stateful component child whose state a test can poke via [_capturedBump].
class _Bump extends StatefulComponent {
  const _Bump({super.key});
  @override
  _BumpState createState() => _BumpState();
}

class _BumpState extends State<_Bump> {
  int n = 0;
  @override
  void initState() {
    super.initState();
    _capturedBump = this;
  }

  @override
  Component build(BuildContext context) => Leaf('n$n');

  void bump() => setState(() => n++);
}

List<Element> _directChildren(Element element) {
  final children = <Element>[];
  element.visitChildren(children.add);
  return children;
}

List<String> _tags(List<Element> elements) =>
    elements.map((b) => (b.component as Leaf).tag).toList();

void main() {
  late BuildOwner owner;
  setUp(() {
    owner = BuildOwner();
    _builds = 0;
  });
  tearDown(() => owner.dispose());

  group('mount', () {
    test(
      'mounts every declared child, in tree order, as a MultiChildElement',
      () {
        final root = owner.mountRoot(
          const _Container([Leaf('a'), Leaf('b'), Leaf('c')]),
        );
        expect(root, isA<MultiChildElement>());
        final mc = root as MultiChildElement;
        expect(_tags(_directChildren(mc)), equals(['a', 'b', 'c']));
        expect(mc.children.every((Element b) => b.mounted), isTrue);
      },
    );

    test('an empty container mounts with no children', () {
      final root = owner.mountRoot(const _Container([])) as MultiChildElement;
      expect(root.children, isEmpty);
      expect(_directChildren(root), isEmpty);
    });
  });

  group('keyed reconcile', () {
    test('reordering keyed children preserves element identity and order', () {
      final root =
          owner.mountRoot(
                const _Container([
                  Leaf('a', key: ValueKey('ka')),
                  Leaf('b', key: ValueKey('kb')),
                  Leaf('c', key: ValueKey('kc')),
                ]),
              )
              as MultiChildElement;
      final a = root.children[0];
      final b = root.children[1];
      final c = root.children[2];

      root.update(
        const _Container([
          Leaf('c', key: ValueKey('kc')),
          Leaf('a', key: ValueKey('ka')),
          Leaf('b', key: ValueKey('kb')),
        ]),
      );

      // Same three element instances, reordered — not rebuilt-from-scratch.
      expect(root.children, equals([c, a, b]));
      expect(identical(root.children[0], c), isTrue);
      expect(identical(root.children[1], a), isTrue);
      expect(identical(root.children[2], b), isTrue);
      expect(_tags(_directChildren(root)), equals(['c', 'a', 'b']));
    });

    test('a new keyed child mounts; a vanished keyed child unmounts', () {
      final root =
          owner.mountRoot(
                const _Container([
                  Leaf('a', key: ValueKey('ka')),
                  Leaf('b', key: ValueKey('kb')),
                ]),
              )
              as MultiChildElement;
      final a = root.children[0];
      final b = root.children[1];

      root.update(
        const _Container([
          Leaf('a', key: ValueKey('ka')),
          Leaf('c', key: ValueKey('kc')),
        ]),
      );

      expect(identical(root.children[0], a), isTrue, reason: 'ka preserved');
      // The dropped element stays mounted, inactive, until the tree is finalized.
      owner.finalizeTree();
      expect(b.mounted, isFalse, reason: 'kb dropped -> unmounted');
      expect(root.children.length, 2);
      expect((root.children[1].component as Leaf).tag, 'c');
      expect(root.children[1].mounted, isTrue);
      expect(identical(root.children[1], b), isFalse, reason: 'kc is fresh');
    });

    test('a matched key whose runtimeType changed is replaced, not updated', () {
      final root =
          owner.mountRoot(const _Container([Leaf('a', key: ValueKey('k'))]))
              as MultiChildElement;
      final original = root.children.single;
      expect(original, isA<LeafElement>());

      // Same key, different component runtimeType (Leaf -> _Container) => canUpdate
      // is false => unmount + mount-fresh.
      root.update(const _Container([_Container([], key: ValueKey('k'))]));

      // The dropped element stays mounted, inactive, until the tree is finalized.
      owner.finalizeTree();
      expect(original.mounted, isFalse);
      expect(root.children.single, isA<MultiChildElement>());
      expect(identical(root.children.single, original), isFalse);
    });

    test('two MultiChildComponent kinds are distinct reconcile tags at one key', () {
      // The component's runtimeType is the reconcile tag, so a _Container and an
      // _OtherContainer never update into one another even at the same key —
      // the reason MultiChildComponent is abstract (one subclass per container kind).
      final root =
          owner.mountRoot(
                const _Container([_Container([], key: ValueKey('k'))]),
              )
              as MultiChildElement;
      final original = root.children.single;
      expect(original, isA<MultiChildElement>());

      root.update(const _Container([_OtherContainer([], key: ValueKey('k'))]));

      // The dropped element stays mounted, inactive, until the tree is finalized.
      owner.finalizeTree();
      expect(original.mounted, isFalse, reason: 'kind changed -> unmounted');
      expect(root.children.single, isA<MultiChildElement>());
      expect(identical(root.children.single, original), isFalse);
    });
  });

  group('unkeyed (positional) reconcile', () {
    test(
      'unkeyed children match by position; growth mounts, shrink unmounts',
      () {
        final root =
            owner.mountRoot(const _Container([Leaf('a'), Leaf('b')]))
                as MultiChildElement;
        final first = root.children[0];
        final second = root.children[1];

        // Grow to three: positions 0 and 1 are updated in place (same elements,
        // new tags), position 2 is fresh.
        root.update(const _Container([Leaf('x'), Leaf('y'), Leaf('z')]));
        expect(identical(root.children[0], first), isTrue);
        expect(identical(root.children[1], second), isTrue);
        expect(_tags(_directChildren(root)), equals(['x', 'y', 'z']));
        final third = root.children[2];

        // Shrink to one: the trailing unkeyed elements unmount.
        root.update(const _Container([Leaf('only')]));
        expect(identical(root.children.single, first), isTrue);
        // The dropped element stays mounted, inactive, until the tree is finalized.
        owner.finalizeTree();
        expect(second.mounted, isFalse);
        expect(third.mounted, isFalse);
        expect(_tags(_directChildren(root)), equals(['only']));
      },
    );
  });

  group('identical-config fast path', () {
    test('reusing identical child seeds skips the child rebuild', () {
      const x = _Counting('x', key: ValueKey('kx'));
      const y = _Counting('y', key: ValueKey('ky'));
      final root =
          owner.mountRoot(const _Container([x, y])) as MultiChildElement;
      expect(_builds, 2, reason: 'each child built once on mount');
      final bx = root.children[0];

      // New container instance, SAME child component instances => updateChild takes
      // the identical-skip path: no child rebuild.
      root.update(const _Container([x, y]));
      expect(_builds, 2, reason: 'identical child seeds skipped');
      expect(identical(root.children[0], bx), isTrue);

      // Swap kx for a non-identical (but canUpdate-compatible) component => that
      // child rebuilds; the untouched ky still skips.
      root.update(const _Container([_Counting('x2', key: ValueKey('kx')), y]));
      expect(_builds, 3, reason: 'only the changed child rebuilt');
      expect(
        identical(root.children[0], bx),
        isTrue,
        reason: 'kx updated in place',
      );
    });
  });

  group('lifecycle', () {
    test('unmounting the container unmounts every child', () {
      final root =
          owner.mountRoot(
                const _Container([
                  Leaf('a', key: ValueKey('ka')),
                  Leaf('b', key: ValueKey('kb')),
                ]),
              )
              as MultiChildElement;
      final children = List<Element>.of(root.children);

      owner.unmountRoot();

      expect(root.mounted, isFalse);
      expect(children.every((b) => !b.mounted), isTrue);
    });
  });

  group('nested topology (the_grid Grid -> Rig -> Step shape)', () {
    test('mounts the whole tree and a fresh walk reaches every element', () {
      final root = owner.mountRoot(
        const _Container([
          _Container([Leaf('s1'), Leaf('s2')], key: ValueKey('rig-1')),
          _Container([Leaf('s3')], key: ValueKey('rig-2')),
        ]),
      );

      var count = 0;
      void walk(Element b) {
        count++;
        b.visitChildren(walk);
      }

      walk(root);
      // root + 2 rigs + 3 steps = 6.
      expect(count, 6);
    });

    test(
      'a deep reorder preserves identity through intervening containers',
      () {
        final root =
            owner.mountRoot(
                  const _Container([
                    _Container([
                      Leaf('s1', key: ValueKey('ks1')),
                      Leaf('s2', key: ValueKey('ks2')),
                    ], key: ValueKey('rig-1')),
                  ]),
                )
                as MultiChildElement;
        final rig = root.children.single as MultiChildElement;
        final s1 = rig.children[0];
        final s2 = rig.children[1];

        root.update(
          const _Container([
            _Container([
              Leaf('s2', key: ValueKey('ks2')),
              Leaf('s1', key: ValueKey('ks1')),
            ], key: ValueKey('rig-1')),
          ]),
        );

        // The rig element is preserved (key rig-1), and its inner steps are the
        // same instances, reordered — identity survives two reconcile levels.
        expect(identical(root.children.single, rig), isTrue);
        expect(identical(rig.children[0], s2), isTrue);
        expect(identical(rig.children[1], s1), isTrue);
      },
    );
  });

  group('composition with component elements', () {
    test(
      'a stateless component child composes transparently under the container',
      () {
        final root = owner.mountRoot(
          const _Container([Leaf('plain'), _Counting('built')]),
        );
        final direct = _directChildren(root);
        expect(direct.length, 2);
        // The second direct child is the component element; recursion reaches its
        // built leaf.
        final componentChild = direct[1];
        expect(componentChild, isA<StatelessElement>());
        expect(_tags(_directChildren(componentChild)), equals(['built']));
      },
    );

    test(
      'a stateful child rebuilds on setState while its siblings are untouched',
      () {
        final root =
            owner.mountRoot(
                  const _Container([
                    Leaf('a', key: ValueKey('ka')),
                    _Bump(key: ValueKey('kb')),
                  ]),
                )
                as MultiChildElement;
        final sibling = root.children[0];
        final bumpElement = root.children[1];

        // Drive the stateful child's setState, then flush: only it is rebuilt.
        _capturedBump!.bump();
        final rebuilt = owner.flush();

        expect(rebuilt, contains(bumpElement));
        expect(
          rebuilt,
          isNot(contains(sibling)),
          reason: 'an unrelated sibling is not rebuilt',
        );
        expect(identical(root.children[0], sibling), isTrue);
        expect(_tags(_directChildren(bumpElement)), equals(['n1']));
      },
    );
  });

  group('duplicate-key guard', () {
    test('duplicate sibling keys trip the debug guard, naming the key', () {
      expect(
        () => owner.mountRoot(
          const _Container([
            Leaf('a', key: ValueKey('dup')),
            Leaf('b', key: ValueKey('dup')),
          ]),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('Duplicate child key'), contains('dup')),
          ),
        ),
      );
    });
  });
}
