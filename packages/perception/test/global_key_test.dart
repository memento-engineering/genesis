// A Node on the Element lifecycle: a move by GlobalKey keeps the measured
// subtree, and a dropped Node is unmounted only when the flush ends.
import 'package:genesis_perception/genesis_perception.dart';
import 'package:test/test.dart';

class _Root extends StatelessPerception {
  const _Root(this.describe);
  final Component Function() describe;
  @override
  Component build(PerceptionContext context) => describe();
}

class _Probe extends StatelessPerception {
  const _Probe(this.onBuild);
  final void Function() onBuild;
  @override
  Component build(PerceptionContext context) {
    onBuild();
    return const Field('probe', true);
  }
}

const _movedKey = GlobalValueKey<String>('moved');

Node _moved(int reading) => Node(
  'moved',
  key: _movedKey,
  children: [
    Node('inner', children: [Field('reading', reading)]),
  ],
);

/// The keyed Node sits under the parent named [under], at its new reading.
Node _tree(String under, int reading) => Node(
  'root',
  children: [
    Node('left', children: [if (under == 'left') _moved(reading)]),
    Node('right', children: [if (under == 'right') _moved(reading)]),
  ],
);

/// [element] and everything beneath it, parent before child.
List<Element> _subtree(Element element) {
  final found = [element];
  element.visitChildren((child) => found.addAll(_subtree(child)));
  return found;
}

Map<String, Object?> _measured(int reading) => {
  'inner': {'reading': reading},
};

void main() {
  group('a Node moved by a GlobalValueKey', () {
    // The two parents reconcile in tree order, so a move to the right drops the
    // old place first and a move to the left builds the new place first.
    for (final (from, to, order) in [
      ('left', 'right', 'old place dropped first'),
      ('right', 'left', 'new place built first'),
    ]) {
      test('keeps its element and its subtree ($order)', () {
        final owner = PerceptionOwner();
        addTearDown(owner.dispose);
        var under = from;
        var reading = 1;
        final rootElement =
            owner.mountRoot(_Root(() => _tree(under, reading)))
                as StatelessPerceptionElement;
        final root = rootElement.child! as NodeElement;
        NodeElement parent(String name) => root.children
            .cast<NodeElement>()
            .singleWhere((e) => (e.perception as Node).name == name);

        final before = _subtree(parent(from).children.single);
        final ids = [for (final element in before) element.elementId];
        expect(before, hasLength(3));

        under = to;
        reading = 2;
        rootElement.markNeedsRebuild();
        owner.flushHarvest();

        final after = _subtree(parent(to).children.single);
        expect(after, hasLength(before.length));
        for (var i = 0; i < before.length; i++) {
          expect(after[i], same(before[i]));
          expect(after[i].elementId, ids[i]);
          expect(after[i].active, isTrue);
        }
        expect(parent(from).children, isEmpty);
        expect(serializePerceptionFragment(rootElement), {
          from: <String, Object?>{},
          to: {'moved': _measured(2)},
        });
      });
    }
  });

  group('a dropped Node', () {
    test('is mounted and inactive during the flush, unmounted after it', () {
      final owner = PerceptionOwner();
      addTearDown(owner.dispose);
      var present = true;
      Element? dropped;
      final duringFlush = <({bool mounted, bool active})>[];
      void probe() {
        for (final element in [if (dropped != null) ..._subtree(dropped)]) {
          duringFlush.add((mounted: element.mounted, active: element.active));
        }
      }

      final rootElement =
          owner.mountRoot(
                _Root(
                  () => Node(
                    'root',
                    children: [
                      Node(
                        'holder',
                        children: [
                          if (present)
                            const Node('dropped', children: [Field('v', 1)]),
                        ],
                      ),
                      // Builds after 'holder' has reconciled, in the same flush.
                      _Probe(probe),
                    ],
                  ),
                ),
              )
              as StatelessPerceptionElement;
      final holder =
          (rootElement.child! as NodeElement).children.first as NodeElement;
      dropped = holder.children.single;
      final elements = _subtree(dropped);

      present = false;
      rootElement.markNeedsRebuild();
      final harvested = owner.flushHarvest();

      expect(duringFlush, [
        (mounted: true, active: false),
        (mounted: true, active: false),
      ]);
      expect(elements.map((e) => e.mounted), everyElement(isFalse));
      expect(harvested.where(elements.contains), isEmpty);
      expect(holder.children, isEmpty);
    });

    test('that was marked for harvest is not harvested', () {
      final owner = PerceptionOwner();
      addTearDown(owner.dispose);
      final root =
          owner.mountRoot(const Node('root', children: [Node('dropped')]))
              as NodeElement;
      final dropped = root.children.single as NodeElement;

      dropped.markNeedsHarvest();
      root.update(const Node('root'));

      expect(dropped.mounted, isTrue);
      expect(dropped.active, isFalse);
      expect(owner.flushHarvest(), isEmpty);
      expect(dropped.mounted, isFalse);
    });
  });
}
