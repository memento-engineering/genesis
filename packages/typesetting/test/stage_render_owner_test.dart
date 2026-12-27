// Guards which frame record a stage keeps: that of its last frame, also when
// the sink or `onFrame` threw, and how a test collects more of them.
import 'dart:io';
import 'dart:isolate';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A component driven from outside through its state.
class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder);

  final void Function(_LiveState state) onState;
  final Component Function(int n) builder;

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
  Component build(BuildContext context) => component.builder(n);
}

/// A sink that throws once, on the next payload, when it is [armed].
class _FaultySink extends RecordingSink {
  bool armed = false;

  @override
  void add(List<int> data) {
    if (armed) {
      armed = false;
      throw StateError('sink');
    }
    super.add(data);
  }
}

/// A [Text] whose region throws from its first layout, and only then.
class _FaultyText extends Text {
  const _FaultyText(super.content);

  @override
  RenderText createRenderObject(BuildContext context) =>
      _FaultyRenderText(content);
}

class _FaultyRenderText extends RenderText {
  _FaultyRenderText(super.content);

  bool _armed = true;

  @override
  void performLayout() {
    if (_armed) {
      _armed = false;
      throw StateError('layout');
    }
    super.performLayout();
  }
}

/// A [Text] whose region counts its layouts in [layouts] and asks for a
/// relayout in the first one only.
class _RelayoutText extends Text {
  const _RelayoutText(this.layouts, super.content);

  final List<String> layouts;

  @override
  RenderText createRenderObject(BuildContext context) =>
      _RelayoutRenderText(layouts, content);
}

class _RelayoutRenderText extends RenderText {
  _RelayoutRenderText(this.layouts, super.content);

  final List<String> layouts;

  @override
  void performLayout() {
    super.performLayout();
    layouts.add(content);
    if (layouts.length == 1) markNeedsLayout();
  }
}

/// Makes the paint of a [_PaintFaultText] throw once, when it is [armed].
class _PaintFault {
  bool armed = false;
}

/// A [Text] whose region throws from its paint when its [fault] is armed.
class _PaintFaultText extends Text {
  const _PaintFaultText(this.fault, super.content);

  final _PaintFault fault;

  @override
  RenderText createRenderObject(BuildContext context) =>
      _PaintFaultRenderText(fault, content);
}

class _PaintFaultRenderText extends RenderText {
  _PaintFaultRenderText(this.fault, super.content);

  final _PaintFault fault;

  @override
  void paint(CellGrid grid) {
    if (fault.armed) {
      fault.armed = false;
      throw StateError('paint');
    }
    super.paint(grid);
  }
}

/// A mounted stage of one line that shows a number, and what drives it.
class _Scene {
  _Scene({
    Sink<List<int>>? sink,
    void Function(FrameRecord frame)? onFrame,
    Component Function(String content) line = Text.new,
  }) {
    addTearDown(binding.dispose);
    binding.attachRoot(
      Stage(
        width: 8,
        height: 1,
        sink: sink ?? RecordingSink(),
        onFrame: onFrame,
        children: [_Live((s) => _live = s, (n) => line('n$n'))],
      ),
    );
  }

  final owner = RecordingBuildOwner();
  late final binding = TreeBinding(owner: owner);
  late final _LiveState _live;

  StageElement get stage => binding.rootElement! as StageElement;

  /// Shows [n] in a frame of its own, and expects that it reports nothing.
  void show(int n) => expect(failToShow(n), isEmpty);

  /// Shows [n] in a frame of its own, and returns what that frame reported.
  List<Object> failToShow(int n) {
    _live.set(n);
    return reportedBy(binding, binding.pump);
  }
}

void main() {
  test('after 100 frames the last record is that of the last frame', () {
    final scene = _Scene();
    for (var i = 1; i <= 99; i++) {
      scene.show(i);
    }

    final last = scene.stage.lastFrame!;
    expect(last.index, 99);
    final owner = scene.stage.region.owner! as StageRenderOwner;
    expect(owner.lastFrame, same(last));
  });

  test('a stage lets go of every record but the last', () async {
    // Holds no record itself.
    final records = <WeakReference<FrameRecord>>[];
    final scene = _Scene(onFrame: (frame) => records.add(WeakReference(frame)));
    for (var i = 1; i <= 99; i++) {
      scene.show(i);
    }
    expect(records, hasLength(100));

    // Nothing asks for a collection, so allocate until there was one.
    final earlier = records.take(99);
    bool isHeld(WeakReference<FrameRecord> record) => record.target != null;
    for (var i = 0; i < 1000 && earlier.any(isHeld); i++) {
      List.filled(200000, i);
      await Future<void>.delayed(Duration.zero);
    }

    expect(earlier.where(isHeld), isEmpty);
    expect(scene.stage.lastFrame, isNotNull);
    expect(records.last.target, same(scene.stage.lastFrame));
  });

  test('onFrame receives every record in order, and the last one it received '
      'is the one the stage keeps', () {
    final records = <FrameRecord>[];
    final scene = _Scene(onFrame: records.add);
    expect(scene.stage.lastFrame, same(records.last));

    for (var i = 1; i <= 3; i++) {
      scene.show(i);
      expect(scene.stage.lastFrame, same(records.last));
    }
    // A repaint that changes no cell is recorded too.
    scene.stage.region.markNeedsPaint();
    scene.binding.pump();
    expect(records.last.bytes, isEmpty);
    expect(scene.stage.lastFrame, same(records.last));
    scene.show(4);
    expect(scene.stage.lastFrame, same(records.last));

    expect(records.map((frame) => frame.index), [0, 1, 2, 3, 4, 5]);
  });

  test('the record of a frame whose sink threw is kept by the stage, does not '
      'reach onFrame, and has used its index', () {
    final records = <FrameRecord>[];
    final sink = _FaultySink();
    final scene = _Scene(sink: sink, onFrame: records.add);

    sink.armed = true;
    expect(scene.failToShow(1), [isA<StateError>()]);

    expect(records.map((frame) => frame.index), [0]);
    expect(scene.stage.lastFrame!.index, 1);
    expect(scene.stage.lastFrame!.bytes, isNotEmpty);

    scene.show(2);

    expect(records.map((frame) => frame.index), [0, 2]);
    expect(scene.stage.lastFrame, same(records.last));
  });

  test('the record of frame 0 is kept by the stage when the sink threw on the '
      'first payload', () {
    final records = <FrameRecord>[];
    final sink = _FaultySink()..armed = true;
    final binding = TreeBinding(owner: RecordingBuildOwner());
    addTearDown(binding.dispose);
    expect(
      reportedBy(
        binding,
        () => binding.attachRoot(
          Stage(
            width: 8,
            height: 1,
            sink: sink,
            onFrame: records.add,
            children: const [Text('a')],
          ),
        ),
      ),
      [isA<StateError>()],
    );

    expect(records, isEmpty);
    final stage = binding.rootElement! as StageElement;
    expect(stage.lastFrame!.index, 0);
    expect(stage.lastFrame!.bytes, isNotEmpty);

    stage.region.markNeedsPaint();
    binding.pump();

    expect(records.map((frame) => frame.index), [1]);
    expect(stage.lastFrame, same(records.single));
  });

  test('a later frame that threw in paint leaves the last record as it was '
      'and uses no index', () {
    final records = <FrameRecord>[];
    final fault = _PaintFault();
    final scene = _Scene(
      onFrame: records.add,
      line: (content) => _PaintFaultText(fault, content),
    );
    scene.show(1);
    final before = scene.stage.lastFrame!;
    expect(before.index, 1);

    fault.armed = true;
    expect(scene.failToShow(2), [isA<StateError>()]);

    expect(scene.stage.lastFrame, same(before));
    expect(records, hasLength(2));

    scene.show(3);

    expect(records.map((frame) => frame.index), [0, 1, 2]);
    expect(scene.stage.lastFrame, same(records.last));
  });

  test('there is no last record when frame 0 threw before it was '
      'recorded', () {
    final binding = TreeBinding(owner: RecordingBuildOwner());
    addTearDown(binding.dispose);
    expect(
      reportedBy(
        binding,
        () => binding.attachRoot(
          Stage(
            width: 8,
            height: 1,
            sink: RecordingSink(),
            children: const [_FaultyText('a')],
          ),
        ),
      ),
      [isA<StateError>()],
    );
    final stage = binding.rootElement! as StageElement;
    expect(stage.lastFrame, isNull);

    binding.pump();

    expect(stage.lastFrame!.index, 0);
  });

  test('the record of a frame whose onFrame threw is kept by the stage', () {
    final records = <FrameRecord>[];
    var armed = false;
    final scene = _Scene(
      onFrame: (frame) {
        records.add(frame);
        if (!armed) return;
        armed = false;
        throw StateError('onFrame');
      },
    );

    armed = true;
    expect(scene.failToShow(1), [isA<StateError>()]);

    expect(scene.stage.lastFrame, same(records.last));
    expect(scene.stage.lastFrame!.index, 1);

    scene.show(2);

    expect(scene.stage.lastFrame, same(records.last));
    expect(scene.stage.lastFrame!.index, 2);
  });

  test('a relayout asked for in the layout of a frame whose sink throws gets '
      'one follow-up', () async {
    final sink = _FaultySink();
    final layouts = <String>[];
    final scene = _Scene(
      sink: sink,
      line: (content) =>
          content == 'n0' ? Text(content) : _RelayoutText(layouts, content),
    );
    await pumpEventQueue();
    expect(scene.stage.flushCount, 0);

    sink.armed = true;
    expect(scene.failToShow(1), [isA<StateError>()]);
    expect(layouts, ['n1']);
    expect(scene.stage.flushCount, 1);

    await pumpEventQueue();

    expect(layouts, ['n1', 'n1']);
    expect(scene.stage.flushCount, 2);
    expect(scene.owner.errors, hasLength(1));

    await pumpEventQueue();

    expect(scene.stage.flushCount, 2, reason: 'no other frame is scheduled');
  });

  test('the demo counts the records it collected through onFrame', () async {
    final library = (await Isolate.resolvePackageUri(
      Uri.parse('package:genesis_typesetting/genesis_typesetting.dart'),
    ))!;
    final demo = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/demo.dart',
      '--demo',
    ], workingDirectory: Directory.fromUri(library.resolve('..')).path);

    expect(demo.exitCode, 0, reason: '${demo.stderr}');
    expect(
      demo.stderr,
      allOf(contains('summary frames=11 '), contains(' updateFrames=10 ')),
    );
  });

  test('no source file and no line of the README names a list of '
      'frames', () async {
    final library = (await Isolate.resolvePackageUri(
      Uri.parse('package:genesis_typesetting/genesis_typesetting.dart'),
    ))!;
    final sources = Directory.fromUri(library.resolve('.'))
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(sources, hasLength(greaterThan(5)));

    for (final file in [
      ...sources,
      File.fromUri(library.resolve('../README.md')),
    ]) {
      final text = file.readAsStringSync();
      for (final gone in [
        '[frames]',
        '.frames',
        'get frames',
        'List<FrameRecord>',
        '`frames`',
      ]) {
        expect(text, isNot(contains(gone)), reason: file.path);
      }
    }
  });
}
