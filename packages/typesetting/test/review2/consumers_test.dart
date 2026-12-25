// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:genesis_consent/genesis_consent.dart';
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import '../../../consent/test/src/consent_fixture.g.dart';

class _Sink implements Sink<List<int>> {
  final StringBuffer text = StringBuffer();
  bool throwOnce = false;

  @override
  void add(List<int> data) {
    if (throwOnce) {
      throwOnce = false;
      throw StateError('broken pipe');
    }
    text.write(utf8.decode(data));
  }

  @override
  void close() {}
}

/// What the front buffer shows.
String _screen(StageElement stage) => stage.grid.frontToString();

/// A component driven from outside through its state.
class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder, {this.onDispose, super.key});
  final void Function(_LiveState state) onState;
  final Component Function(_LiveState state) builder;
  final void Function()? onDispose;

  @override
  _LiveState createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  int n = 0;
  void set(int value) => setState(() => n = value);

  @override
  void initState() => component.onState(this);

  @override
  Component build(BuildContext context) => component.builder(this);

  @override
  void dispose() => component.onDispose?.call();
}

class _Provide extends StatefulComponent {
  const _Provide(this.value);
  final int value;

  @override
  State<_Provide> createState() => _ProvideState();
}

class _ProvideState extends State<_Provide> {
  @override
  Component build(BuildContext context) =>
      InheritedComponent<int>(value: component.value, child: const _Dep());
}

class _Dep extends StatelessComponent {
  const _Dep();

  @override
  Component build(BuildContext context) =>
      Text('v${context.dependOnInheritedValueOfExactType<int>()}');
}

class _Bomb extends StatelessComponent {
  const _Bomb({super.key});

  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

Element _find(Element root, bool Function(Element) test) {
  Element? found;
  void walk(Element e) {
    if (found != null) return;
    if (test(e)) {
      found = e;
      return;
    }
    e.visitChildren(walk);
  }

  walk(root);
  return found!;
}

int _disposed = 0;

ComponentRegistry _registry({void Function()? onDispose}) => ComponentRegistry(
  catalogName: 'consent_fixture',
  catalogVersion: '0.1.0',
  entries: {
    ...componentRegistry.entries,
    'live': RegistryEntry(
      container: false,
      knownProps: const {},
      build: (props, children, key) => _Live(
        (_) {},
        (_) => const Text('live'),
        onDispose: () {
          _disposed++;
          onDispose?.call();
        },
        key: key,
      ),
    ),
    'bomb': RegistryEntry(
      container: false,
      knownProps: const {},
      build: (props, children, key) => _Bomb(key: key),
    ),
  },
);

UpdateComponents _message(Map<String, Map<String, Object?>> children) =>
    parseUpdateComponents({
      'version': 'v0.9',
      'updateComponents': {
        'surfaceId': 'main',
        'components': [
          {
            'id': 'root',
            'component': 'node',
            'name': 'form',
            'children': children.keys.toList(),
          },
          for (final MapEntry(:key, :value) in children.entries)
            {'id': key, ...value},
        ],
      },
    });

void main() {
  setUp(() => _disposed = 0);

  // Runs [body] in a zone that collects uncaught errors.
  Future<List<Object>> collect(Future<void> Function() body) async {
    final errors = <Object>[];
    final done = Completer<void>();
    unawaited(
      runZonedGuarded(
        () async {
          await body();
          done.complete();
        },
        (error, _) {
          errors.add(error);
        },
      ),
    );
    await done.future.timeout(const Duration(seconds: 5));
    return errors;
  }

  test('a direct update made in onFrame is drawn, and so is a later '
      'setState elsewhere', () async {
    final sink = _Sink();
    late _LiveState other;
    void Function()? hook;
    final stage =
        BuildOwner().mountRoot(
              Stage(
                width: 20,
                height: 4,
                sink: sink,
                onFrame: (_) {
                  final h = hook;
                  hook = null;
                  h?.call();
                },
                children: [
                  const _Provide(1),
                  _Live((s) => other = s, (s) => Text('n${s.n}')),
                ],
              ),
            )
            as StageElement;
    await pumpEventQueue();
    expect(_screen(stage), allOf(contains('v1'), contains('n0')));

    final p = _find(stage, (e) => e.component is _Provide);
    hook = () => p.update(const _Provide(2));
    other.set(1);
    await pumpEventQueue();
    expect(hook, isNull);
    final afterUpdate = _screen(stage);
    other.set(7);
    await pumpEventQueue();
    final afterSet = _screen(stage);
    expect(
      [afterUpdate.contains('v2'), afterSet.contains('n7')],
      [true, true],
      reason: 'after update: $afterUpdate / after setState: $afterSet',
    );
  });

  test('an apply that threw in a disposal, after the tree took the message, '
      'leaves the router routing on that message', () {
    final router = ConsentRouter(
      surface: DialogueSurface(
        registry: _registry(onDispose: () => throw StateError('dispose boom')),
      ),
      catalog: Catalog.parse(
        File(
          '../consent/test/src/consent_fixture.catalog.json',
        ).readAsStringSync(),
      ),
    );
    final root = router.mount(
      _message({
        'a': {'component': 'live'},
      }),
    );
    expect(
      () => router.apply(
        _message({
          'c': {'component': 'counter', 'label': 'c', 'start': 0},
        }),
      ),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', 'dispose boom'),
      ),
    );
    final keys = <Object?>[];
    root.visitChildren((c) => keys.add(c.key));
    expect(keys, [const ValueKey('c')]);
    expect(
      router.route(
        ActionEvent(
          name: 'press',
          surfaceId: 'main',
          sourceComponentId: 'c',
          payload: const {},
        ),
      ),
      isA<Applied>(),
    );
  });

  test('a setState is drawn after a frame whose sink threw while a disposal '
      'had marked an element dirty', () async {
    final sink = _Sink();
    late _LiveState host;
    late _LiveState other;
    late StageElement stage;
    final errors = await collect(() async {
      stage =
          BuildOwner().mountRoot(
                Stage(
                  width: 20,
                  height: 4,
                  sink: sink,
                  children: [
                    _Live(
                      (s) => host = s,
                      (s) => s.n == 0
                          ? _Live(
                              (_) {},
                              (_) => const Text('child'),
                              onDispose: () => host.set(5),
                            )
                          : Text('h${s.n}'),
                    ),
                    _Live((s) => other = s, (s) => Text('n${s.n}')),
                  ],
                ),
              )
              as StageElement;
      await pumpEventQueue();
      sink.throwOnce = true;
      host.set(1);
      await pumpEventQueue();
      other.set(7);
      await pumpEventQueue();
    });
    expect(errors.map((e) => '$e'), [contains('broken pipe')]);
    expect(_screen(stage), contains('n7'));
  });

  test('a setState is drawn after an onFrame that called setState and then '
      'threw', () async {
    final sink = _Sink();
    late _LiveState other;
    late StageElement stage;
    var arm = false;
    final errors = await collect(() async {
      stage =
          BuildOwner().mountRoot(
                Stage(
                  width: 20,
                  height: 4,
                  sink: sink,
                  onFrame: (_) {
                    if (!arm) return;
                    arm = false;
                    other.set(2);
                    throw StateError('onFrame');
                  },
                  children: [_Live((s) => other = s, (s) => Text('n${s.n}'))],
                ),
              )
              as StageElement;
      await pumpEventQueue();
      arm = true;
      other.set(1);
      await pumpEventQueue();
      other.set(7);
      await pumpEventQueue();
    });
    expect(errors.map((e) => '$e'), [contains('onFrame')]);
    expect(_screen(stage), contains('n7'));
  });

  test('a direct update that threw part way through a legitimate key move '
      'reports only its own error', () async {
    final sink = _Sink();
    final g = GlobalValueKey<Object>('g');
    Stage scene(List<Component> children) =>
        Stage(width: 20, height: 8, sink: sink, children: children);
    final errors = await collect(() async {
      final stage = BuildOwner().mountRoot(
        scene([
          Box(
            title: 't',
            key: const ValueKey('a'),
            children: [Text('cargo', key: g)],
          ),
          const Box(title: 't', key: ValueKey('b'), children: []),
        ]),
      );
      await pumpEventQueue();
      expect(
        () => stage.update(
          scene([
            Box(
              title: 't',
              key: const ValueKey('b'),
              children: [Text('cargo', key: g)],
            ),
            const _Bomb(key: ValueKey('z')),
            const Box(title: 't', key: ValueKey('a'), children: []),
          ]),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
      );
      await pumpEventQueue();
    });
    expect(errors, isEmpty);
  });

  test('an apply that throws part way has disposed what it removed', () {
    final surface = DialogueSurface(registry: _registry());
    surface.mount(
      _message({
        'a': {'component': 'live'},
      }),
    );
    expect(
      () => surface.apply(
        _message({
          'a': {'component': 'counter', 'label': 'a', 'start': 0},
          'z': {'component': 'bomb'},
        }),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'bomb')),
    );
    expect(_disposed, 1);
  });
}
