/// What a stage emits and records when a frame fails: a failing frame is
/// reported and buys at most one more, for what was marked while it ran.
///
/// The record holds the frame count, the flush count, the bytes, rebuilt and
/// repainted counts of every frame, the front buffer and the errors, step by
/// step. But for that one more frame, and for the two scenarios in which a build
/// fails, it is what the library did before its elements and its regions were
/// split. A failed build is reported in a frame that shows the rest.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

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

  /// Called directly before the sink throws.
  void Function()? beforeThrow;
  @override
  void add(List<int> data) {
    if (throwOnce) {
      throwOnce = false;
      beforeThrow?.call();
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

/// Holds what the stages of the running scenario reported.
var _owner = RecordingBuildOwner();

/// Mounts a copy of [stage] that also collects its records.
Mounted mountStage(Stage stage) {
  final records = <FrameRecord>[];
  final binding = TreeBinding(owner: _owner)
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
  // What was thrown to the caller or reached the zone.
  final errors = <String>[];
  final owner = _owner = RecordingBuildOwner();
  await runZonedGuarded(() async {
    try {
      await body(log);
    } catch (e) {
      errors.add('sync:$e');
    }
    await pumpEventQueue();
  }, (e, _) => errors.add('$e'.split('\n').first));
  await pumpEventQueue();
  errors.addAll([
    for (final report in owner.errors)
      'reported:${'${report.exception}'.split('\n').first}',
  ]);
  _record
    ..writeln('== $name')
    ..writeAll(log.map((line) => '  $line\n'))
    ..writeln(
      '  errors=${errors.map((e) => e.length > 60 ? e.substring(0, 60) : e).toList()}',
    );
}

void main() {
  test('a failing frame is reported and buys at most one more', () async {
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
      // `onFrame` is not called for a frame whose sink threw, and a later
      // frame replaces its record.
      sink
        ..throwOnce = true
        ..beforeThrow = () => m.records.add(m.stage.lastFrame!);
      host.set(1);
      await pumpEventQueue();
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
    expect(_record.toString().trimRight(), _expected.trim());
  });
}

const _expected = r'''
== sink throws once, disposal marked
  mount: frames=1 flush=0 bytes=[27] rebuilt=[0] repainted=[3] | child / n0
  after throw: frames=3 flush=2 bytes=[27, 19, 15] rebuilt=[0, 1, 1] repainted=[3, 2, 1] | h5 / n0
  after set(7): frames=4 flush=3 bytes=[27, 19, 15, 15] rebuilt=[0, 1, 1, 1] repainted=[3, 2, 1, 1] | h5 / n7
  idle: frames=4 flush=3 bytes=[27, 19, 15, 15] rebuilt=[0, 1, 1, 1] repainted=[3, 2, 1, 1] | h5 / n7
  errors=[reported:Bad state: broken pipe]
== onFrame sets state then throws, once
  after throw: frames=3 flush=2 bytes=[16, 15, 15] rebuilt=[0, 1, 1] repainted=[2, 1, 1] | n2
  after set(7): frames=4 flush=3 bytes=[16, 15, 15, 15] rebuilt=[0, 1, 1, 1] repainted=[2, 1, 1, 1] | n7
  errors=[reported:Bad state: onFrame]
== onFrame sets state then throws, always
  calls=2 frames=3 flush=2 bytes=[16, 15, 16] rebuilt=[0, 1, 1] repainted=[2, 1, 1] | n101
  errors=[reported:Bad state: onFrame, reported:Bad state: onFrame]
== a build throws while a sibling is marked
  after throw: frames=2 flush=1 bytes=[24, 53] rebuilt=[0, 2] repainted=[3, 3] | building Live#2: Bad / b1
  after b.set(2): frames=3 flush=2 bytes=[24, 53, 15] rebuilt=[0, 2, 1] repainted=[3, 3, 1] | building Live#2: Bad / b2
  after a.set(3): frames=4 flush=3 bytes=[24, 53, 15, 46] rebuilt=[0, 2, 1, 1] repainted=[3, 3, 1, 2] | a3 / b2
  errors=[reported:Bad state: build]
== duplicate value keys in one frame
  after dup: frames=2 flush=1 bytes=[172, 84] rebuilt=[0, 1] repainted=[3, 2] | building Live#2: Bad
  after set(2): frames=3 flush=2 bytes=[172, 84, 172] rebuilt=[0, 1, 1] repainted=[3, 2, 3] | ┌─ b ──────────────┐ / │ ok2              │ / └──────────────────┘
  errors=[reported:Bad state: Duplicate child key "[ValueKey<String> <]
== layout throws once
  grow: frames=2 flush=1 bytes=[174, 104] rebuilt=[0, 1] repainted=[3, 4] | ┌─ b ──────────────┐ / │ line0            │ / │ line1            │ / └──────────────────┘
  shrink: frames=3 flush=2 bytes=[174, 104, 100] rebuilt=[0, 1, 1] repainted=[3, 4, 3] | ┌─ b ──────────────┐ / │ line0            │ / └──────────────────┘
  two sets: frames=4 flush=3 bytes=[174, 104, 100, 134] rebuilt=[0, 1, 1, 1] repainted=[3, 4, 3, 5] | ┌─ b ──────────────┐ / │ line0            │ / │ line1            │ / │ line2            │ / └──────────────────┘
  errors=[]''';
