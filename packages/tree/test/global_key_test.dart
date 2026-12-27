// A component with a GlobalKey keeps its element, its state and its subtree
// when it moves to another parent in one flush.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

final class _Config {
  const _Config(this.name);
  final String name;
}

/// A stateful component that records every lifecycle call into [log], and
/// the configuration it watches.
final class _Tracked extends StatefulComponent {
  const _Tracked(this.log, {this.child = const Leaf('leaf'), super.key});

  final List<String> log;
  final Component child;

  @override
  State<_Tracked> createState() => _TrackedState();
}

final class _TrackedState extends State<_Tracked> {
  _Config? config;

  @override
  void initState() => component.log.add('initState');

  @override
  void didChangeDependencies() {
    config = context.watch<_Config?>();
    component.log.add('didChangeDependencies ${config?.name}');
  }

  @override
  void deactivate() => component.log.add('deactivate');

  @override
  void activate() => component.log.add('activate');

  @override
  Component build(BuildContext context) {
    component.log.add('build ${config?.name}');
    return component.child;
  }

  @override
  void dispose() => component.log.add('dispose');
}

/// Rebuilds to whatever [describe] returns; [show] swaps it.
final class _Host extends StatefulComponent {
  const _Host(this.describe, this.onCreate, {super.key});

  final Component Function() describe;
  final void Function(_HostState state) onCreate;

  @override
  State<_Host> createState() {
    final state = _HostState();
    onCreate(state);
    return state;
  }
}

final class _HostState extends State<_Host> {
  Component Function()? _describe;

  void show(Component Function() describe) =>
      setState(() => _describe = describe);

  @override
  Component build(BuildContext context) => (_describe ?? component.describe)();
}

/// Two named places, each under its own provider of [_Config].
Component _places({Component? left, Component? right}) => Node(
  'root',
  children: [
    Provider<_Config>.value(
      value: const _Config('left'),
      key: const ValueKey('left'),
      child: Node('left', children: [?left]),
    ),
    Provider<_Config>.value(
      value: const _Config('right'),
      key: const ValueKey('right'),
      child: Node('right', children: [?right]),
    ),
  ],
);

Element _find(Element root, bool Function(Element element) test) {
  Element? found;
  void walk(Element element) {
    if (found != null) return;
    if (test(element)) {
      found = element;
      return;
    }
    element.visitChildren(walk);
  }

  walk(root);
  return found!;
}

StatefulElement _tracked(Element root) =>
    _find(root, (e) => e.component is _Tracked) as StatefulElement;

String _place(Element root, Element element) {
  String? place;
  void walk(Element e, String? under) {
    final component = e.component;
    final here = component is Node ? component.name : under;
    if (identical(e, element)) place = under;
    e.visitChildren((child) => walk(child, here));
  }

  walk(root, null);
  return place!;
}

void main() {
  late RecordingBuildOwner owner;
  late _HostState host;
  late List<String> log;

  Element mount(Component Function() describe) =>
      owner.mountRoot(_Host(describe, (state) => host = state));

  setUp(() {
    owner = RecordingBuildOwner();
    log = [];
  });
  tearDown(() => owner.dispose());

  group('a component moved by its GlobalKey', () {
    final key = GlobalKey(debugLabel: 'tracked');

    for (final (name, from, to) in [
      ('the old place is dropped before the new one is built', true, false),
      ('the new place is built before the old one is dropped', false, true),
    ]) {
      test('keeps its element and its state: $name', () {
        // The root reconciles 'left' before 'right'. Moving right to left
        // builds the new place first; moving left to right drops the old
        // place first.
        Component at(bool left) => left
            ? _places(left: _Tracked(log, key: key))
            : _places(right: _Tracked(log, key: key));

        final root = mount(() => at(from));
        final element = _tracked(root);
        // ignore: invalid_use_of_protected_member
        final state = element.state;
        final id = element.elementId;
        expect(_place(root, element), from ? 'left' : 'right');
        log.clear();

        host.show(() => at(to));
        owner.flush();

        final moved = _tracked(root);
        expect(moved, same(element));
        // ignore: invalid_use_of_protected_member
        expect(moved.state, same(state));
        expect(moved.elementId, id);
        expect(moved.active, isTrue);
        expect(_place(root, moved), to ? 'left' : 'right');
        expect(log.where((e) => e == 'initState'), isEmpty);
        expect(log.where((e) => e == 'dispose'), isEmpty);
        expect(log.where((e) => e == 'deactivate'), hasLength(1));
        expect(log.where((e) => e == 'activate'), hasLength(1));
        expect(log.indexOf('deactivate'), lessThan(log.indexOf('activate')));
      });
    }

    test('reads the provider above its new place, and '
        'didChangeDependencies runs once', () {
      final root = mount(() => _places(left: _Tracked(log, key: key)));
      expect(log, ['initState', 'didChangeDependencies left', 'build left']);
      log.clear();

      host.show(() => _places(right: _Tracked(log, key: key)));
      owner.flush();

      expect(log, [
        'deactivate',
        'activate',
        'didChangeDependencies right',
        'build right',
      ]);
      // ignore: invalid_use_of_protected_member
      final state = _tracked(root).state as _TrackedState;
      expect(state.config!.name, 'right');
    });

    test('takes its subtree with it: a descendant state is not disposed and '
        'rebuilds against the new place', () {
      final inner = <String>[];
      Component subtree() => _Tracked(
        log,
        key: key,
        child: Node('inner', children: [_Tracked(inner)]),
      );
      final root = mount(() => _places(left: subtree()));
      final innerElement = _find(
        root,
        (e) =>
            e.component is _Tracked && (e.component as _Tracked).log == inner,
      );
      final depthBefore = innerElement.depth;
      inner.clear();

      host.show(() => _places(right: Node('deeper', children: [subtree()])));
      owner.flush();

      expect(inner, [
        'deactivate',
        'activate',
        'didChangeDependencies right',
        'build right',
      ]);
      expect(innerElement.active, isTrue);
      expect(innerElement.depth, depthBefore + 1);
    });

    test('builds parent before child at its new depth when both were dirty '
        'as they moved', () {
      final order = <String>[];
      late _HostState outer;
      late _HostState innerHost;
      Component subtree() => _Host(key: key, () {
        order.add('outer');
        return Node(
          'mid',
          children: [
            _Host(() {
              order.add('inner');
              return const Leaf('x');
            }, (state) => innerHost = state),
          ],
        );
      }, (state) => outer = state);

      mount(() => _places(left: subtree()));
      order.clear();

      // Both dirty, then moved three levels deeper in the same flush.
      innerHost.show(() {
        order.add('inner');
        return const Leaf('y');
      });
      outer.show(() {
        order.add('outer');
        return Node(
          'mid',
          children: [
            _Host(() {
              order.add('inner');
              return const Leaf('y');
            }, (state) => innerHost = state),
          ],
        );
      });
      host.show(
        () => _places(
          right: Node(
            'a',
            children: [
              Node('b', children: [subtree()]),
            ],
          ),
        ),
      );
      owner.flush();

      expect(order.first, 'outer');
      expect(order, contains('inner'));
      expect(order.indexOf('outer'), lessThan(order.indexOf('inner')));
    });

    test('is not built while it is inactive', () {
      late _HostState keyed;
      var builds = 0;
      Component subtree() => _Host(key: key, () {
        builds++;
        return const Leaf('x');
      }, (state) => keyed = state);

      mount(() => _places(left: subtree()));
      builds = 0;

      // Dirty and dropped in one flush: it must not build, and it is
      // unmounted when the flush ends.
      keyed.show(() {
        builds++;
        return const Leaf('y');
      });
      host.show(() => _places());
      owner.flush();

      expect(builds, 0);
    });
  });

  group('a GlobalKey that nobody takes', () {
    test('is unmounted at the end of the flush, and its key is free', () {
      final key = GlobalKey();
      final root = mount(() => _places(left: _Tracked(log, key: key)));
      final first = _tracked(root);
      log.clear();

      host.show(() => _places());
      owner.flush();
      expect(first.mounted, isFalse);
      expect(log, ['deactivate', 'dispose']);
      log.clear();

      host.show(() => _places(right: _Tracked(log, key: key)));
      owner.flush();
      final second = _tracked(root);
      expect(second, isNot(same(first)));
      expect(log, ['initState', 'didChangeDependencies right', 'build right']);
    });
  });

  group('a GlobalKey whose component changed type', () {
    test('is not taken: a new element is created and the old one is '
        'unmounted at the end of the flush', () {
      final key = GlobalKey();
      final root = mount(() => _places(left: _Tracked(log, key: key)));
      final old = _tracked(root);
      log.clear();

      host.show(() => _places(right: Leaf('other', key: key)));
      owner.flush();

      expect(old.mounted, isFalse);
      expect(log, ['deactivate', 'dispose']);
      final leaf = _find(root, (e) => e.component.key == key);
      expect(leaf, isA<LeafElement>());
      expect(leaf.active, isTrue);
    });
  });

  group('one GlobalKey at two places', () {
    // Runs [call], which reports one key at two places by [name], and finds
    // nothing more to say of it in the next flush.
    void expectReported(String name, void Function() call) {
      call();
      expect(
        owner.takeErrors().single.exception,
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('Duplicate GlobalKey'), contains(name)),
        ),
      );
      owner.flush();
      expect(owner.errors, isEmpty);
    }

    test('is reported at mount by name, and the root is mounted', () {
      final key = GlobalKey(debugLabel: 'twice');
      expectReported(
        'twice',
        () => owner.mountRoot(
          _places(
            left: _Tracked(log, key: key),
            right: _Tracked(log, key: key),
          ),
        ),
      );
      expect(owner.hasRoot, isTrue);
    });

    test('is reported by the flush in which a second place appears', () {
      const key = GlobalValueKey('twice');
      mount(() => _places(left: _Tracked(log, key: key)));

      host.show(
        () => _places(
          left: _Tracked(log, key: key),
          right: _Tracked(log, key: key),
        ),
      );
      expectReported("'twice'", owner.flush);
    });

    test('is reported when the old place is not rebuilt and still declares '
        'it', () {
      const key = GlobalValueKey('held');
      // The same instance on both builds: the identical-skip leaves this
      // subtree, which declares the key, unbuilt.
      final kept = Node(
        'kept',
        key: const ValueKey('kept'),
        children: [_Tracked(log, key: key)],
      );
      mount(() => Node('root', children: [kept, const Node('other')]));

      host.show(
        () => Node(
          'root',
          children: [
            kept,
            Node('other', children: [_Tracked(log, key: key)]),
          ],
        ),
      );
      expectReported("'held'", owner.flush);
    });

    test('a component cannot be moved under itself', () {
      const key = GlobalValueKey('self');
      mount(() => _places(left: _Tracked(log, key: key)));

      host.show(
        () => _places(
          left: _Tracked(
            log,
            key: key,
            child: Node('in', children: [_Tracked(log, key: key)]),
          ),
        ),
      );
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
    });
  });

  group('a moved provider', () {
    test('keeps its created value, and a watcher beneath it keeps reading '
        'it', () {
      const key = GlobalValueKey('provider');
      final events = <String>[];
      Component provider() => Provider<_Config>(
        key: key,
        create: (_) {
          events.add('create');
          return const _Config('owned');
        },
        dispose: (_) => events.add('dispose'),
        child: _Tracked(log),
      );
      final root = mount(
        () => Node(
          'root',
          children: [
            Node('left', children: [provider()]),
            const Node('right'),
          ],
        ),
      );
      log.clear();

      host.show(
        () => Node(
          'root',
          children: [
            const Node('left'),
            Node('right', children: [provider()]),
          ],
        ),
      );
      owner.flush();

      expect(events, ['create']);
      // ignore: invalid_use_of_protected_member
      final state = _tracked(root).state as _TrackedState;
      expect(state.config!.name, 'owned');
      expect(log, contains('didChangeDependencies owned'));
      expect(log, isNot(contains('dispose')));

      owner.unmountRoot();
      expect(events, ['create', 'dispose']);
    });
  });

  group('an element that owns children without forgetChild', () {
    test('is named when a child is taken from it', () {
      const key = GlobalValueKey('taken');
      mount(
        () => Node(
          'root',
          children: [
            const Node('left'),
            _Forgetful([_Tracked(log, key: key)]),
          ],
        ),
      );

      // 'left' is reconciled first and takes the key while the forgetful
      // element still holds the child.
      host.show(
        () => Node(
          'root',
          children: [
            Node('left', children: [_Tracked(log, key: key)]),
            const _Forgetful([]),
          ],
        ),
      );
      owner.flush();
      expect(
        owner.takeErrors().single.exception,
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('must override forgetChild()'),
        ),
      );
    });
  });
}

/// Owns children and does not override forgetChild.
final class _Forgetful extends Component {
  const _Forgetful(this.children);
  final List<Component> children;

  @override
  _ForgetfulElement createElement() => _ForgetfulElement(this);
}

final class _ForgetfulElement extends Element {
  _ForgetfulElement(_Forgetful super.component);

  List<Element> _children = const [];

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    performRebuild();
  }

  @override
  void performRebuild() {
    _children = updateChildren(_children, (component as _Forgetful).children);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    _children.forEach(visitor);
  }
}
