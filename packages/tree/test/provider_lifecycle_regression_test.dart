import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

const _g = GlobalValueKey<String>('g');

class _V {
  _V(this.name);
  final String name;
  int kills = 0;
  bool get dead => kills > 0;
  void kill() => kills++;
}

/// A State whose hooks are callbacks.
class _Probe extends StatefulComponent {
  const _Probe({this.onDependencies, this.onDispose});
  final void Function(BuildContext context)? onDependencies;
  final void Function()? onDispose;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void didChangeDependencies() => component.onDependencies?.call(context);
  @override
  void dispose() => component.onDispose?.call();
  @override
  Component build(BuildContext context) => const Leaf('probe');
}

/// Throws `StateError('bomb')` from `initState`, so no element between it and
/// the one above holds the error.
class _InitBomb extends StatefulComponent {
  const _InitBomb();
  @override
  State<_InitBomb> createState() => _InitBombState();
}

class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');
  @override
  Component build(BuildContext context) => const Leaf('never');
}

class _Fn extends StatelessComponent {
  const _Fn(this.fn);
  final Component Function(BuildContext context) fn;
  @override
  Component build(BuildContext context) => fn(context);
}

class _Hook extends HookComponent {
  const _Hook(this.fn);
  final Component Function(HookBuildContext context) fn;
  @override
  Component build(HookBuildContext context) => fn(context);
}

/// Logs `init` and `dispose` under [name].
class _Logged extends StatefulComponent {
  const _Logged(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  State<_Logged> createState() => _LoggedState();
}

class _LoggedState extends State<_Logged> {
  @override
  void initState() => component.log.add('init ${component.name}');
  @override
  Component build(BuildContext context) => const Leaf('logged');
  @override
  void dispose() => component.log.add('dispose ${component.name}');
}

/// A notifier the tree drives, which logs its disposal.
class _Located extends StateNotifier<int> with LocatorMixin {
  _Located(this.log) : super(0);
  final List<String> log;
  @override
  void dispose() {
    log.add('dispose notifier');
    super.dispose();
  }
}

void main() {
  group('a ProxyProvider that loses its input and finds it again', () {
    late List<_V> made;
    late List<_V?> previous;
    // Whether the first value was live in each build of the watcher.
    late List<bool> firstLive;
    _V? watched;

    setUp(() {
      made = [];
      previous = [];
      firstLive = [];
      watched = null;
    });

    _V makeNew() {
      final value = _V('v${made.length + 1}');
      made.add(value);
      return value;
    }

    // The place without a String comes first, so that a move back to the place
    // under the provider drops the old position before it builds the new one.
    Component tree({
      required bool under,
      Component? extra,
      _V Function()? make,
      _V Function()? create,
    }) {
      final proxy = ProxyProvider<String, _V>(
        key: _g,
        create: create == null ? null : (_) => create(),
        update: (_, _, last) {
          previous.add(last);
          return (make ?? makeNew)();
        },
        dispose: (v) => v.kill(),
        child: _Fn((context) {
          watched = context.watch<_V?>();
          if (made.isNotEmpty) firstLive.add(!made.first.dead);
          return const Leaf('w');
        }),
      );
      return Node(
        'root',
        children: [
          Node('b', children: [if (!under) proxy]),
          Provider<String>.value(
            value: 's',
            child: Node('a', children: [if (under) proxy]),
          ),
          ?extra,
        ],
      );
    }

    // After the flush that finished: a second value took the place of the
    // first, and the one the proxy provides is the only one not disposed.
    void expectOnlyCurrentAlive(BuildOwner owner) {
      expect(previous, [null, null]);
      expect(made, hasLength(2));
      expect(made.first.dead, isTrue);
      expect(watched, same(made.last));
      expect(made.where((v) => !v.dead), [same(watched)]);
      owner.unmountRoot();
      expect([for (final v in made) v.kills], [1, 1]);
    }

    test('across a flush in which a build failed makes a new value, and the '
        'first is disposed when that flush has ended', () {
      late HostState host;
      final owner = RecordingBuildOwner()
        ..mountRoot(Host(tree(under: true), (s) => host = s));
      host.show(tree(under: false, extra: const Bomb()));
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(watched, isNull);
      expect(made.single.kills, 1);
      expect(firstLive, [true, true], reason: 'live until the flush ended');
      host.show(tree(under: true));
      owner.flush();
      expect(owner.errors, isEmpty);
      expectOnlyCurrentAlive(owner);
    });

    test('before one finalize makes a new value, and the first is disposed '
        'when the flush has ended', () {
      final owner = BuildOwner();
      final root = owner.mountRoot(tree(under: true));
      root.update(tree(under: false));
      expect(watched, isNull);
      root.update(tree(under: true));
      expect(made, hasLength(2));
      expect(made.first.dead, isFalse);
      expect(firstLive, everyElement(isTrue));
      // The watcher is dirty, so finalizeTree() would wait for this flush.
      owner.flush();
      expectOnlyCurrentAlive(owner);
    });

    test('and whose update returns the identical value keeps it', () {
      final only = _V('only');
      final owner = BuildOwner();
      Component place({required bool under}) =>
          tree(under: under, make: () => only);
      final root = owner.mountRoot(place(under: true));
      root.update(place(under: false));
      expect(watched, isNull);
      root.update(place(under: true));
      owner.flush();
      expect(previous, [null, null]);
      expect(watched, same(only));
      expect(only.kills, 0);
      owner.unmountRoot();
      expect(only.kills, 1);
    });

    // The first update provides [seed], the created value, which is then lost
    // and, by the call returned, made again before its disposal has run.
    // [second] is the second update.
    (RecordingBuildOwner, void Function() find) loseCreated(
      _V seed,
      _V Function() second,
    ) {
      Component place({required bool under}) => tree(
        under: under,
        create: () => seed,
        make: () => previous.length == 1 ? seed : second(),
      );
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(place(under: true));
      expect(watched, same(seed));
      root.update(place(under: false));
      expect(watched, isNull);
      return (owner, () => root.update(place(under: true)));
    }

    test('and whose create returns the lost value again disposes it once, '
        'when the flush has ended', () {
      final seed = _V('seed');
      final (owner, find) = loseCreated(seed, makeNew);
      find();
      expect(owner.errors, isEmpty);
      expect(previous, [same(seed), same(seed)]);
      expect(seed.kills, 0, reason: 'a state may keep it until the flush ends');
      owner.flush();
      expect(seed.kills, 1);
      expect(watched, same(made.single));
      owner.unmountRoot();
      expect([seed.kills, made.single.kills], [1, 1]);
    });

    test('and whose create returns the lost value again disposes it once when '
        'no update takes it before the unmount', () {
      final seed = _V('seed');
      final (owner, find) = loseCreated(seed, () => throw StateError('update'));
      // The proxy holds the error, and the next call to the owner reports it.
      find();
      expect(previous, [same(seed), same(seed)]);
      expect(seed.kills, 0);
      owner.unmountRoot();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(seed.kills, 1);
    });
  });

  group('a ProxyProvider whose create returns the lost value again and whose '
      'update then throws', () {
    late List<_V> made;
    late List<_V?> previous;
    _V? watched;
    // What the update returns on 3, when it is not the previous value.
    _V? onThree;

    setUp(() {
      made = [];
      previous = [];
      watched = null;
      onThree = null;
    });

    // Takes the input through 1, null and 2 before one flush, and flushes.
    (RecordingBuildOwner, void Function(int? input) show) failAtTwo(
      _V Function() create,
    ) {
      Component tree(int? input) => Provider<int?>.value(
        value: input,
        child: ProxyProvider<int, _V>(
          create: (_) {
            final value = create();
            made.add(value);
            return value;
          },
          update: (_, input, last) {
            previous.add(last);
            if (input == 2) throw StateError('update');
            return (input == 3 ? onThree : null) ?? last!;
          },
          dispose: (v) => v.kill(),
          child: _Fn((context) {
            watched = context.watch<_V?>();
            return const Leaf('w');
          }),
        ),
      );
      final owner = RecordingBuildOwner();
      final root = owner.mountRoot(tree(1));
      root.update(tree(null));
      root.update(tree(2));
      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(made, hasLength(2));
      expect(previous, [same(made.first), same(made.last)]);
      return (owner, (input) => root.update(tree(input)));
    }

    test('keeps it live across the flush, without a retry, for the next '
        'update, and disposes it once at unmount', () {
      final seed = _V('seed');
      final (owner, show) = failAtTwo(() => seed);
      expect(seed.kills, 0);
      owner.flush();
      expect(owner.errors, isEmpty);
      expect(previous, hasLength(2));
      expect(seed.kills, 0);
      show(3);
      expect(previous.last, same(seed));
      expect(seed.kills, 0);
      owner.flush();
      expect(owner.errors, isEmpty);
      expect(watched, same(seed));
      expect(made, hasLength(2));
      expect(seed.kills, 0);
      owner.unmountRoot();
      expect(seed.kills, 1);
    });

    test('disposes it once at an unmount right after that flush', () {
      final seed = _V('seed');
      final (owner, _) = failAtTwo(() => seed);
      owner.unmountRoot();
      expect(seed.kills, 1);
    });

    test('disposes it at once when the next update returns another value', () {
      final seed = _V('seed');
      final other = onThree = _V('other');
      final (owner, show) = failAtTwo(() => seed);
      expect(seed.kills, 0);
      show(3);
      expect(previous.last, same(seed));
      expect(seed.kills, 1);
      owner.flush();
      expect(watched, same(other));
      owner.unmountRoot();
      expect([seed.kills, other.kills], [1, 1]);
    });

    test('disposes a lost value that create did not return again once, when '
        'the flush has ended', () {
      final (owner, _) = failAtTwo(() => _V('v${made.length + 1}'));
      expect([for (final v in made) v.kills], [1, 0]);
      owner.unmountRoot();
      expect([for (final v in made) v.kills], [1, 1]);
    });
  });

  test('a State dropped in the flush that replaces a proxy value disposes '
      'with a live handle', () {
    var n = 0;
    _V? handle;
    bool? deadAtDispose;
    Component tree(String s, {required bool show}) => Provider<String>.value(
      value: s,
      child: ProxyProvider<String, _V>(
        update: (_, _, _) => _V('v${++n}'),
        dispose: (v) => v.kill(),
        child: Node(
          'box',
          children: [
            if (show)
              _Probe(
                onDependencies: (context) => handle = context.watch<_V>(),
                onDispose: () => deadAtDispose = handle!.dead,
              ),
          ],
        ),
      ),
    );
    late HostState host;
    final owner = BuildOwner()
      ..mountRoot(Host(tree('1', show: true), (s) => host = s));
    host.show(tree('2', show: false));
    owner.flush();

    expect(n, 2);
    expect(deadAtDispose, isFalse);
    // The replaced value is disposed once the flush is over.
    expect(handle!.dead, isTrue);
  });

  group('a pending useEffect', () {
    var ran = 0;
    // Where the effect's element is: under 'a', under 'b', or nowhere.
    Component tree(String? under) {
      final hook = Node(
        'm',
        key: _g,
        children: [
          _Hook((context) {
            context.useEffect(() {
              ran++;
              context.read<String>();
              return null;
            }, const []);
            return const Leaf('h');
          }),
        ],
      );
      return Provider<String>.value(
        value: 's',
        child: Node(
          'root',
          children: [
            Node('a', children: [if (under == 'a') hook]),
            Node('b', children: [if (under == 'b') hook]),
          ],
        ),
      );
    }

    setUp(() => ran = 0);

    test('does not run on a dropped element', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final owner = BuildOwner();
        owner.onNeedsFlush = () => scheduleMicrotask(owner.flush);
        final root = owner.mountRoot(tree('a'));
        // Dropped before the effect's microtask has run.
        root.update(tree(null));
        await Future<void>.delayed(Duration.zero);
      }, (error, _) => errors.add(error));
      expect(errors, isEmpty);
      expect(ran, 0);
    });

    test('runs once after its element is taken back', () async {
      final owner = BuildOwner();
      final root = owner.mountRoot(tree('a'));
      root.update(tree(null));
      // The effect's microtask finds the element out of the tree.
      await Future<void>.delayed(Duration.zero);
      expect(ran, 0);

      root.update(tree('b'));
      await Future<void>.delayed(Duration.zero);
      expect(ran, 1);
      owner.finalizeTree();
      await Future<void>.delayed(Duration.zero);
      expect(ran, 1);
    });
  });

  test('a move of a provider with its watcher runs didChangeDependencies '
      'once', () async {
    var calls = 0;
    final moved = Provider<String>.value(
      value: 's',
      key: _g,
      child: _Probe(
        onDependencies: (context) {
          context.watch<String>();
          calls++;
        },
      ),
    );
    Component tree({required bool first}) => Node(
      'root',
      children: [
        Node('a', children: [if (first) moved]),
        Node('b', children: [if (!first) moved]),
      ],
    );
    late HostState host;
    final owner = BuildOwner()
      ..mountRoot(Host(tree(first: true), (s) => host = s));
    expect(calls, 1);
    host.show(tree(first: false));
    owner.flush();
    expect(calls, 2);
    // Nothing arrives later, in a microtask either.
    await Future<void>.delayed(Duration.zero);
    owner.flush();
    expect(calls, 2);
  });

  test('a failed mountRoot disposes a proxy value replaced during the '
      'mount', () {
    final disposed = <String>[];
    expect(
      () => BuildOwner().mountRoot(
        Node(
          'root',
          children: [
            Provider<int>.value(
              value: 1,
              child: ProxyProvider<int, _V>(
                create: (_) => _V('seed'),
                update: (_, value, _) => _V('v$value'),
                dispose: (v) => disposed.add(v.name),
                child: const Leaf('l'),
              ),
            ),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(disposed, unorderedEquals(['seed', 'v1']));
  });

  test('a proxy value replaced by a direct update is live in '
      'didChangeDependencies when finalizeTree runs before the flush', () {
    final log = <String>[];
    _V? kept;
    // One instance, so the update does not rebuild it by itself.
    final kid = _Probe(
      onDependencies: (context) {
        final old = kept;
        if (old != null) log.add('${old.name} disposed=${old.dead}');
        kept = context.watch<_V>();
      },
    );
    Component tree(int n) => Provider<int>.value(
      value: n,
      child: ProxyProvider<int, _V>(
        update: (_, value, _) => _V('v$value'),
        dispose: (v) => v.kill(),
        child: kid,
      ),
    );
    final owner = BuildOwner();
    final root = owner.mountRoot(tree(1));
    root.update(tree(2));
    owner.finalizeTree();
    owner.flush();
    expect(log, ['v1 disposed=false']);
  });

  test('a failed mount disposes a created LocatorMixin notifier exactly once, '
      'after the states beneath it', () {
    final log = <String>[];
    final owner = BuildOwner();
    expect(
      () => owner.mountRoot(
        Node(
          'root',
          children: [
            StateNotifierProvider<_Located, int>(
              create: (_) => _Located(log),
              child: Node('n', children: [_Logged('s', log)]),
            ),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(log, ['init s', 'dispose s', 'dispose notifier']);
    owner.dispose();
    expect(log, ['init s', 'dispose s', 'dispose notifier']);
  });

  test('replaced values of chained proxies are disposed inner before '
      'outer', () {
    final log = <String>[];
    Component tree(int n) => Provider<int>.value(
      value: n,
      child: Nest(
        children: [
          ProxyProvider<int, _V>(
            update: (_, value, _) => _V('outer$value'),
            dispose: (v) {
              v.kill();
              log.add(v.name);
            },
          ),
          ProxyProvider<_V, List<_V>>(
            update: (_, value, _) => [value],
            dispose: (l) => log.add(
              'inner(${l.single.name}) outer disposed=${l.single.dead}',
            ),
          ),
        ],
        child: const Leaf('l'),
      ),
    );
    late HostState host;
    final owner = BuildOwner()..mountRoot(Host(tree(1), (s) => host = s));
    host.show(tree(2));
    owner.flush();
    expect(log, ['inner(outer1) outer disposed=false', 'outer1']);
  });

  group('a value outlives what was moved away from its provider:', () {
    late List<String> log;
    late RecordingBuildOwner owner;
    late Element root;
    // One switch for each listener that can be made to fail its refresh.
    late _Switch fails;
    // The slots of the tree, and what each holds now.
    late Map<String, List<Component>> slots;

    setUp(() {
      log = [];
      owner = RecordingBuildOwner();
      fails = _Switch();
      slots = {};
    });

    Component listener<T extends _Service>(
      String name, {
      _Switch? switchedBy,
    }) => _Listener<T>(
      name,
      log,
      switchedBy ?? fails,
      key: GlobalValueKey<String>(name),
    );

    // The slots 'shallow', 'side', 'deep' and 'far' are always there. The
    // number of nodes above each says how deep what it holds stands.
    Component slot(String name) => Node(name, children: slots[name] ?? []);
    Component tree() => Node(
      'root',
      children: [
        slot('shallow'),
        slot('side'),
        Node('d1', children: [slot('deep')]),
        Node(
          'f1',
          children: [
            Node('f2', children: [slot('far')]),
          ],
        ),
      ],
    );

    void mount(Map<String, List<Component>> holding) {
      slots = holding;
      root = owner.mountRoot(tree());
      log.clear();
    }

    // One direct update of the root, after which the slots hold [changed].
    void show(Map<String, List<Component>> changed) {
      slots = {...slots, ...changed};
      root.update(tree());
    }

    // One direct update of the node named [name] alone.
    void showIn(String name, List<Component> children) {
      final node = elementsWhere(root, (e) {
        final component = e.component;
        return component is Node && component.name == name;
      }).single;
      node.update(Node(name, children: children));
    }

    Element elementOf<C extends Component>() =>
        elementsWhere(root, (e) => e.component is C).single;

    List<Object> reported() => [
      for (final report in owner.takeErrors()) report.exception,
    ];

    Component outer(_Service service, Component child) => Provider<_Outer>(
      create: (_) => service as _Outer,
      dispose: (s) => s.close(),
      child: child,
    );

    // An inner service made with `read`, so that no dependency shows what it
    // was made from.
    Component inner(_Inner Function(_Outer used) make, Component child) =>
        Provider<_Inner>(
          create: (context) => make(context.read<_Outer>()),
          dispose: (s) => s.close(),
          child: child,
        );

    test('a listener moved out and dropped before the flush cleans up '
        'first', () {
      final service = _Outer('outer', log);
      final moved = listener<_Outer>('l');
      mount({
        'deep': [
          outer(service, Node('p', children: [moved])),
        ],
      });
      show({
        'shallow': [moved],
        'deep': [],
      });
      show({'shallow': []});
      owner.flush();
      expect(log, ['cleanup l, closes=0', 'close outer']);
      expect(service.closes, 1);
      expect(owner.errors, isEmpty);
    });

    test('a listener moved out, then finalizeTree and the disposal of the '
        'binding, cleans up first', () {
      final service = _Outer('outer', log);
      final moved = listener<_Outer>('l');
      slots = {
        'deep': [
          outer(service, Node('p', children: [moved])),
        ],
      };
      final binding = TreeBinding(owner: owner)..attachRoot(tree());
      root = binding.rootElement!;
      log.clear();
      show({
        'shallow': [moved],
        'deep': [],
      });
      owner.finalizeTree();
      expect(log, isEmpty);
      binding.dispose();
      expect(log, ['cleanup l, closes=0', 'close outer']);
      expect(service.closes, 1);
      expect(owner.errors, isEmpty);
    });

    test('a surviving listener takes the service of its new place, and the '
        'old one closes once in that flush', () {
      final old = _Outer('old', log);
      final next = _Outer('new', log);
      final moved = listener<_Outer>('l');
      mount({
        'shallow': [outer(next, const Node('q'))],
        'deep': [
          outer(old, Node('p', children: [moved])),
        ],
      });
      show({
        'shallow': [
          outer(next, Node('q', children: [moved])),
        ],
        'deep': [],
      });
      owner.flush();
      expect(log, ['took new', 'close old']);
      expect([old.closes, next.closes], [1, 0]);
      expect(owner.errors, isEmpty);
    });

    test('nested services that nothing was moved out of close child before '
        'parent in one flush', () {
      mount({
        'deep': [
          outer(
            _Outer('outer', log),
            inner(
              (used) => _Inner('inner', log),
              Node('p', children: [listener<_Inner>('l')]),
            ),
          ),
        ],
      });
      show({'deep': []});
      owner.flush();
      expect(log, ['cleanup l, closes=0', 'close inner', 'close outer']);
      expect(owner.errors, isEmpty);
    });

    // A provider that depends on the outer one, so that a move of it displaces
    // it, and whose value calls the outer service as it closes.
    final proxyKey = GlobalValueKey<String>('proxy');
    Component proxy(
      Component child, {
      bool Function()? updateThrows,
      bool closeThrows = false,
    }) {
      var made = 0;
      return ProxyProvider<_Outer, _Inner>(
        key: proxyKey,
        update: (_, used, previous) {
          if (updateThrows?.call() ?? false) throw StateError('update');
          if (previous != null && previous.uses.single == used) {
            return previous;
          }
          made++;
          return _Inner(
            'inner$made',
            log,
            uses: [used],
            throws: closeThrows && made == 1,
          );
        },
        dispose: (s) => s.close(),
        child: child,
      );
    }

    test('a moved provider dropped before its refresh holds the older service '
        'until its own waiting value has closed', () {
      final service = _Outer('outer', log);
      final moved = listener<_Inner>('l');
      final provider = proxy(Node('p', children: [moved]));
      mount({
        'deep': [
          outer(service, Node('o', children: [provider])),
        ],
      });
      show({
        'shallow': [provider],
        'deep': [],
      });
      fails.on = true;
      show({
        'shallow': [moved],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      show({'shallow': []});
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'inner1 calls outer, closes=0',
        'close inner1',
        'close outer',
      ]);
      expect(service.closes, 1);
    });

    test('a moved provider that replaces its value closes it before the older '
        'service, both in that flush', () {
      final first = _Outer('outer1', log);
      final second = _Outer('outer2', log);
      final provider = proxy(const Leaf('l'));
      mount({
        'shallow': [outer(second, const Node('q'))],
        'deep': [
          outer(first, Node('o', children: [provider])),
        ],
      });
      show({
        'shallow': [
          outer(second, Node('q', children: [provider])),
        ],
        'deep': [],
      });
      owner.flush();
      expect(log, [
        'inner1 calls outer1, closes=0',
        'close inner1',
        'close outer1',
      ]);
      expect(owner.errors, isEmpty);
    });

    test('a moved provider whose update throws keeps its value and the older '
        'service', () {
      final first = _Outer('outer1', log);
      final second = _Outer('outer2', log);
      var throwing = false;
      final provider = proxy(const Leaf('l'), updateThrows: () => throwing);
      mount({
        'shallow': [outer(second, const Node('q'))],
        'deep': [
          outer(first, Node('o', children: [provider])),
        ],
      });
      throwing = true;
      show({
        'shallow': [
          outer(second, Node('q', children: [provider])),
        ],
        'deep': [],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('q', []);
      owner.flush();
      expect(log, [
        'inner1 calls outer1, closes=0',
        'close inner1',
        'close outer1',
      ]);
    });

    test('a moved provider whose update threw lets go of the older service '
        'when a later rebuild returns', () {
      final first = _Outer('outer1', log);
      final second = _Outer('outer2', log);
      var throwing = false;
      final provider = proxy(const Leaf('l'), updateThrows: () => throwing);
      mount({
        'shallow': [outer(second, const Node('q'))],
        'deep': [
          outer(first, Node('o', children: [provider])),
        ],
      });
      throwing = true;
      show({
        'shallow': [
          outer(second, Node('q', children: [provider])),
        ],
        'deep': [],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      throwing = false;
      elementOf<ProxyProvider<_Outer, _Inner>>().markNeedsRebuild();
      owner.flush();
      expect(log, [
        'inner1 calls outer1, closes=0',
        'close inner1',
        'close outer1',
      ]);
      expect(owner.errors, isEmpty);
    });

    // A provider of the number given, over a proxy that makes the service that
    // is named after it, over the listener.
    Component numbered(int? number, Component child, {int? throwsOnClose}) =>
        Provider<int?>.value(
          value: number,
          child: ProxyProvider<int, _Outer>(
            update: (_, value, previous) => previous?.name == 'v$value'
                ? previous!
                : _Outer('v$value', log, throws: value == throwsOnClose),
            dispose: (s) => s.close(),
            child: Node('p', children: [child]),
          ),
        );

    for (final (verb, next) in [('replaces', 2), ('loses', null)]) {
      // Moves the listener out of the provider of v1, which changes its value
      // in the flush in which the refresh of the listener fails.
      Component moveOutAndChange() {
        final moved = listener<_Outer>('l');
        mount({
          'deep': [numbered(1, moved)],
        });
        fails.on = true;
        show({
          'shallow': [moved],
          'deep': [numbered(next, const Node('none'))],
        });
        owner.flush();
        expect(reported(), [isStateError]);
        expect(log, isEmpty);
        return moved;
      }

      test('a value that a provider $verb stays until the listener is '
          'disposed', () {
        moveOutAndChange();
        show({'shallow': []});
        owner.flush();
        expect(log, ['cleanup l, closes=0', 'close v1']);
        owner.unmountRoot();
        expect(log.where((line) => line == 'close v1'), hasLength(1));
      });

      test('a value that a provider $verb stays until the listener has '
          'refreshed', () {
        final moved = moveOutAndChange();
        fails.on = false;
        elementOf<_Listener<_Outer>>().update(moved);
        owner.flush();
        expect(log, ['took null', 'close v1']);
        owner.unmountRoot();
        expect(log.where((line) => line == 'close v1'), hasLength(1));
      });
    }

    test('a lost value that waited is left to the proxy whose create returned '
        'it again and whose update then threw', () {
      final seed = _Outer('seed', log);
      final moved = listener<_Outer>('l');
      Component provider(int? number, Component child) => Provider<int?>.value(
        value: number,
        child: ProxyProvider<int, _Outer>(
          create: (_) => seed,
          update: (_, value, previous) {
            if (value == 2) throw StateError('update');
            return previous!;
          },
          dispose: (s) => s.close(),
          child: Node('p', children: [child]),
        ),
      );
      mount({
        'deep': [provider(1, moved)],
      });
      fails.on = true;
      show({
        'shallow': [moved],
        'deep': [provider(null, const Node('none'))],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      elementOf<Provider<int?>>().update(provider(2, const Node('none')));
      owner.flush();
      expect(reported(), [isStateError]);
      showIn('shallow', []);
      owner.flush();
      expect(log, ['cleanup l, closes=0']);
      owner.unmountRoot();
      expect(log, ['cleanup l, closes=0', 'close seed']);
    });

    test('a lost value that a proxy took over stays an inner one of the outer '
        'provider it was made beneath, wherever the proxy moved it', () {
      final outerService = _Outer('outer', log);
      final key = GlobalValueKey<String>('taking');
      final moved = listener<_Inner>('l');
      _Inner? seed;
      Component taking() => ProxyProvider<int, _Inner>(
        key: key,
        create: (context) =>
            seed ??= _Inner('seed', log, uses: [context.read<_Outer>()]),
        update: (_, value, previous) {
          if (value == 2) throw StateError('update');
          return previous!;
        },
        dispose: (s) => s.close(),
        child: Node('p', children: [moved]),
      );
      Component numberedAt(int? number, Component child) =>
          Provider<int?>.value(value: number, child: child);
      Component inside(int? number, List<Component> children) => numberedAt(
        number,
        outer(outerService, Node('o', children: children)),
      );
      mount({
        'shallow': [numberedAt(3, const Node('q'))],
        'deep': [
          inside(1, [taking()]),
        ],
      });

      // Lost, made again and thrown at before one flush, which takes it over.
      show({
        'deep': [
          inside(null, [taking()]),
        ],
      });
      show({
        'deep': [
          inside(2, [taking()]),
        ],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(seed!.closes, 0);

      // Provided again, where the outer provider is not above.
      show({
        'shallow': [
          numberedAt(3, Node('q', children: [taking()])),
        ],
        'deep': [inside(2, [])],
      });
      owner.flush();
      expect(owner.errors, isEmpty);
      log.clear();

      fails.on = true;
      show({
        'side': [moved],
      });
      show({
        'shallow': [numberedAt(3, const Node('q'))],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      showIn('side', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'seed calls outer, closes=0',
        'close seed',
        'close outer',
      ]);
      expect(owner.errors, isEmpty);
    });

    // Replaces v1 by v2 and v2 by v3 before one flush, with the listener that
    // took v1 moved out and failing to refresh.
    void replaceTwice({int? throwsOnClose}) {
      final moved = listener<_Outer>('l');
      Component provider(int number) =>
          numbered(number, const Node('none'), throwsOnClose: throwsOnClose);
      mount({
        'deep': [numbered(1, moved, throwsOnClose: throwsOnClose)],
      });
      fails.on = true;
      show({
        'shallow': [moved],
        'deep': [provider(1)],
      });
      elementOf<Provider<int?>>().update(provider(2));
      elementOf<Provider<int?>>().update(provider(3));
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);
      showIn('shallow', []);
      owner.flush();
    }

    test('two values that a provider replaced before one flush close in the '
        'order they would without the listener', () {
      replaceTwice();
      expect(log, ['cleanup l, closes=0', 'close v2', 'close v1']);
      expect(owner.errors, isEmpty);
    });

    test('of two disposals that come free together the first throws: one '
        'report, and the second runs', () {
      replaceTwice(throwsOnClose: 2);
      expect(log, ['cleanup l, closes=0', 'close v2', 'close v1']);
      expect(reported(), [isStateError]);
      expect(owner.needsFlush, isFalse);
    });

    // An outer service, an inner one made from it, and a listener of the inner
    // one, moved out of both by a flush in which its refresh fails.
    Component nested(Component child) => outer(
      _Outer('outer', log),
      Node(
        'o',
        children: [
          inner((used) => _Inner('inner', log, uses: [used]), child),
        ],
      ),
    );

    const nestedOrder = [
      'cleanup l, closes=0',
      'inner calls outer, closes=0',
      'close inner',
      'close outer',
    ];

    test('an outer provider that unmounts waits for the inner disposal that '
        'waits', () {
      final moved = listener<_Inner>('l');
      mount({
        'deep': [
          nested(Node('p', children: [moved])),
        ],
      });
      fails.on = true;
      show({
        'shallow': [moved],
        'deep': [],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      show({'shallow': []});
      owner.flush();
      expect(log, nestedOrder);
    });

    test('an outer provider that unmounts in a later flush than the inner one '
        'waits for its disposal too', () {
      final moved = listener<_Inner>('l');
      mount({
        'deep': [
          nested(Node('p', children: [moved])),
        ],
      });
      fails.on = true;
      showIn('shallow', [moved]);
      showIn('o', []);
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, nestedOrder);
    });

    test('an outer provider that stays and replaces its value keeps the '
        'replaced one for the inner disposal that waits', () {
      final moved = listener<_Inner>('l');
      Component provider(int number, Component child) => numbered(
        number,
        Node(
          'o',
          children: [
            Provider<_Inner>(
              create: (context) =>
                  _Inner('inner', log, uses: [context.read<_Outer>()]),
              dispose: (s) => s.close(),
              child: child,
            ),
          ],
        ),
      );
      mount({
        'deep': [
          provider(1, Node('b', children: [moved])),
        ],
      });
      fails.on = true;
      showIn('shallow', [moved]);
      showIn('o', []);
      elementOf<Provider<int?>>().update(
        numbered(2, const Node('o', children: [])),
      );
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'inner calls v1, closes=0',
        'close inner',
        'close v1',
      ]);
    });

    test('a replaced outer value waits for an inner one that waits and was '
        'replaced before it', () {
      final moved = listener<_Inner>('l');
      Component innerProvider(String name, Component child) =>
          Provider<String?>.value(
            value: name,
            child: ProxyProvider<String, _Inner>(
              update: (context, value, previous) => previous?.name == value
                  ? previous!
                  : _Inner(value, log, uses: [context.read<_Outer>()]),
              dispose: (s) => s.close(),
              child: child,
            ),
          );
      Component provider(int number, Component child) =>
          numbered(number, child);
      mount({
        'deep': [
          provider(1, innerProvider('inner1', Node('b', children: [moved]))),
        ],
      });
      fails.on = true;
      show({
        'shallow': [moved],
        'deep': [provider(1, innerProvider('inner1', const Node('b')))],
      });
      elementOf<Provider<String?>>().update(
        innerProvider('inner2', const Node('b')),
      );
      elementOf<Provider<int?>>().update(
        provider(2, innerProvider('inner2', const Node('b'))),
      );
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'inner1 calls v1, closes=0',
        'close inner1',
        'close v1',
      ]);
    });

    // An outer service over an inner one that needs a String, is made from the
    // outer one with `read`, and is made anew for another String.
    final outerService = <_Outer>[];
    Component needing(String? name, Component child) {
      if (outerService.isEmpty || outerService.single.log != log) {
        outerService
          ..clear()
          ..add(_Outer('outer', log));
      }
      return outer(
        outerService.single,
        Provider<String?>.value(
          value: name,
          child: ProxyProvider<String, _Inner>(
            update: (context, value, previous) => previous?.name == value
                ? previous!
                : _Inner(value, log, uses: [context.read<_Outer>()]),
            dispose: (s) => s.close(),
            child: Node('p', children: [child]),
          ),
        ),
      );
    }

    // Moves the listener out to [to], then loses the inner value and drops the
    // outer provider, by updates of the deep slot alone.
    void loseThenDrop(String to) {
      final moved = listener<_Inner>('l');
      mount({
        'deep': [needing('inner', moved)],
      });
      fails.on = true;
      show({
        to: [moved],
        'deep': [needing('inner', const Node('none'))],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('deep', [needing(null, const Node('none'))]);
      showIn('deep', []);
    }

    test('an outer provider dropped after an inner one lost its value waits '
        'for the lost value', () {
      loseThenDrop('shallow');
      owner.finalizeTree();
      expect(log, isEmpty);

      show({'shallow': [], 'deep': []});
      owner.flush();
      expect(log, nestedOrder);
    });

    test('an outer provider dropped after an inner one lost its value closes '
        'after it, also when the listener goes first in the same call', () {
      loseThenDrop('far');
      showIn('far', []);
      expect(log, isEmpty);
      owner.finalizeTree();
      expect(log, nestedOrder);
    });

    test('an outer provider dropped after an inner one lost its value, with '
        'nothing moved, closes after it in the same call', () {
      mount({
        'deep': [needing('inner', const Node('none'))],
      });
      showIn('deep', [needing(null, const Node('none'))]);
      showIn('deep', []);
      owner.finalizeTree();
      expect(log, [
        'inner calls outer, closes=0',
        'close inner',
        'close outer',
      ]);
      expect(owner.needsFlush, isFalse);
    });

    test('an outer provider dropped after an inner one replaced its value, '
        'with nothing moved, closes after it in the same call', () {
      mount({
        'deep': [needing('a', const Node('none'))],
      });
      showIn('deep', [needing('b', const Node('none'))]);
      showIn('deep', []);
      owner.finalizeTree();
      expect(log, [
        'b calls outer, closes=0',
        'close b',
        'a calls outer, closes=0',
        'close a',
        'close outer',
      ]);
      expect(owner.needsFlush, isFalse);
    });

    test('a disposal that throws counts as run for what waits for it', () {
      final first = _Outer('outer1', log);
      final second = _Outer('outer2', log);
      final provider = proxy(const Leaf('l'), closeThrows: true);
      mount({
        'shallow': [outer(second, const Node('q'))],
        'deep': [
          outer(first, Node('o', children: [provider])),
        ],
      });
      show({
        'shallow': [
          outer(second, Node('q', children: [provider])),
        ],
        'deep': [],
      });
      owner.flush();
      expect(log, [
        'inner1 calls outer1, closes=0',
        'close inner1',
        'close outer1',
      ]);
      expect(reported(), [isStateError]);
      expect(owner.needsFlush, isFalse);
    });

    // A keyed inner provider that is made anew for another String, with what
    // it reads from the outer one.
    final movingKey = GlobalValueKey<String>('moving');
    Component moving(Component child) => ProxyProvider<String, _Inner>(
      key: movingKey,
      update: (context, value, previous) => previous?.name == value
          ? previous!
          : _Inner(value, log, uses: [context.read<_Outer>()]),
      dispose: (s) => s.close(),
      child: child,
    );
    // Its String comes from above the outer provider, so that only the
    // nesting connects the inner provider with that one.
    Component named(String name, Component child) =>
        Provider<String?>.value(value: name, child: child);

    test('an outer provider dropped after an inner one was moved away waits '
        'for the value that waited already', () {
      final service = _Outer('outer', log);
      final moved = listener<_Inner>('l');
      Component under(String name) =>
          named(name, outer(service, moving(const Node('p'))));
      mount({
        'deep': [
          named('a', outer(service, moving(Node('p', children: [moved])))),
        ],
      });
      fails.on = true;
      showIn('shallow', [moved]);
      showIn('p', []);
      elementOf<Provider<String?>>().update(under('b'));
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      // The inner provider moves out of the outer one, which is dropped.
      showIn('side', [named('b', moving(const Node('p')))]);
      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'a calls outer, closes=0',
        'close a',
        'close outer',
      ]);
    });

    // Leaves an outer value and the inner one made from it both waiting, each
    // for a listener of its own, and then lets the two providers change places.
    void waitThenChangePlaces() {
      final outerMoves = GlobalValueKey<String>('outerMoves');
      Component over(int number, Component child) => Provider<int?>.value(
        value: number,
        child: ProxyProvider<int, _Outer>(
          key: outerMoves,
          update: (_, value, previous) =>
              previous?.name == 'v$value' ? previous! : _Outer('v$value', log),
          dispose: (s) => s.close(),
          child: child,
        ),
      );
      final first = listener<_Outer>('outerListener');
      final second = listener<_Inner>('innerListener');
      mount({
        'deep': [
          over(
            1,
            Node(
              'o',
              children: [
                first,
                named('a', moving(Node('p', children: [second]))),
              ],
            ),
          ),
        ],
      });
      fails.on = true;
      // Each listener leaves its provider, and then each value is replaced:
      // the outer one first, so that it begins to wait first.
      showIn('shallow', [first]);
      showIn('far', [second]);
      showIn('p', []);
      elementOf<Provider<int?>>().update(
        over(2, Node('o', children: [named('a', moving(const Node('p')))])),
      );
      owner.flush();
      expect(reported(), [isStateError, isStateError]);
      elementOf<Provider<String?>>().update(
        named('b', moving(const Node('p'))),
      );
      owner.flush();
      expect(log, isEmpty);

      // The two providers change places.
      showIn('deep', [
        named('b', moving(Node('b', children: [over(2, const Node('none'))]))),
      ]);
      owner.flush();
      expect(log, isEmpty);
    }

    // What the services log once both values have closed, the inner one first.
    const innerFirst = ['a calls v1, closes=0', 'close a', 'close v1'];
    // What they log of those two, among the lines of the two values that the
    // providers hold, which may come between.
    Iterable<String> closing() => log.where(innerFirst.contains);
    // The calls to a service that had closed already.
    Iterable<String> late() => log.where((line) => line.endsWith('closes=1'));
    // The two values that waited and the two that the providers held.
    final eachOnce = unorderedEquals([
      'close a',
      'close v1',
      'close b',
      'close v2',
    ]);
    Iterable<String> closes() => log.where((line) => line.startsWith('close '));

    test('a value that stood under a provider closes before that one, also '
        'when its own provider is moved above it', () {
      waitThenChangePlaces();

      showIn('shallow', []);
      showIn('far', []);
      owner.flush();
      expect(closing(), innerFirst);
      expect(late(), isEmpty);
      owner.unmountRoot();
      expect(closes(), eachOnce);
    });

    test('a value that stood under a provider closes before that one, also '
        'when the tree is taken down after they changed places', () {
      waitThenChangePlaces();
      owner.unmountRoot();
      expect(closing(), innerFirst);
      expect(late(), isEmpty);
      owner.unmountRoot();
      expect(closes(), eachOnce);
    });

    test('a value that stood under a provider closes before that one, also '
        'when both providers are dropped after they changed places', () {
      waitThenChangePlaces();

      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      // The listener of the outer value alone: that value still waits.
      showIn('shallow', []);
      owner.flush();
      expect(closing(), isEmpty);

      showIn('far', []);
      owner.flush();
      expect(closing(), innerFirst);
      expect(late(), isEmpty);
      owner.unmountRoot();
      expect(closes(), eachOnce);
    });

    test('two providers that changed places keep their first relation, with '
        'what they are made from above both', () {
      final outerMoves = GlobalValueKey<String>('outerMoves');
      Component outerProvider(Component child) => ProxyProvider<int, _Outer>(
        key: outerMoves,
        update: (_, value, previous) =>
            previous?.name == 'v$value' ? previous! : _Outer('v$value', log),
        dispose: (s) => s.close(),
        child: child,
      );
      Component from(int number, String name, Component child) =>
          Provider<int?>.value(value: number, child: named(name, child));
      final first = listener<_Outer>('outerListener');
      final second = listener<_Inner>('innerListener');
      mount({
        'deep': [
          from(
            1,
            'a',
            outerProvider(
              Node(
                'o',
                children: [
                  first,
                  moving(Node('p', children: [second])),
                ],
              ),
            ),
          ),
        ],
      });
      fails.on = true;
      showIn('shallow', [first]);
      showIn('far', [second]);
      showIn('p', []);
      elementOf<Provider<int?>>().update(
        from(
          2,
          'a',
          outerProvider(Node('o', children: [moving(const Node('p'))])),
        ),
      );
      owner.flush();
      expect(reported(), [isStateError, isStateError]);
      elementOf<Provider<String?>>().update(
        named(
          'b',
          outerProvider(Node('o', children: [moving(const Node('p'))])),
        ),
      );
      owner.flush();
      expect(log, isEmpty);

      showIn('deep', [
        from(
          2,
          'b',
          moving(Node('b', children: [outerProvider(const Node('none'))])),
        ),
      ]);
      owner.flush();
      expect(log, isEmpty);

      owner.unmountRoot();
      expect(closing(), innerFirst);
      expect(late(), isEmpty);
      owner.unmountRoot();
      expect(closes(), eachOnce);
    });

    test('a value that a provider made after it changed places closes before '
        'the one it was made from, also when it is moved away again', () {
      final outerMoves = GlobalValueKey<String>('outerMoves');
      final innerMoves = GlobalValueKey<String>('innerMoves');
      Component outerProvider(Component child) => ProxyProvider<int, _Outer>(
        key: outerMoves,
        update: (context, value, previous) => previous?.name == 'v$value'
            ? previous!
            : _Outer('v$value', log, uses: [?context.read<_Inner?>()]),
        dispose: (s) => s.close(),
        child: child,
      );
      Component innerProvider(Component child) => ProxyProvider<String, _Inner>(
        key: innerMoves,
        update: (_, value, previous) =>
            previous?.name == value ? previous! : _Inner(value, log),
        dispose: (s) => s.close(),
        child: child,
      );
      Component from(int number, String name, Component child) =>
          Provider<int?>.value(value: number, child: named(name, child));
      final outerFails = _Switch();
      final first = listener<_Inner>('l2');
      final second = listener<_Outer>('l3', switchedBy: outerFails);
      mount({
        'deep': [
          from(
            1,
            'a',
            outerProvider(
              Node(
                'o',
                children: [
                  innerProvider(Node('p', children: [first])),
                ],
              ),
            ),
          ),
        ],
      });

      // The inner value is replaced, and the first one waits.
      fails.on = true;
      showIn('shallow', [first]);
      showIn('p', []);
      elementOf<Provider<String?>>().update(
        named(
          'b',
          outerProvider(Node('o', children: [innerProvider(const Node('p'))])),
        ),
      );
      owner.flush();
      expect(reported(), [isStateError]);

      // The two providers change places, and the former outer one makes a value
      // from the other's.
      showIn('deep', [
        from(
          2,
          'b',
          innerProvider(
            Node(
              'b',
              children: [
                outerProvider(Node('x', children: [second])),
              ],
            ),
          ),
        ),
      ]);
      owner.flush();
      // The first outer value waits for the inner one that stood beneath it.
      expect(log, ['took v2']);
      log.clear();

      // That value is replaced, and waits.
      outerFails.on = true;
      showIn('far', [second]);
      showIn('x', []);
      elementOf<Provider<int?>>().update(
        from(
          3,
          'b',
          innerProvider(Node('b', children: [outerProvider(const Node('x'))])),
        ),
      );
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      // Its provider is moved out of the other one, which is dropped.
      showIn('side', [
        Provider<int?>.value(value: 3, child: outerProvider(const Node('x'))),
      ]);
      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      // The inner value that is held waits for the one made from it.
      expect(log, ['cleanup l2, closes=0', 'close a']);

      log.clear();
      showIn('far', []);
      owner.flush();
      // The first outer value goes last: the inner value that is held was got
      // beneath it.
      expect(log, [
        'cleanup l3, closes=0',
        'v2 calls b, closes=0',
        'close v2',
        'close b',
        'close v1',
      ]);
    });

    test('a value waits for a later one made from it, also when a third value '
        'that is older than that one waits', () {
      final oKey = GlobalValueKey<String>('o');
      final wKey = GlobalValueKey<String>('w');
      final dKey = GlobalValueKey<String>('d');
      // The three read one another and watch none.
      Component o(Component child) => ProxyProvider<int, _Outer>(
        key: oKey,
        update: (context, value, previous) => previous?.name == 'v$value'
            ? previous!
            : _Outer('v$value', log, uses: [?context.read<_Other?>()]),
        dispose: (s) => s.close(),
        child: child,
      );
      Component w(Component child) => ProxyProvider<String, _Inner>(
        key: wKey,
        update: (context, value, previous) => previous?.name == value
            ? previous!
            : _Inner(value, log, uses: [?context.read<_Outer?>()]),
        dispose: (s) => s.close(),
        child: child,
      );
      Component d(Component child) => Provider<_Other>(
        key: dKey,
        create: (_) => _Other('a', log),
        dispose: (s) => s.close(),
        child: child,
      );
      Component from(int number, String name, Component child) =>
          Provider<int?>.value(value: number, child: named(name, child));
      final outerFails = _Switch();
      final ofW = listener<_Inner>('lw');
      final ofV = listener<_Outer>('lv', switchedBy: outerFails);
      mount({
        'deep': [
          from(
            1,
            'w1',
            o(
              Node(
                'o',
                children: [
                  w(Node('p', children: [ofW])),
                ],
              ),
            ),
          ),
        ],
      });

      // The first value of the middle one is replaced, and waits.
      fails.on = true;
      showIn('shallow', [ofW]);
      showIn('p', []);
      showIn('side', [from(1, 'w2', w(const Node('p')))]);
      showIn('o', []);
      owner.flush();
      expect(reported(), [isStateError]);

      // A third provider is mounted beneath it, and later moved away with its
      // value, and the first one is moved beneath that and makes a value.
      showIn('p', [d(const Node('q'))]);
      owner.flush();
      showIn('far', [
        from(
          2,
          'w2',
          d(
            Node(
              'd',
              children: [
                o(Node('x', children: [ofV])),
              ],
            ),
          ),
        ),
      ]);
      showIn('p', []);
      showIn('deep', []);
      owner.flush();
      expect(log, ['took v2']);
      log.clear();

      outerFails.on = true;
      showIn('deep', [ofV]);
      showIn('x', []);
      showIn('far', []);
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      // The held value may go on waiting. The third one does not go before it.
      showIn('deep', []);
      owner.flush();
      expect(log.first, 'cleanup lv, closes=0');
      expect(log, isNot(contains('close a')));

      owner.unmountRoot();
      expect(
        log,
        containsAllInOrder(['v2 calls a, closes=0', 'close v2', 'close a']),
      );
      expect(log.where((line) => line.endsWith('closes=1')), isEmpty);
    });

    // Two providers change places, and the one that is then beneath makes a
    // value from the one that the other still holds. A listener of that value
    // is then moved out by a flush in which its refresh fails. That flush drops
    // both providers, or only the one beneath. Returns the tree of the latter
    // for another String.
    Component Function(String) makeAfterChangingPlaces({
      required bool dropsBoth,
    }) {
      final outerMoves = GlobalValueKey<String>('outerMoves');
      final innerMoves = GlobalValueKey<String>('innerMoves');
      Component outerProvider(Component child) => ProxyProvider<int, _Outer>(
        key: outerMoves,
        update: (context, _, previous) {
          final used = context.read<_Inner?>();
          final name = used == null ? 'v1' : 'v2';
          if (previous?.name == name) return previous!;
          return _Outer(name, log, uses: [?used]);
        },
        dispose: (s) => s.close(),
        child: child,
      );
      Component innerProvider(Component child) => ProxyProvider<String, _Inner>(
        key: innerMoves,
        update: (_, value, previous) =>
            previous?.name == value ? previous! : _Inner(value, log),
        dispose: (s) => s.close(),
        child: child,
      );
      // What the two are made from stands above both.
      Component from(String name, Component child) =>
          Provider<int?>.value(value: 0, child: named(name, child));
      Component changed(Component child) =>
          innerProvider(Node('b', children: [outerProvider(child)]));
      Component alone(String name) =>
          from(name, innerProvider(const Node('b')));
      final moved = listener<_Outer>('l');
      mount({
        'deep': [
          from(
            'a',
            outerProvider(
              Node('o', children: [innerProvider(const Node('p'))]),
            ),
          ),
        ],
      });
      showIn('deep', [
        from('a', changed(Node('x', children: [moved]))),
      ]);
      owner.flush();
      expect(owner.errors, isEmpty);
      log.clear();

      fails.on = true;
      showIn('shallow', [moved]);
      showIn('x', []);
      showIn('deep', dropsBoth ? [] : [alone('a')]);
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);
      return alone;
    }

    // What the listener and the services log once the listener is dropped.
    const madeFirst = [
      'cleanup l, closes=0',
      'v2 calls a, closes=0',
      'close v2',
      'close a',
    ];

    test('a value that a provider still holds waits for one that was made '
        'from it after the two changed places', () {
      makeAfterChangingPlaces(dropsBoth: true);

      showIn('shallow', []);
      owner.flush();
      expect(log, madeFirst);
    });

    test('a value replaced after the provider beneath it was dropped waits for '
        'the one that was made from it', () {
      final alone = makeAfterChangingPlaces(dropsBoth: false);
      elementOf<Provider<int?>>().update(alone('b'));
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, madeFirst);
    });

    test('a value replaced in the rebuild after a move stays inner to the '
        'provider it was moved out of', () {
      final first = _Outer('outer1', log);
      final second = _Outer('outer2', log);
      final moved = listener<_Inner>('l');
      // The Strings are above the outer providers, so that only the nesting
      // connects the inner provider with the one it is moved out of.
      mount({
        'side': [named('b', outer(second, const Node('q')))],
        'deep': [
          named(
            'a',
            outer(
              first,
              Node(
                'o',
                children: [
                  moving(Node('p', children: [moved])),
                ],
              ),
            ),
          ),
        ],
      });
      fails.on = true;
      showIn('shallow', [moved]);
      showIn('p', []);
      showIn('side', [
        named(
          'b',
          outer(second, Node('q', children: [moving(const Node('p'))])),
        ),
      ]);
      showIn('deep', []);
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'a calls outer1, closes=0',
        'close a',
        'close outer1',
      ]);
    });

    test('a value held through a change of places and replaced later waits '
        'for the inner value that was made from it', () {
      final outerMoves = GlobalValueKey<String>('outerMoves');
      Component over(int number, Component child) => Provider<int?>.value(
        value: number,
        child: ProxyProvider<int, _Outer>(
          key: outerMoves,
          update: (_, value, previous) =>
              previous?.name == 'v$value' ? previous! : _Outer('v$value', log),
          dispose: (s) => s.close(),
          child: child,
        ),
      );
      final moved = listener<_Inner>('l');
      // The Strings are above both providers, so that only the nesting and
      // what is read connect the two.
      mount({
        'deep': [
          named(
            'a',
            over(
              1,
              Node(
                'o',
                children: [
                  moving(Node('p', children: [moved])),
                ],
              ),
            ),
          ),
        ],
      });
      fails.on = true;
      showIn('shallow', [moved]);
      showIn('p', []);
      elementOf<Provider<String?>>().update(
        named('b', over(1, Node('o', children: [moving(const Node('p'))]))),
      );
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      // The two providers change places, and the former outer one keeps its
      // value.
      showIn('deep', [
        named('b', moving(Node('b', children: [over(1, const Node('none'))]))),
      ]);
      owner.flush();
      expect(log, isEmpty);

      elementOf<Provider<int?>>().update(over(2, const Node('none')));
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'a calls v1, closes=0',
        'close a',
        'close v1',
      ]);
    });

    test('a value held by a provider that is moved and dropped before it '
        'rebuilds stays inner to the provider it was moved out of', () {
      final service = _Outer('outer', log);
      final moved = listener<_Inner>('l');
      mount({
        'side': [named('a', const Node('q'))],
        'deep': [
          named('a', outer(service, moving(Node('p', children: [moved])))),
        ],
      });
      fails.on = true;
      showIn('side', [
        named(
          'a',
          Node(
            'q',
            children: [
              moving(Node('p', children: [moved])),
            ],
          ),
        ),
      ]);
      showIn('deep', [named('a', outer(service, const Node('none')))]);
      showIn('shallow', [moved]);
      showIn('p', []);
      showIn('q', []);
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      showIn('deep', []);
      owner.flush();
      expect(log, isEmpty);

      showIn('shallow', []);
      owner.flush();
      expect(log, [
        'cleanup l, closes=0',
        'a calls outer, closes=0',
        'close a',
        'close outer',
      ]);
    });

    // Two providers, each of which takes the other's service when it is
    // beneath it, and each of which keeps its value.
    final outerKey = GlobalValueKey<String>('outer');
    final innerKey = GlobalValueKey<String>('inner');
    Component takesInner(Component child) => ProxyProvider<_Inner?, _Outer>(
      key: outerKey,
      update: (_, _, previous) => previous ?? _Outer('a', log),
      dispose: (s) => s.close(),
      child: child,
    );
    Component takesOuter(Component child) => ProxyProvider<_Outer?, _Inner>(
      key: innerKey,
      update: (_, _, previous) => previous ?? _Inner('b', log),
      dispose: (s) => s.close(),
      child: child,
    );

    test('two providers that change places in one flush close the value of '
        'the one that was inside first', () {
      // Each names what it saw, so that each is made anew at its new place.
      Component over(Component child) => ProxyProvider<_Inner?, _Outer>(
        key: outerKey,
        update: (_, used, previous) {
          final name = used == null ? 'outer1' : 'outer2';
          return previous?.name == name ? previous! : _Outer(name, log);
        },
        dispose: (s) => s.close(),
        child: child,
      );
      Component under(Component child) => ProxyProvider<_Outer?, _Inner>(
        key: innerKey,
        update: (_, used, previous) {
          final name = used == null ? 'inner2' : 'inner1';
          if (previous?.name == name) return previous!;
          return _Inner(name, log, uses: [?used]);
        },
        dispose: (s) => s.close(),
        child: child,
      );
      mount({
        'deep': [
          over(Node('a', children: [under(const Leaf('l'))])),
        ],
      });
      show({
        'deep': [
          under(Node('b', children: [over(const Leaf('l'))])),
        ],
      });
      owner.flush();
      expect(log, [
        'inner1 calls outer1, closes=0',
        'close inner1',
        'close outer1',
      ]);
      expect(owner.errors, isEmpty);
    });

    // Leaves the two providers displaced from each other, and drops both.
    void crossAndDrop() {
      final b = takesOuter(const Node('b-box'));
      // Made anew, so that a move of it builds it.
      final a = takesInner(const Node('a-box'));
      showIn('deep', [
        takesInner(Node('a-box', children: [b])),
      ]);
      showIn('shallow', [b]);
      showIn('a-box', []);
      showIn('b-box', [a]);
      showIn('deep', []);
      showIn('deep', [a]);
      showIn('b-box', []);
      showIn('deep', []);
      showIn('shallow', []);
    }

    test('two providers displaced from each other are each disposed once', () {
      mount({});
      crossAndDrop();
      expect(log, isEmpty);
      owner.flush();
      // The one in the deeper slot is unmounted first, so it waits first.
      expect(log, ['close a', 'close b']);
      owner.unmountRoot();
      expect(log, hasLength(2));
      expect(owner.errors, isEmpty);
    });

    // A listener of a service of a third type, moved out of its provider by a
    // flush in which its refresh fails, so that the disposal waits.
    Component leaveWaiting() {
      final moved = listener<_Other>('l');
      mount({
        'far': [
          Provider<_Other>(
            create: (_) => _Other('other', log),
            dispose: (s) => s.close(),
            child: Node('p', children: [moved]),
          ),
        ],
      });
      fails.on = true;
      show({
        'side': [moved],
        'far': [],
      });
      owner.flush();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);
      return moved;
    }

    test('a disposal that waits for its listener does not hold up two that '
        'only each other keep', () {
      leaveWaiting();
      crossAndDrop();
      owner.flush();
      expect(log, ['close a', 'close b']);

      log.clear();
      show({'side': [], 'shallow': [], 'deep': []});
      owner.flush();
      expect(log, ['cleanup l, closes=0', 'close other']);
    });

    test('unmountRoot leaves nothing waiting', () {
      leaveWaiting();
      owner.unmountRoot();
      expect(log, ['cleanup l, closes=0', 'close other']);
      expect(owner.needsFlush, isFalse);
      owner.finalizeTree();
      expect(log, hasLength(2));
    });

    test('the disposal of the binding leaves nothing waiting', () {
      final moved = listener<_Other>('l');
      slots = {
        'far': [
          Provider<_Other>(
            create: (_) => _Other('other', log),
            dispose: (s) => s.close(),
            child: Node('p', children: [moved]),
          ),
        ],
      };
      final binding = TreeBinding(owner: owner)..attachRoot(tree());
      root = binding.rootElement!;
      log.clear();
      fails.on = true;
      show({
        'side': [moved],
        'far': [],
      });
      binding.pump();
      expect(reported(), [isStateError]);
      expect(log, isEmpty);

      binding.dispose();
      expect(log, ['cleanup l, closes=0', 'close other']);
      expect(owner.needsFlush, isFalse);
      owner.finalizeTree();
      expect(log, hasLength(2));
    });

    test('a failed mount leaves nothing waiting', () {
      final moved = listener<_Outer>('l');
      final component = Node(
        'root',
        children: [
          Node(
            'inner',
            children: [
              _Fn(
                (_) => Node(
                  'held',
                  children: [
                    outer(_Outer('outer', log), Node('p', children: [moved])),
                    const _InitBomb(),
                  ],
                ),
              ),
              Node('taker', children: [moved]),
            ],
          ),
          const _InitBomb(),
        ],
      );
      expect(() => owner.mountRoot(component), throwsStateError);
      expect(log, ['took outer', 'cleanup l, closes=0', 'close outer']);
      expect(owner.needsFlush, isFalse);
    });

    test('a disposal that waits owes no flush until its listener lets go', () {
      final moved = leaveWaiting();
      expect(owner.needsFlush, isFalse);
      var announced = 0;
      owner.onNeedsFlush = () => announced++;
      fails.on = false;
      elementOf<_Listener<_Other>>().update(moved);
      expect(owner.needsFlush, isTrue);
      expect(announced, 1);
      expect(log, ['took null']);
      owner.flush();
      expect(log, ['took null', 'close other']);
    });
  });
}

/// A value that logs what it does as it closes.
abstract class _Service {
  _Service(this.name, this.log, {this.uses = const [], this.throws = false});
  final String name;
  final List<String> log;
  final List<_Service> uses;
  final bool throws;
  int closes = 0;
  void close() {
    for (final used in uses) {
      log.add('$name calls ${used.name}, closes=${used.closes}');
    }
    closes++;
    log.add('close $name');
    if (throws) throw StateError('close $name');
  }
}

class _Outer extends _Service {
  _Outer(super.name, super.log, {super.uses, super.throws});
}

class _Inner extends _Service {
  _Inner(super.name, super.log, {super.uses, super.throws});
}

class _Other extends _Service {
  _Other(super.name, super.log);
}

/// Whether a listener fails its next refresh.
class _Switch {
  bool on = false;
}

/// Keeps the service of type [T] that it watched, and logs from `dispose` how
/// often that one was closed, with no lookup through the context.
class _Listener<T extends _Service> extends StatefulComponent {
  const _Listener(this.name, this.log, this.fails, {super.key});
  final String name;
  final List<String> log;
  final _Switch fails;
  @override
  State<_Listener<T>> createState() => _ListenerState<T>();
}

class _ListenerState<T extends _Service> extends State<_Listener<T>> {
  T? _kept;

  @override
  void didChangeDependencies() {
    if (component.fails.on) throw StateError('refresh');
    _kept = context.watch<T?>();
    component.log.add('took ${_kept?.name}');
  }

  @override
  void dispose() =>
      component.log.add('cleanup ${component.name}, closes=${_kept?.closes}');

  @override
  Component build(BuildContext context) => const Leaf('listener');
}
