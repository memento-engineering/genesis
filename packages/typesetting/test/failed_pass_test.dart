/// The live loop after something in a pass threw: the error reaches its
/// caller or the zone once, and later frames are still drawn.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A [RecordingSink] that can be told to throw on its next write.
class _FailingSink extends RecordingSink {
  bool throwOnce = false;

  @override
  void add(List<int> data) {
    if (throwOnce) {
      throwOnce = false;
      throw StateError('broken pipe');
    }
    super.add(data);
  }
}

/// A component driven from outside through its state.
class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder, {this.onDispose});

  final void Function(_LiveState state) onState;
  final Component Function(_LiveState state) builder;
  final void Function()? onDispose;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  int n = 0;

  void set(int value) => setState(() => n = value);

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) => component.builder(this);

  @override
  void dispose() {
    component.onDispose?.call();
    super.dispose();
  }
}

class _Bomb extends StatelessComponent {
  const _Bomb({super.key});

  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

/// Runs [body] in a zone that collects uncaught errors.
Future<List<Object>> _collect(Future<void> Function() body) async {
  final errors = <Object>[];
  final done = Completer<void>();
  unawaited(
    runZonedGuarded(() async {
      await body();
      done.complete();
    }, (error, _) => errors.add(error)),
  );
  await done.future.timeout(const Duration(seconds: 5));
  return errors;
}

void main() {
  test('a setState is drawn after a frame whose sink threw while a disposal '
      'had marked an element dirty', () async {
    final sink = _FailingSink();
    late _LiveState host;
    late _LiveState other;
    late StageElement stage;
    final errors = await _collect(() async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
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
      );
      stage = binding.rootElement! as StageElement;
      await pumpEventQueue();
      sink.throwOnce = true;
      host.set(1);
      await pumpEventQueue();
      other.set(7);
      await pumpEventQueue();
    });
    expect(errors.map((e) => '$e'), [contains('broken pipe')]);
    expect(stage.grid.frontToString(), contains('n7'));
  });

  test('a setState is drawn after an onFrame that called setState and then '
      'threw', () async {
    late _LiveState other;
    late StageElement stage;
    var arm = false;
    final errors = await _collect(() async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Stage(
          width: 20,
          height: 4,
          sink: RecordingSink(),
          onFrame: (_) {
            if (!arm) return;
            arm = false;
            other.set(2);
            throw StateError('onFrame');
          },
          children: [_Live((s) => other = s, (s) => Text('n${s.n}'))],
        ),
      );
      stage = binding.rootElement! as StageElement;
      await pumpEventQueue();
      arm = true;
      other.set(1);
      await pumpEventQueue();
      other.set(7);
      await pumpEventQueue();
    });
    expect(errors.map((e) => '$e'), [contains('onFrame')]);
    expect(stage.grid.frontToString(), contains('n7'));
  });

  test('a direct update in which a build throws part way through a legitimate '
      'key move reports only that error', () async {
    final sink = RecordingSink();
    final owner = RecordingBuildOwner();
    const g = GlobalValueKey<Object>('g');
    Stage scene(List<Component> children) =>
        Stage(width: 20, height: 8, sink: sink, children: children);
    final errors = await _collect(() async {
      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      binding.attachRoot(
        scene(const [
          Box(
            title: 't',
            key: ValueKey('a'),
            children: [Text('cargo', key: g)],
          ),
          Box(title: 't', key: ValueKey('b'), children: []),
        ]),
      );
      final stage = binding.rootElement! as StageElement;
      await pumpEventQueue();
      stage.update(
        scene(const [
          Box(
            title: 't',
            key: ValueKey('b'),
            children: [Text('cargo', key: g)],
          ),
          _Bomb(key: ValueKey('z')),
          Box(title: 't', key: ValueKey('a'), children: []),
        ]),
      );
      await pumpEventQueue();
      expect(stage.grid.frontToString(), contains('cargo'));
      // The two boxes, with the stand-in of the bomb between them.
      expect(stage.region.regions, [
        isA<RenderBox>(),
        isA<RenderText>(),
        isA<RenderBox>(),
      ]);
    });
    expect(errors, isEmpty);
    expect(owner.errors.map((report) => report.exception), [
      isA<StateError>().having((e) => e.message, 'message', 'bomb'),
    ]);
  });
}
