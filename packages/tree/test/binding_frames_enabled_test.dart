// What a binding does while its frames are disabled, and when they are enabled
// again.
import 'dart:async';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

class _Count extends StateNotifier<int> {
  _Count() : super(0);

  void add() => state++;
}

/// Shows a field of the count it watches and of its own marks.
class _Value extends StatefulComponent {
  const _Value(this.scene);

  final _Scene scene;

  @override
  State<_Value> createState() => _ValueState();
}

class _ValueState extends State<_Value> {
  int _marks = 0;

  @override
  void initState() {
    component.scene
      .._state = this
      ..onInit?.call();
  }

  @override
  Component build(BuildContext context) {
    component.scene.builds++;
    return Field('value', _marks + context.watch<int>());
  }
}

/// A binding on an owner that counts, and the root of one document.
class _Scene extends RecordingBuildOwner {
  _Scene() {
    addTearDown(() {
      binding.dispose();
      count.dispose();
    });
  }

  late final TreeBinding binding = TreeBinding(owner: this);
  final _Count count = _Count();
  int builds = 0;
  int paints = 0;

  /// How many frames have run: each flushes once.
  int frames = 0;

  void Function()? onInit;
  void Function()? onPaint;

  /// Called after each report is kept. What it throws leaves [reportError].
  void Function()? onReport;
  late _ValueState _state;

  late final Component root = StateNotifierProvider<_Count, int>.value(
    value: count,
    child: Document(
      painter: RecordingPainter((_) {
        paints++;
        onPaint?.call();
      }),
      child: _Value(this),
    ),
  );

  /// Mounts [component], or [root], runs its first frame and forgets what was
  /// counted.
  void attach([Component? component]) {
    binding.attachRoot(component ?? root);
    builds = paints = frames = 0;
  }

  /// Changes the value that is shown, which asks for a frame at once.
  void mark() => _state.setState(() => _state._marks++);

  /// Makes every paint mark the value and throw.
  void failEveryPaint() => onPaint = () {
    // Bounded, so that a fault fails the test and does not hang it.
    if (paints > 10) return;
    mark();
    throw StateError('painter');
  };

  @override
  List<Element> flush() {
    frames++;
    return super.flush();
  }

  @override
  void reportError(TreeErrorDetails details) {
    super.reportError(details);
    onReport?.call();
  }
}

/// The root of a render tree of one object, painted by [owner].
class _Surface extends RenderComponent {
  const _Surface(this.owner);

  final RenderOwner owner;

  @override
  RenderElement createElement() => _SurfaceElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _Shape();
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);

  @override
  RenderOwner createRenderOwner() => (component as _Surface).owner;
}

class _Shape extends RenderObject {}

/// Counts its paints in the scene it is given, and calls [onFlush] at the
/// start of each render step.
class _SurfaceOwner extends PaintingRenderOwner {
  _SurfaceOwner(_Scene scene)
    : super((_) {
        scene.paints++;
        scene.onPaint?.call();
      });

  void Function()? onFlush;

  @override
  void flush(List<Element> rebuilt) {
    onFlush?.call();
    super.flush(rebuilt);
  }
}

void main() {
  late _Scene scene;
  late TreeBinding binding;

  setUp(() {
    scene = _Scene();
    binding = scene.binding;
  });

  group('with frames disabled', () {
    test('a change marks its watcher, and the next pump builds and paints '
        'once', () async {
      scene.attach();
      binding.framesEnabled = false;
      scene.count.add();
      await pumpEventQueue();
      expect(scene.needsFlush, isTrue);
      expect((scene.builds, scene.paints, scene.frames), (0, 0, 0));

      binding.pump();
      expect((scene.builds, scene.paints), (1, 1));
    });

    test('scheduleFrame runs no frame', () async {
      scene.attach();
      binding
        ..framesEnabled = false
        ..scheduleFrame();
      await pumpEventQueue();
      expect(scene.frames, 0);
    });

    test('attachRoot has painted the first frame when it returns', () async {
      binding
        ..framesEnabled = false
        ..attachRoot(scene.root);
      expect(scene.paints, 1);
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('a frame that reports schedules none, and the next pump serves what '
        'was marked during it', () async {
      scene.attach();
      binding.framesEnabled = false;
      scene
        ..onPaint = () {
          scene
            ..onPaint = null
            ..mark();
          throw StateError('painter');
        }
        ..mark();
      binding.pump();
      await pumpEventQueue();
      expect(scene.takeErrors(), hasLength(1));
      expect((scene.builds, scene.frames), (1, 1));

      binding.pump();
      expect((scene.builds, scene.paints), (2, 2));
      expect(scene.errors, isEmpty);
    });

    test('a frame that reports nothing and leaves work over schedules none, '
        'and the next pump serves it', () async {
      scene.attach();
      binding.framesEnabled = false;
      scene
        ..onPaint = () {
          scene
            ..onPaint = null
            ..mark();
        }
        ..mark();
      binding.pump();
      await pumpEventQueue();
      expect((scene.builds, scene.frames), (1, 1));
      expect(scene.needsFlush, isTrue);

      binding.pump();
      expect((scene.builds, scene.paints), (2, 2));
      expect(scene.needsFlush, isFalse);
    });
  });

  group('disabling frames', () {
    test('from inside a frame leaves what that frame left over to the next '
        'pump', () async {
      scene
        ..attach()
        ..onPaint = () {
          binding.framesEnabled = false;
          scene
            ..onPaint = null
            ..mark();
        }
        ..mark();
      await pumpEventQueue();
      expect(binding.framesEnabled, isFalse);
      expect((scene.builds, scene.frames), (1, 1));
      expect(scene.needsFlush, isTrue);

      binding.pump();
      expect((scene.builds, scene.paints), (2, 2));
      expect(scene.needsFlush, isFalse);
    });

    test('keeps a frame that only scheduleFrame asked for as owed', () async {
      scene.attach();
      binding
        ..scheduleFrame()
        ..framesEnabled = false;
      await pumpEventQueue();
      expect(scene.frames, 0);
      expect(scene.needsFlush, isFalse);

      binding.framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('withdraws a scheduled frame, which the next pump serves', () async {
      scene
        ..attach()
        ..mark();
      binding.framesEnabled = false;
      await pumpEventQueue();
      expect((scene.builds, scene.paints), (0, 0));

      binding.pump();
      expect((scene.builds, scene.paints), (1, 1));
    });

    test('and enabling them in the same turn runs one frame, and not in the '
        'withdrawn microtask', () async {
      scene
        ..attach()
        ..mark();
      binding.framesEnabled = false;
      int? afterWithdrawn;
      scheduleMicrotask(() => afterWithdrawn = scene.frames);
      binding.framesEnabled = true;
      await pumpEventQueue();
      expect(afterWithdrawn, 0);
      expect(scene.frames, 1);
    });

    test('and enabling them leaves a follow-up a follow-up', () async {
      scene
        ..attach()
        ..failEveryPaint()
        ..mark();
      binding
        ..pump()
        ..framesEnabled = false
        ..framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 2);
    });
  });

  group('enabling frames', () {
    test('runs an owed frame in a microtask', () async {
      scene.attach();
      binding
        ..framesEnabled = false
        ..scheduleFrame();
      await pumpEventQueue();
      binding.framesEnabled = true;
      expect(scene.frames, 0);
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('runs none when nothing is owed', () async {
      scene.attach();
      binding
        ..framesEnabled = false
        ..framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 0);
    });

    test('runs none when a pump has served the owed frame', () async {
      scene.attach();
      binding
        ..framesEnabled = false
        ..scheduleFrame()
        ..pump()
        ..framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('runs none for a request made in a withdrawn follow-up that reported '
        'too', () async {
      scene
        ..attach()
        ..onPaint = () {
          binding.scheduleFrame();
          throw StateError('painter');
        }
        ..mark();
      binding
        ..pump()
        ..framesEnabled = false;
      scene.mark();
      binding.pump();
      expect(scene.takeErrors(), hasLength(2));
      expect(scene.needsFlush, isFalse);

      binding.framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 2);
    });

    test('runs none for a request made in a frame that throws', () async {
      scene
        ..attach()
        ..onPaint = () {
          binding.scheduleFrame();
          throw StateError('painter');
        }
        ..onReport = () => throw StateError('report');
      binding.framesEnabled = false;
      scene.mark();
      expect(
        binding.pump,
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'report'),
        ),
      );
      expect(scene.takeErrors(), hasLength(1));
      expect(scene.needsFlush, isFalse);

      binding.framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('runs one when only the owner needs a flush', () async {
      scene
        ..attach()
        ..failEveryPaint()
        ..mark();
      binding.pump();
      await pumpEventQueue();
      expect(scene.frames, 2);
      expect(scene.needsFlush, isTrue);

      scene.onPaint = null;
      binding
        ..framesEnabled = false
        ..framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 3);
      expect(scene.needsFlush, isFalse);
    });

    test('runs one when only a render owner needs a paint', () async {
      final surface = _SurfaceOwner(scene);
      scene
        ..attach(_Surface(surface))
        ..onPaint = () {
          if (scene.paints > 10) return;
          surface.root!.markNeedsPaint();
          throw StateError('painter');
        };
      surface.root!.markNeedsPaint();
      binding.pump();
      await pumpEventQueue();
      expect((scene.frames, scene.paints), (2, 2));
      expect(surface.needsPaint, isTrue);
      expect(surface.needsFlush, isFalse);
      expect(scene.needsFlush, isFalse);

      scene.onPaint = null;
      binding
        ..framesEnabled = false
        ..framesEnabled = true;
      expect(scene.frames, 2);
      await pumpEventQueue();
      expect((scene.frames, scene.paints), (3, 3));
      expect(surface.needsPaint, isFalse);
    });

    test('runs one when only a render owner needs a children list', () async {
      final surface = _SurfaceOwner(scene);
      scene.attach(_Surface(surface));
      surface
        ..onFlush = (() => throw StateError('render'))
        ..markAllChildrenDirty();
      binding.pump();
      await pumpEventQueue();
      expect(scene.frames, 1);
      expect(surface.needsFlush, isTrue);
      expect(surface.needsPaint, isFalse);
      expect(scene.needsFlush, isFalse);

      surface.onFlush = null;
      binding
        ..framesEnabled = false
        ..framesEnabled = true;
      expect(scene.frames, 1);
      await pumpEventQueue();
      expect(scene.frames, 2);
      expect(surface.needsFlush, isFalse);
    });

    test('after a frame that reported runs an ordinary frame, with a '
        'follow-up of its own', () async {
      scene.attach();
      binding.framesEnabled = false;
      scene
        ..failEveryPaint()
        ..mark();
      binding.pump();
      await pumpEventQueue();
      expect(scene.frames, 1);

      binding.framesEnabled = true;
      await pumpEventQueue();
      expect(scene.frames, 3);
    });

    test('from inside a frame that leaves nothing over buys none', () async {
      final surface = _SurfaceOwner(scene);
      scene.attach(_Surface(surface));
      // The paint is still owed when the render step enables frames, and the
      // same frame serves it.
      surface.onFlush = () {
        surface.root!.markNeedsPaint();
        binding.framesEnabled = true;
      };
      binding
        ..framesEnabled = false
        ..pump();
      surface.onFlush = null;
      await pumpEventQueue();
      expect(binding.framesEnabled, isTrue);
      expect((scene.frames, scene.paints), (1, 1));
    });

    test('while the root mounts buys none beside the first frame', () async {
      binding
        ..framesEnabled = false
        ..scheduleFrame();
      scene.onInit = () => binding.framesEnabled = true;
      binding.attachRoot(scene.root);
      await pumpEventQueue();
      expect(binding.framesEnabled, isTrue);
      expect((scene.frames, scene.paints), (1, 1));
    });
  });

  test('a binding whose switch is never set schedules a frame for a '
      'mark', () async {
    scene.attach();
    expect(binding.framesEnabled, isTrue);
    scene.mark();
    await pumpEventQueue();
    expect((scene.frames, scene.builds, scene.paints), (1, 1, 1));
  });

  test('setting the value it has does nothing', () async {
    scene.attach();
    binding.framesEnabled = true;
    await pumpEventQueue();
    expect(scene.frames, 0);

    binding
      ..framesEnabled = false
      ..framesEnabled = false;
    await pumpEventQueue();
    expect(binding.framesEnabled, isFalse);
    expect(scene.frames, 0);
  });

  test('setting true while it is true runs no frame for work that is left '
      'owed', () async {
    scene
      ..attach()
      ..failEveryPaint()
      ..mark();
    binding.pump();
    await pumpEventQueue();
    expect(scene.frames, 2);
    expect(scene.needsFlush, isTrue);

    scene.onPaint = null;
    binding.framesEnabled = true;
    await pumpEventQueue();
    expect(scene.frames, 2);
    expect(scene.needsFlush, isTrue);
  });

  test('setting it on a disposed binding does nothing', () {
    scene.attach();
    binding.dispose();
    expect(() => binding.framesEnabled = false, returnsNormally);
    expect(binding.framesEnabled, isTrue);
  });
}
