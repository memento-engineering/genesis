// What becomes of a keyed element when the build that was to take it fails,
// and of a key that two places hold when the tree is finalized.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe);
  final Component Function() describe;
  @override
  Component build(BuildContext context) => describe();
}

/// Throws when it mounts.
class _FailsAtMount extends StatefulComponent {
  const _FailsAtMount();
  @override
  State<_FailsAtMount> createState() => _FailsAtMountState();
}

class _FailsAtMountState extends State<_FailsAtMount> {
  @override
  void initState() => throw StateError('mount');
  @override
  Component build(BuildContext context) => const Leaf('never');
}

/// Counts the states it made and disposed.
class _Kept extends StatefulComponent {
  const _Kept(this.log, {super.key});
  final List<String> log;
  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  @override
  void initState() => component.log.add('init');
  @override
  Component build(BuildContext context) => const Leaf('kept');
  @override
  void dispose() => component.log.add('dispose');
}

/// Declares what [order] returns at each of its rebuilds.
class _Changing extends MultiChildComponent {
  const _Changing(this.order);
  final List<Component> Function() order;
  @override
  List<Component> get children => order();
}

class _Other extends Component {
  const _Other({super.key});
  @override
  Element createElement() => _OtherElement(this);
}

class _OtherElement extends Element {
  _OtherElement(_Other super.component);
}

void main() {
  late RecordingBuildOwner owner;
  late List<String> log;
  late HostState a;
  late HostState b;
  late HostState c;
  late Element root;

  setUp(() {
    owner = RecordingBuildOwner();
    log = [];
  });
  tearDown(() {
    owner.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });

  void mountHosts(Component inA, Component inB, [Component? inC]) {
    root = owner.mountRoot(
      Node(
        'root',
        children: [
          Host(inA, (state) => a = state),
          Host(inB, (state) => b = state),
          Host(inC ?? const Leaf('c'), (state) => c = state),
        ],
      ),
    );
    log.clear();
  }

  List<Element> keyed(Key key) =>
      elementsWhere(root, (e) => e.component.key == key);

  Element? parentOfKeyed(Key key) {
    for (final e in elementsWhere(root, (_) => true)) {
      final children = <Element>[];
      e.visitChildren(children.add);
      if (children.any((child) => child.component.key == key)) return e;
    }
    return null;
  }

  Matcher duplicateOf(Iterable<Key> keys) => isA<StateError>().having(
    (e) => e.message,
    'message',
    allOf([
      startsWith('Duplicate GlobalKey'),
      for (final key in keys) contains('$key'),
    ]),
  );

  group('a subtree that took a keyed child and is dropped by a holder', () {
    for (final (name, failing) in [
      ('whose initState throws', const _FailsAtMount() as Component),
      ('in a node inside it', const Node('n', children: [_FailsAtMount()])),
    ]) {
      test('gives it back to its parent in the same flush: a child $name', () {
        final key = GlobalKey();
        mountHosts(_Kept(log, key: key), const Leaf('b'));
        final element = keyed(key).single;
        final hostA = parentOfKeyed(key)!;

        b.show(
          Node(
            'taker',
            children: [
              _Kept(log, key: key),
              failing,
            ],
          ),
        );
        final rebuilt = owner.flush();

        expect(owner.takeErrors().single.exception, isStateError);
        expect(keyed(key).single, same(element));
        expect(parentOfKeyed(key), same(hostA));
        expect(log, isEmpty);
        expect(rebuilt, contains(hostA));
        expect(rebuilt.toSet(), hasLength(rebuilt.length));
        expect(owner.needsFlush, isFalse);
      });
    }

    test('gives it back to a parent with many children, whose other children '
        'keep their elements', () {
      final key = GlobalKey();
      mountHosts(
        Node(
          'many',
          children: [
            const Leaf('one'),
            _Kept(log, key: key),
          ],
        ),
        const Leaf('b'),
      );
      final many = elementsWhere(root, (e) => e.component is Node).last;
      final before = <Element>[];
      many.visitChildren(before.add);
      b.show(
        Node(
          'taker',
          children: [
            _Kept(log, key: key),
            const _FailsAtMount(),
          ],
        ),
      );
      owner.flush();
      expect(owner.takeErrors(), hasLength(1));
      final after = <Element>[];
      many.visitChildren(after.add);
      expect(after, before);
      expect(log, isEmpty);
    });
  });

  test('two parents, each robbed by the failing subtree of the other, end in '
      'one flush, with each error reported once', () {
    final k1 = GlobalKey();
    final k2 = GlobalKey();
    Component declares(GlobalKey own, GlobalKey others, bool Function() robs) =>
        Node(
          'parent',
          children: [
            _Kept(log, key: own),
            _Part(
              () => robs()
                  ? Node(
                      'taker',
                      children: [
                        _Kept(log, key: others),
                        const _FailsAtMount(),
                      ],
                    )
                  : const Leaf('idle'),
            ),
          ],
        );
    var robs = false;
    mountHosts(declares(k1, k2, () => robs), declares(k2, k1, () => robs));
    robs = true;
    for (final part in elementsWhere(root, (e) => e.component is _Part)) {
      part.markNeedsRebuild();
    }
    owner.flush();

    final reports = owner.takeErrors();
    expect(reports, hasLength(2));
    expect(
      reports.map((report) => report.elements.first).toSet(),
      hasLength(2),
    );
    expect(owner.needsFlush, isFalse);
    // Each of the two is in the tree once, or gone.
    expect(keyed(k1).length, lessThan(2));
    expect(keyed(k2).length, lessThan(2));

    owner.flush();
    expect(owner.errors, isEmpty);
  });

  group('two robbed parents, of which the second takes the child of the '
      'first when it is built to get its own', () {
    late GlobalKey k1;
    late GlobalKey k2;
    late bool robs;
    Component taker(List<Component> taken) =>
        Node('taker', children: [...taken, const _FailsAtMount()]);

    setUp(() {
      k1 = GlobalKey();
      k2 = GlobalKey();
      robs = false;
      mountHosts(
        _Kept(log, key: k1),
        _Changing(
          () => [
            _Kept(log, key: k2),
            if (robs) _Part(() => taker([_Kept(log, key: k1)])),
          ],
        ),
      );
      robs = true;
    });

    test('each keep theirs in a flush, which refuses the second place', () {
      c.show(taker([_Kept(log, key: k1), _Kept(log, key: k2)]));
      owner.flush();

      final reports = owner.takeErrors();
      expect(reports, hasLength(2));
      expect(reports.last.exception, duplicateOf([k1]));
      expect(keyed(k1), hasLength(1));
      expect(keyed(k2), hasLength(1));
      expect(log, isEmpty);
      expect(owner.needsFlush, isFalse);
    });

    test('leave the first without it outside a flush, until the next rebuild '
        'from above, which does not skip it', () {
      final host = elementsWhere(root, (e) => e.component is Host).last;
      host.update(
        Host(taker([_Kept(log, key: k1), _Kept(log, key: k2)]), (_) {}),
      );
      owner.finalizeTree();

      expect(owner.takeErrors(), hasLength(2));
      expect(owner.needsFlush, isFalse);
      expect(keyed(k1), isEmpty);
      expect(keyed(k2), hasLength(1));
      expect(log, ['dispose']);

      log.clear();
      root.markNeedsRebuild();
      owner.flush();
      expect(owner.errors, isEmpty);
      expect(keyed(k1), hasLength(1));
      expect(log, ['init']);
    });
  });

  test('a keyed element on its way to a place whose build threw before it was '
      'reached is unmounted in that flush', () {
    final key = GlobalKey();
    mountHosts(_Kept(log, key: key), const Leaf('b'));
    a.show(const Leaf('a'));
    b.show(
      Node(
        'taker',
        children: [
          const _FailsAtMount(),
          _Kept(log, key: key),
        ],
      ),
    );
    owner.flush();

    expect(owner.takeErrors(), hasLength(1));
    expect(keyed(key), isEmpty);
    expect(log, ['dispose']);
    expect(owner.needsFlush, isFalse);
  });

  group('a key at two places', () {
    test('is not what a failure interrupted in a move', () {
      final key = GlobalKey();
      mountHosts(_Kept(log, key: key), const Leaf('b'));
      // Both places are built, and the new one fails after it took the key.
      b.show(
        Node(
          'taker',
          children: [
            _Kept(log, key: key),
            const _FailsAtMount(),
          ],
        ),
      );
      a.show(const Leaf('a'));
      owner.flush();
      expect(
        owner.takeErrors().single.exception,
        isStateError.having((e) => e.message, 'message', 'mount'),
      );
      owner.flush();
      expect(owner.errors, isEmpty);
    });

    test('makes one report that names both, throws nothing, and is not '
        'reported again', () {
      final key = GlobalKey();
      mountHosts(_Kept(log, key: key), const Leaf('b'));
      final hosts = elementsWhere(root, (e) => e.component is Host);
      b.show(_Kept(log, key: key));
      owner.flush();

      final report = owner.takeErrors().single;
      expect(report.exception, duplicateOf([key]));
      expect(
        (report.exception as StateError).message,
        allOf(
          contains('element ${hosts[0].elementId} '),
          contains('element ${hosts[1].elementId} '),
        ),
      );
      expect(report.context, 'finalizing the tree');
      expect(report.stack, isNotNull);
      expect(report.elements, isEmpty);
      expect(keyed(key), hasLength(1));

      c.show(const Leaf('something else'));
      owner.flush();
      owner.finalizeTree();
      expect(owner.errors, isEmpty);
    });

    test('makes one report with another such key of the same flush', () {
      final k1 = GlobalKey();
      final k2 = GlobalKey();
      mountHosts(_Kept(log, key: k1), _Kept(log, key: k2));
      c.show(
        Node(
          'c',
          children: [
            _Kept(log, key: k1),
            _Kept(log, key: k2),
          ],
        ),
      );
      owner.flush();
      expect(owner.takeErrors().single.exception, duplicateOf([k1, k2]));
    });

    test('found by a parent that reconciles is held there', () {
      final key = GlobalKey();
      mountHosts(const Leaf('a'), const Leaf('b'));
      a.show(_Kept(log, key: key));
      b.show(_Kept(log, key: key));
      owner.flush();
      final report = owner.takeErrors().single;
      expect(report.exception, duplicateOf([key]));
      expect(report.context, startsWith('building Host#'));
      expect(keyed(key), hasLength(1));
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        hasLength(1),
      );
    });

    test('left by a root mount is reported by its finalize, and the root is '
        'mounted', () {
      final key = GlobalKey();
      root = owner.mountRoot(
        _TwoSlots(_Kept(log, key: key), _Kept(log, key: key)),
      );
      final report = owner.takeErrors().single;
      expect(report.exception, duplicateOf([key]));
      expect(report.context, 'finalizing the tree');
      expect(owner.hasRoot, isTrue);
      expect(root.active, isTrue);
      expect(keyed(key), hasLength(1));
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        isEmpty,
      );
    });

    test('found by a parent that a root mount builds is held there', () {
      final key = GlobalKey();
      root = owner.mountRoot(
        Node(
          'root',
          children: [
            Node('one', children: [_Kept(log, key: key)]),
            _Part(() => _Other(key: key)),
          ],
        ),
      );
      final report = owner.takeErrors().single;
      expect(report.exception, duplicateOf([key]));
      expect(report.context, startsWith('building _Part#'));
      expect(owner.hasRoot, isTrue);
      expect(keyed(key), hasLength(1));
    });
  });

  test('a root mount gives a parent its child back when the place that took '
      'it has let it go', () {
    final key = GlobalKey();
    root = owner.mountRoot(
      _TwoSlots(_Kept(log, key: key), _Kept(log, key: key), keepsSecond: false),
    );
    expect(owner.errors, isEmpty);
    expect(parentOfKeyed(key), same(root));
    expect(log, ['init']);
    expect(owner.needsFlush, isFalse);
  });

  group('finalizeTree called while an element is dirty', () {
    test('gives a robbed parent its child back, builds no other dirty '
        'element, and unmounts nothing', () {
      final key = GlobalKey();
      var builds = 0;
      mountHosts(
        _Kept(log, key: key),
        const Leaf('b'),
        _Part(() {
          builds++;
          return const Leaf('c');
        }),
      );
      final element = keyed(key).single;
      final hostA = parentOfKeyed(key)!;
      final hosts = elementsWhere(root, (e) => e.component is Host);
      final part = elementsWhere(root, (e) => e.component is _Part).single;
      part.markNeedsRebuild();
      final dropped = <Element>[];
      hosts[1].visitChildren(dropped.add);
      builds = 0;

      // A reconcile outside a flush: the taker fails and is dropped.
      hosts[1].update(
        Host(
          Node(
            't',
            children: [
              _Kept(log, key: key),
              const _FailsAtMount(),
            ],
          ),
          (_) {},
        ),
      );
      expect(keyed(key), isEmpty);
      owner.finalizeTree();

      expect(owner.takeErrors(), hasLength(1));
      expect(keyed(key).single, same(element));
      expect(parentOfKeyed(key), same(hostA));
      expect(builds, 0);
      expect(part.dirty, isTrue);
      expect(dropped.single.mounted, isTrue);
      expect(owner.needsFlush, isTrue);

      owner.flush();
      expect(builds, 1);
      expect(dropped.single.mounted, isFalse);
      expect(log, isEmpty);
    });
  });
}

/// Mounts [first] and then [second], in two slots of its own. Without
/// [keepsSecond] it lets the second go again before its mount is over. Its
/// rebuilds reconcile only [first].
class _TwoSlots extends Component {
  const _TwoSlots(this.first, this.second, {this.keepsSecond = true});
  final Component first;
  final Component second;
  final bool keepsSecond;
  @override
  Element createElement() => _TwoSlotsElement(this);
}

class _TwoSlotsElement extends Element {
  _TwoSlotsElement(_TwoSlots super.component);
  Element? _first;
  Element? _second;
  _TwoSlots get _slots => component as _TwoSlots;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
    _second = updateChild(null, _slots.second, 1);
    if (!_slots.keepsSecond) _second = updateChild(_second, null, 1);
  }

  @override
  void performRebuild() => _first = updateChild(_first, _slots.first, 0);

  @override
  void visitChildren(void Function(Element child) visitor) {
    if (_first case final child?) visitor(child);
    if (_second case final child?) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_first, child)) _first = null;
    if (identical(_second, child)) _second = null;
    super.forgetChild(child);
  }
}
