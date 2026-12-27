/// What a stage emits and records when a frame fails, compared with a
/// record taken from the library before its elements and its regions were
/// split: frame count, flush count, the bytes, rebuilt and repainted counts
/// of every frame, the front buffer and the errors, step by step.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

class Live extends StatefulComponent {
  const Live(this.onState, this.builder, {this.onDispose, super.key});
  final void Function(LiveState) onState;
  final Component Function(LiveState) builder;
  final void Function()? onDispose;
  @override
  State<Live> createState() => LiveState();
}

class LiveState extends State<Live> {
  int n = 0;
  void set(int v) => setState(() => n = v);
  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  void dispose() {
    component.onDispose?.call();
    super.dispose();
  }

  @override
  Component build(BuildContext context) => component.builder(this);
}

class FailSink implements Sink<List<int>> {
  bool throwOnce = false;
  bool always = false;
  @override
  void add(List<int> data) {
    if (throwOnce || always) {
      throwOnce = false;
      throw StateError('broken pipe');
    }
  }

  @override
  void close() {}
}

class Mounted {
  Mounted(this.stage, this.records);
  final StageElement stage;

  /// The records `onFrame` received, frame 0 first, and what the test added.
  final List<FrameRecord> records;
}

/// Mounts a copy of [stage] that also collects its records.
Mounted mountStage(Stage stage) {
  final records = <FrameRecord>[];
  final binding = TreeBinding()
    ..attachRoot(
      Stage(
        width: stage.width,
        height: stage.height,
        sink: stage.sink,
        onFrame: (frame) {
          records.add(frame);
          stage.onFrame?.call(frame);
        },
        children: stage.children,
      ),
    );
  addTearDown(binding.dispose);
  return Mounted(binding.rootElement! as StageElement, records);
}

String show(Mounted m) =>
    'frames=${m.records.length} flush=${m.stage.flushCount} '
    'bytes=${m.records.map((f) => f.bytes.length).toList()} '
    'rebuilt=${m.records.map((f) => f.rebuilt.length).toList()} '
    'repainted=${m.records.map((f) => f.repainted.length).toList()} | '
    '${m.stage.grid.frontToString().split('\n').map((s) => s.trimRight()).where((s) => s.isNotEmpty).join(' / ')}';

final StringBuffer _record = StringBuffer();

Future<void> scenario(
  String name,
  Future<void> Function(List<String> log) body,
) async {
  final log = <String>[];
  final errors = <String>[];
  await runZonedGuarded(() async {
    try {
      await body(log);
    } catch (e) {
      errors.add('sync:$e');
    }
    await pumpEventQueue();
  }, (e, _) => errors.add('$e'.split('\n').first));
  await pumpEventQueue();
  _record
    ..writeln('== $name')
    ..writeAll(log.map((line) => '  $line\n'))
    ..writeln(
      '  errors=${errors.map((e) => e.length > 60 ? e.substring(0, 60) : e).toList()}',
    );
}

void main() {
  test(
    'failing frames emit and record what they did before the split',
    () async {
      await scenario('sink throws once, disposal marked', (log) async {
        final sink = FailSink();
        late LiveState host;
        late LiveState other;
        final m = mountStage(
          Stage(
            width: 20,
            height: 4,
            sink: sink,
            children: [
              Live(
                (s) => host = s,
                (s) => s.n == 0
                    ? Live(
                        (_) {},
                        (_) => const Text('child'),
                        onDispose: () => host.set(5),
                      )
                    : Text('h${s.n}'),
              ),
              Live((s) => other = s, (s) => Text('n${s.n}')),
            ],
          ),
        );
        await pumpEventQueue();
        log.add('mount: ${show(m)}');
        sink.throwOnce = true;
        host.set(1);
        await pumpEventQueue();
        // `onFrame` is not called for a frame whose sink threw.
        m.records.add(m.stage.lastFrame!);
        log.add('after throw: ${show(m)}');
        other.set(7);
        await pumpEventQueue();
        log.add('after set(7): ${show(m)}');
        await pumpEventQueue();
        log.add('idle: ${show(m)}');
      });

      await scenario('onFrame sets state then throws, once', (log) async {
        late LiveState live;
        var arm = false;
        final m = mountStage(
          Stage(
            width: 20,
            height: 4,
            sink: FailSink(),
            onFrame: (f) {
              if (arm) {
                arm = false;
                live.set(2);
                throw StateError('onFrame');
              }
            },
            children: [Live((s) => live = s, (s) => Text('n${s.n}'))],
          ),
        );
        await pumpEventQueue();
        arm = true;
        live.set(1);
        await pumpEventQueue();
        log.add('after throw: ${show(m)}');
        live.set(7);
        await pumpEventQueue();
        log.add('after set(7): ${show(m)}');
      });

      await scenario('onFrame sets state then throws, always', (log) async {
        late LiveState live;
        var calls = 0;
        var arm = false;
        final m = mountStage(
          Stage(
            width: 20,
            height: 4,
            sink: FailSink(),
            onFrame: (f) {
              if (arm && calls < 50) {
                calls++;
                live.set(100 + calls);
                throw StateError('onFrame');
              }
            },
            children: [Live((s) => live = s, (s) => Text('n${s.n}'))],
          ),
        );
        await pumpEventQueue();
        arm = true;
        live.set(1);
        await pumpEventQueue();
        log.add('calls=$calls ${show(m)}');
      });

      await scenario('a build throws while a sibling is marked', (log) async {
        late LiveState a;
        late LiveState b;
        final m = mountStage(
          Stage(
            width: 20,
            height: 4,
            sink: FailSink(),
            children: [
              Live(
                (s) => a = s,
                (s) => s.n == 1 ? throw StateError('build') : Text('a${s.n}'),
              ),
              Live((s) => b = s, (s) => Text('b${s.n}')),
            ],
          ),
        );
        await pumpEventQueue();
        a.set(1);
        b.set(1);
        await pumpEventQueue();
        log.add('after throw: ${show(m)}');
        b.set(2);
        await pumpEventQueue();
        log.add('after b.set(2): ${show(m)}');
        a.set(3);
        await pumpEventQueue();
        log.add('after a.set(3): ${show(m)}');
      });

      await scenario('duplicate value keys in one frame', (log) async {
        late LiveState live;
        final m = mountStage(
          Stage(
            width: 20,
            height: 6,
            sink: FailSink(),
            children: [
              Live(
                (s) => live = s,
                (s) => Box(
                  title: 'b',
                  children: [
                    if (s.n == 1) ...[
                      const Text('x', key: ValueKey('k')),
                      const Text('y', key: ValueKey('k')),
                    ] else
                      Text('ok${s.n}', key: const ValueKey('k')),
                  ],
                ),
              ),
            ],
          ),
        );
        await pumpEventQueue();
        live.set(1);
        await pumpEventQueue();
        log.add('after dup: ${show(m)}');
        live.set(2);
        await pumpEventQueue();
        log.add('after set(2): ${show(m)}');
      });

      await scenario('layout throws once', (log) async {
        late LiveState live;
        final m = mountStage(
          Stage(
            width: 20,
            height: 6,
            sink: FailSink(),
            children: [
              Live(
                (s) => live = s,
                (s) => Box(
                  title: 'b',
                  children: [for (var i = 0; i <= s.n; i++) Text('line$i')],
                ),
              ),
            ],
          ),
        );
        await pumpEventQueue();
        live.set(1);
        await pumpEventQueue();
        log.add('grow: ${show(m)}');
        live.set(0);
        await pumpEventQueue();
        log.add('shrink: ${show(m)}');
        live.set(3);
        live.set(2);
        await pumpEventQueue();
        log.add('two sets: ${show(m)}');
      });
      expect(_record.toString().trimRight(), _before.trim());
    },
  );
}

const _before = r'''
== sink throws once, disposal marked
  mount: frames=1 flush=0 bytes=[27] rebuilt=[0] repainted=[3] | child / n0
  after throw: frames=2 flush=1 bytes=[27, 19] rebuilt=[0, 1] repainted=[3, 2] | h1 / n0
  after set(7): frames=3 flush=2 bytes=[27, 19, 22] rebuilt=[0, 1, 2] repainted=[3, 2, 2] | h5 / n7
  idle: frames=3 flush=2 bytes=[27, 19, 22] rebuilt=[0, 1, 2] repainted=[3, 2, 2] | h5 / n7
  errors=[Bad state: broken pipe]
== onFrame sets state then throws, once
  after throw: frames=2 flush=1 bytes=[16, 15] rebuilt=[0, 1] repainted=[2, 1] | n1
  after set(7): frames=3 flush=2 bytes=[16, 15, 15] rebuilt=[0, 1, 1] repainted=[2, 1, 1] | n7
  errors=[Bad state: onFrame]
== onFrame sets state then throws, always
  calls=1 frames=2 flush=1 bytes=[16, 15] rebuilt=[0, 1] repainted=[2, 1] | n1
  errors=[Bad state: onFrame]
== a build throws while a sibling is marked
  after throw: frames=1 flush=0 bytes=[24] rebuilt=[0] repainted=[3] | a0 / b0
  after b.set(2): frames=2 flush=1 bytes=[24, 15] rebuilt=[0, 1] repainted=[3, 1] | a0 / b2
  after a.set(3): frames=3 flush=2 bytes=[24, 15, 15] rebuilt=[0, 1, 1] repainted=[3, 1, 1] | a3 / b2
  errors=[Bad state: build]
== duplicate value keys in one frame
  after dup: frames=1 flush=0 bytes=[172] rebuilt=[0] repainted=[3] | ┌─ b ──────────────┐ / │ ok0              │ / └──────────────────┘
  after set(2): frames=2 flush=1 bytes=[172, 15] rebuilt=[0, 1] repainted=[3, 2] | ┌─ b ──────────────┐ / │ ok2              │ / └──────────────────┘
  errors=[Bad state: Duplicate child key "[ValueKey<String> <'k'>]" am]
== layout throws once
  grow: frames=2 flush=1 bytes=[174, 104] rebuilt=[0, 1] repainted=[3, 4] | ┌─ b ──────────────┐ / │ line0            │ / │ line1            │ / └──────────────────┘
  shrink: frames=3 flush=2 bytes=[174, 104, 100] rebuilt=[0, 1, 1] repainted=[3, 4, 3] | ┌─ b ──────────────┐ / │ line0            │ / └──────────────────┘
  two sets: frames=4 flush=3 bytes=[174, 104, 100, 134] rebuilt=[0, 1, 1, 1] repainted=[3, 4, 3, 5] | ┌─ b ──────────────┐ / │ line0            │ / │ line1            │ / │ line2            │ / └──────────────────┘
  errors=[]''';
