// Guards which frame record a stage keeps: that of its last frame, also when
// the sink or `onFrame` threw, and how a test collects more of them.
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

/// A mounted stage of one line that shows a number, and what drives it.
class _Scene {
  _Scene({Sink<List<int>>? sink, void Function(FrameRecord frame)? onFrame}) {
    addTearDown(binding.dispose);
    binding.attachRoot(
      Stage(
        width: 8,
        height: 1,
        sink: sink ?? RecordingSink(),
        onFrame: onFrame,
        children: [_Live((s) => _live = s, (n) => Text('n$n'))],
      ),
    );
  }

  final binding = TreeBinding();
  late final _LiveState _live;

  StageElement get stage => binding.rootElement! as StageElement;

  /// Shows [n] in a frame of its own.
  void show(int n) {
    _live.set(n);
    binding.pump();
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
    expect(() => scene.show(1), throwsStateError);

    expect(records.map((frame) => frame.index), [0]);
    expect(scene.stage.lastFrame!.index, 1);
    expect(scene.stage.lastFrame!.bytes, isNotEmpty);

    scene.show(2);

    expect(records.map((frame) => frame.index), [0, 2]);
    expect(scene.stage.lastFrame, same(records.last));
  });

  test('there is no last record when frame 0 threw before it was '
      'recorded', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    expect(
      () => binding.attachRoot(
        Stage(
          width: 8,
          height: 1,
          sink: RecordingSink(),
          children: const [_FaultyText('a')],
        ),
      ),
      throwsStateError,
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
    expect(() => scene.show(1), throwsStateError);

    expect(scene.stage.lastFrame, same(records.last));
    expect(scene.stage.lastFrame!.index, 1);

    scene.show(2);

    expect(scene.stage.lastFrame, same(records.last));
    expect(scene.stage.lastFrame!.index, 2);
  });
}
