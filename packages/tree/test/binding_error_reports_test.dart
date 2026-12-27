// When a binding delivers the errors filed with its owner, and what an
// override of reportError may do in a frame. The owner's side is in
// error_reports_test.dart.
import 'dart:async';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Shows a field of the value it was last given, and calls [onBuild] in each
/// build.
class _Value extends StatefulComponent {
  const _Value(this.scene);

  final _Scene scene;

  @override
  State<_Value> createState() => _ValueState();
}

class _ValueState extends State<_Value> {
  int _value = 0;

  @override
  void initState() {
    component.scene
      .._state = this
      ..onInit?.call();
  }

  @override
  Component build(BuildContext context) {
    component.scene
      ..builds += 1
      ..onBuild?.call();
    return Field('value', _value);
  }

  @override
  void dispose() => component.scene.onDispose?.call();
}

/// One document under a binding, on an owner that records and then calls
/// [onReport].
class _Scene extends RecordingBuildOwner {
  _Scene() {
    addTearDown(() {
      onReport = onDispose = null;
      binding.dispose();
    });
  }

  late final TreeBinding binding = TreeBinding(owner: this);
  final events = <String>[];
  int builds = 0;

  /// How many frames have run: each flushes once.
  int frames = 0;

  /// No element between the one that calls it and the root holds what it
  /// throws.
  void Function()? onInit;
  void Function()? onBuild;
  void Function()? onPaint;
  void Function()? onDispose;
  void Function()? onReport;
  late _ValueState _state;

  late final Component root = Document(
    painter: RecordingPainter((_) {
      events.add('paint');
      onPaint?.call();
    }),
    child: _Value(this),
  );

  /// Mounts [root], runs its first frame and forgets what was recorded.
  void attach() {
    binding.attachRoot(root);
    events.clear();
    builds = frames = 0;
  }

  /// How often the document of [root] was painted.
  int get paints => events.where((event) => event == 'paint').length;

  @override
  List<Element> flush() {
    frames++;
    return super.flush();
  }

  /// Changes the value that is shown, which asks for a frame.
  void change() => _state.setState(() => _state._value++);

  /// Files a report that is told apart by [name].
  void file(String name) => fileError(TreeErrorDetails(exception: name));

  /// The exceptions reported since the last call.
  List<Object> takeExceptions() => [
    for (final report in takeErrors()) report.exception,
  ];

  @override
  void reportError(TreeErrorDetails details) {
    super.reportError(details);
    events.add('report');
    onReport?.call();
  }
}

/// Builds what [builder] returns.
class _Build extends StatelessComponent {
  const _Build(this.builder);

  final Component Function(BuildContext context) builder;

  @override
  Component build(BuildContext context) => builder(context);
}

/// Shows its children, and has no data of its own.
class _Group extends MultiChildComponent {
  const _Group(List<Component> children) : super(children: children);
}

/// The root of a render tree of its own on [renderOwner], or an object in one
/// without it. It holds [child], and calls [onChildren] when the children of
/// its object change.
class _Surface extends RenderComponent {
  const _Surface({this.renderOwner, this.onChildren, this.child});

  final RenderOwner? renderOwner;
  final void Function()? onChildren;
  final Component? child;

  @override
  RenderElement createElement() => _SurfaceElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _Shape(onChildren);
}

class _Shape extends RenderObject {
  _Shape(this.onChildren);

  final void Function()? onChildren;

  @override
  void childrenChanged() => onChildren?.call();
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);

  Element? _child;

  @override
  RenderOwner? createRenderOwner() => (component as _Surface).renderOwner;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _reconcile();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _reconcile();
  }

  void _reconcile() {
    final child = (component as _Surface).child;
    _child = updateChild(_child, child, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    if (_child case final child?) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

/// Calls [onFlush] at the start of each render step.
class _FlushingOwner extends PaintingRenderOwner {
  _FlushingOwner(this.onFlush) : super((_) {});

  void Function()? onFlush;

  @override
  void flush(List<Element> rebuilt) {
    onFlush?.call();
    super.flush(rebuilt);
  }
}

class _Count extends StateNotifier<int> {
  _Count() : super(0);

  void add() => state++;
}

Matcher _stateError(String message) => isA<StateError>().having(
  (error) => error.message,
  'message',
  contains(message),
);

/// What [call] throws, or null.
Object? _errorOf(void Function() call) {
  try {
    call();
  } catch (error) {
    return error;
  }
  return null;
}

/// What a report names for the element of [component] in the tree of
/// [binding]: that element, those above it, and the wrapper of the binding.
List<Object> _chainOf(TreeBinding binding, Component component) {
  final path = <Element>[];
  bool find(Element element) {
    path.add(element);
    if (identical(element.component, component)) return true;
    var found = false;
    element.visitChildren((child) {
      if (!found) found = find(child);
    });
    if (!found) path.removeLast();
    return found;
  }

  expect(find(binding.rootElement!), isTrue);
  return [
    for (final element in path.reversed)
      '${element.component.runtimeType}#${element.elementId}',
    startsWith('_BindingScope#'),
  ];
}

void main() {
  group('a pump', () {
    test('delivers what its build step filed after its paint step', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.events.add('build');
          scene.file('filed');
        }
        ..change()
        ..binding.pump();
      expect(scene.events, ['build', 'paint', 'report']);
      expect(scene.takeExceptions(), ['filed']);
    });

    for (final overrideThrows in [false, true]) {
      test(
        'whose painter throws reports that after what was filed before it'
        '${overrideThrows ? ', and throws the error of an override' : ''}',
        () {
          final scene = _Scene()..attach();
          scene
            ..onBuild = (() => scene.file('filed'))
            ..onPaint = (() => throw StateError('painter'))
            ..change();
          if (overrideThrows) {
            scene.onReport = () => throw StateError('override');
            expect(scene.binding.pump, throwsA(_stateError('override')));
          } else {
            scene.binding.pump();
          }
          expect(scene.events, ['paint', 'report', 'report']);
          expect(scene.takeExceptions(), ['filed', _stateError('painter')]);
        },
      );
    }

    test('whose build throws delivers once, when the frame is over', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.file('filed');
          // Runs in the frame, after the flush.
          scene.binding.deferMark(() => scene.events.add('after the flush'));
          throw StateError('build');
        }
        ..change();
      scene.binding.pump();
      expect(scene.events, ['after the flush', 'paint', 'report', 'report']);
      expect(scene.takeExceptions(), ['filed', _stateError('build')]);

      scene
        ..onBuild = null
        ..binding.pump();
      expect(scene.errors, isEmpty);
    });

    test('that a build is refused leaves the reports in place', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.file('filed');
          expect(scene.binding.pump, throwsStateError);
          expect(scene.binding.detachRoot, throwsStateError);
          expect(scene.flush, throwsStateError);
          expect(scene.errors, isEmpty);
        }
        ..change()
        ..binding.pump();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('delivers again on its own in the frame a mark schedules', () async {
      final scene = _Scene()..attach();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..change();
      await pumpEventQueue();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('leaves the owner free to deliver outside a frame', () {
      final scene = _Scene()
        ..attach()
        ..file('filed')
        ..finalizeTree();
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  group('a step that throws', () {
    test('a paint that throws is reported and the other renderer '
        'paints', () async {
      final scene = _Scene();
      late BuildContext live;
      var value = 0;
      var fail = false;
      var others = 0;
      final failing = RecordingPainter((_) {
        if (fail) throw StateError('painter');
      });
      final other = RecordingPainter((_) => others++);
      scene.binding.attachRoot(
        _Build((context) {
          live = context;
          value++;
          return _Group([
            Document(painter: failing, child: Field('a', value)),
            Document(painter: other, child: Field('b', value)),
          ]);
        }),
      );
      scene.frames = 0;

      fail = true;
      live.markNeedsRebuild();
      scene.binding.pump();
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('painter'));
      expect(report.library, 'genesis_tree');
      expect(report.context, startsWith('running the paint step of '));
      expect(report.stack, isNotNull);
      expect(others, 2);
      await pumpEventQueue();
      expect(scene.frames, 1);
    });

    test('a render step that throws is reported and asks for no frame by '
        'itself', () async {
      final scene = _Scene();
      late BuildContext live;
      var grown = false;
      var fail = false;
      final calls = <String>[];
      final failing = PaintingRenderOwner((_) {});
      var shown = 0;
      final other = PaintingRenderOwner((root) => shown = root.children.length);
      scene.binding.attachRoot(
        _Build((context) {
          live = context;
          final child = grown ? const _Surface() : null;
          return _Group([
            _Surface(
              renderOwner: failing,
              onChildren: () {
                calls.add(fail ? 'throws' : 'returns');
                if (!fail) return;
                fail = false;
                throw StateError('children');
              },
              child: child,
            ),
            _Surface(renderOwner: other, child: child),
          ]);
        }),
      );
      calls.clear();
      scene.frames = 0;

      grown = fail = true;
      live.markNeedsRebuild();
      scene.binding.pump();
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('children'));
      expect(report.context, 'running the render step of PaintingRenderOwner');
      expect(shown, 1);
      await pumpEventQueue();
      expect(scene.frames, 1);
      expect(failing.needsFlush, isTrue);

      scene.binding.scheduleFrame();
      await pumpEventQueue();
      expect(scene.frames, 2);
      expect(calls, ['throws', 'returns']);
      expect(failing.needsFlush, isFalse);
      expect(scene.errors, isEmpty);
    });

    test('a held mark that throws in a frame is reported and the next one '
        'runs', () {
      final scene = _Scene()..attach();
      scene
        ..change()
        ..onBuild = () {
          scene.binding
            ..deferMark(() => throw StateError('mark'))
            ..deferMark(() => scene.events.add('next'));
        }
        ..binding.pump();
      expect(scene.events, ['next', 'paint', 'report']);
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('mark'));
      expect(report.context, 'running a mark that was held');
      expect(report.elements, isEmpty);
    });

    test('a held mark that throws outside a frame is reported after the others '
        'ran', () async {
      final scene = _Scene()..attach();
      final uncaught = <Object>[];
      runZonedGuarded(
        () => scene.binding
          ..deferMark(() => throw StateError('mark'))
          ..deferMark(() => scene.events.add('next')),
        (error, _) => uncaught.add(error),
      );
      await pumpEventQueue();
      expect(uncaught, isEmpty);
      expect(scene.events, ['next', 'report']);
      expect(scene.takeExceptions(), [_stateError('mark')]);
      expect(scene.frames, 0);
    });

    test('a held mark that throws outside a frame has an override that throws '
        'reach the zone', () async {
      final scene = _Scene()..attach();
      scene.onReport = () => throw StateError('override');
      final uncaught = <Object>[];
      runZonedGuarded(
        () => scene.binding
          ..deferMark(() => throw StateError('one'))
          ..deferMark(() => throw StateError('two')),
        (error, _) => uncaught.add(error),
      );
      await pumpEventQueue();
      expect(uncaught, [_stateError('override')]);
      expect(scene.takeExceptions(), [_stateError('one'), _stateError('two')]);
    });

    // What a held mark, or the override that gets its error, marks outside a
    // frame. The frame it asks for is no follow-up: that one fails too, and
    // still buys its own.
    for (final byOverride in [false, true]) {
      test('what ${byOverride ? 'an override' : 'a held mark'} marks when a '
          'held mark throws outside a frame gets an ordinary frame', () async {
        final scene = _Scene()..attach();
        scene
          ..onPaint = () {
            if (scene.paints > 10) return;
            scene.change();
            throw StateError('painter');
          }
          ..onReport = () {
            scene.onReport = null;
            if (byOverride) scene.change();
          }
          ..binding.deferMark(() {
            if (!byOverride) scene.change();
            throw StateError('mark');
          });
        await pumpEventQueue();
        expect((scene.builds, scene.paints, scene.frames), (2, 2, 2));
        expect(scene.takeExceptions(), [
          _stateError('mark'),
          _stateError('painter'),
          _stateError('painter'),
        ]);
      });
    }

    test('a painter that marks and throws in every paint paints '
        'twice', () async {
      final scene = _Scene()..attach();
      scene
        ..onPaint = () {
          // Bounded, so that a fault fails the test and does not hang it.
          if (scene.paints > 10) return;
          scene.change();
          throw StateError('painter');
        }
        ..change()
        ..binding.pump();
      await pumpEventQueue();
      expect((scene.paints, scene.frames), (2, 2));
      expect(scene.takeErrors(), hasLength(2));

      // What was marked is served by the next frame that is asked for.
      scene
        ..onPaint = null
        ..binding.scheduleFrame();
      await pumpEventQueue();
      expect((scene.paints, scene.frames), (3, 3));
    });

    group('a painter that marks and throws in every paint', () {
      late _Scene scene;
      setUp(() {
        scene = _Scene()..attach();
        scene.onPaint = () {
          if (scene.paints > 10) return;
          scene.change();
          throw StateError('painter');
        };
      });

      test('leaves the next setState to schedule a frame', () async {
        scene
          ..change()
          ..binding.pump();
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (2, 2));

        scene
          ..onPaint = null
          ..change();
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (3, 3));
      });

      test('gets no third frame when a pump overtakes the follow-up', () async {
        scene
          ..change()
          ..binding.pump()
          ..binding.pump();
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (2, 2));
      });

      test('gets a follow-up for the first frame of the next root, when '
          'detachRoot ended the one that was scheduled', () async {
        scene
          ..change()
          ..binding.pump()
          ..binding.detachRoot()
          ..binding.attachRoot(scene.root);
        expect((scene.paints, scene.frames), (2, 2));
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (3, 3));
      });
    });

    test('an override that marks after a failed paint gets one follow-up '
        'frame', () async {
      final scene = _Scene()..attach();
      scene
        ..onPaint = () {
          scene.onPaint = null;
          throw StateError('painter');
        }
        ..onReport = scene.change
        ..change()
        ..binding.pump();
      expect((scene.builds, scene.paints), (1, 1));
      await pumpEventQueue();
      expect((scene.builds, scene.paints, scene.frames), (2, 2, 2));
      expect(scene.takeErrors(), hasLength(1));
    });

    test('an override that throws after a paint that marked and threw ends '
        'it', () async {
      final scene = _Scene()..attach();
      scene
        ..onPaint = () {
          if (scene.paints > 10) return;
          scene.change();
          throw StateError('painter');
        }
        ..onReport = (() => throw StateError('override'))
        ..change();
      expect(scene.binding.pump, throwsA(_stateError('override')));
      await pumpEventQueue();
      expect((scene.paints, scene.frames), (1, 1));
    });

    test('a follow-up that reports nothing lets frames go on', () async {
      final scene = _Scene()..attach();
      scene
        ..onPaint = () {
          if (scene.paints > 2) return;
          scene.change();
          if (scene.paints == 1) throw StateError('painter');
        }
        ..change()
        ..binding.pump();
      await pumpEventQueue();
      expect((scene.paints, scene.frames), (3, 3));
      expect(scene.takeErrors(), hasLength(1));

      // And the next frame that reports has a follow-up again.
      scene
        ..onPaint = () {
          scene
            ..onPaint = null
            ..change();
          throw StateError('painter');
        }
        ..change();
      await pumpEventQueue();
      expect((scene.paints, scene.frames), (5, 5));
    });

    group('a call of scheduleFrame in a frame that reported counts as a '
        'mark', () {
      test('for a painter', () async {
        final scene = _Scene()..attach();
        scene
          ..onPaint = () {
            scene.binding.scheduleFrame();
            throw StateError('painter');
          }
          ..change()
          ..binding.pump();
        await pumpEventQueue();
        // The follow-up has nothing to paint.
        expect((scene.paints, scene.frames), (1, 2));
      });

      test('for an override', () async {
        final scene = _Scene()..attach();
        scene
          ..onPaint = (() => throw StateError('painter'))
          ..onReport = scene.binding.scheduleFrame
          ..change()
          ..binding.pump();
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (1, 2));
      });

      test('and buys none in a follow-up that reports too', () async {
        final scene = _Scene();
        scene
          ..onReport = scene.binding.scheduleFrame
          ..binding.attachRoot(
            _Surface(
              renderOwner: _FlushingOwner(() {
                if (scene.frames > 10) return;
                scene.binding.scheduleFrame();
                throw StateError('render');
              }),
            ),
          );
        await pumpEventQueue();
        expect(scene.frames, 2);
        expect(scene.takeErrors(), hasLength(2));
      });
    });

    test('every report of a frame is delivered before pump returns', () async {
      final scene = _Scene()..attach();
      var deferred = 0;
      scene
        ..onPaint = (() => throw StateError('painter'))
        ..onReport = () {
          if (deferred == 2) return;
          final name = 'mark ${++deferred}';
          scene.binding.deferMark(() => throw StateError(name));
        }
        ..change()
        ..binding.pump();
      expect(scene.takeExceptions(), [
        _stateError('painter'),
        _stateError('mark 1'),
        _stateError('mark 2'),
      ]);
      await pumpEventQueue();
      expect(scene.frames, 1);
      expect(scene.errors, isEmpty);
    });

    test('a mark made before the step that failed asks for no frame by '
        'itself', () async {
      final scene = _Scene();
      final first = _FlushingOwner(null);
      final second = _FlushingOwner(null);
      scene.binding.attachRoot(
        _Group([_Surface(renderOwner: first), _Surface(renderOwner: second)]),
      );
      scene.frames = 0;
      first.onFlush = () {
        first.onFlush = null;
        second.markAllChildrenDirty();
      };
      second.onFlush = () {
        second.onFlush = null;
        throw StateError('render');
      };

      scene.binding.pump();
      await pumpEventQueue();
      expect(scene.takeErrors(), hasLength(1));
      expect(scene.frames, 1);
      expect(second.needsFlush, isTrue);

      scene.binding.scheduleFrame();
      await pumpEventQueue();
      expect(scene.frames, 2);
      expect(second.needsFlush, isFalse);
    });

    test('a children list marked after the step that failed gets one follow-up '
        'frame', () async {
      final scene = _Scene();
      final failing = _FlushingOwner(null);
      void Function()? onPaint;
      final later = PaintingRenderOwner((_) => onPaint?.call());
      scene.binding.attachRoot(
        _Group([_Surface(renderOwner: failing), _Surface(renderOwner: later)]),
      );
      scene.frames = 0;
      failing.onFlush = () {
        failing.onFlush = null;
        throw StateError('render');
      };
      onPaint = () {
        onPaint = null;
        failing.markAllChildrenDirty();
      };

      later.root!.markNeedsPaint();
      scene.binding.pump();
      expect(scene.takeErrors(), hasLength(1));
      expect(failing.needsFlush, isTrue);
      await pumpEventQueue();
      expect(scene.frames, 2);
      expect(failing.needsFlush, isFalse);
    });

    group('a mark a painter deferred runs in the frame that fails', () {
      // A tree whose painter writes [count] in its next paint only, above
      // which an element watches it.
      late _Count count;
      late int builds;
      late _Scene scene;
      late Component watched;
      setUp(() {
        count = _Count();
        builds = 0;
        scene = _Scene()..onReport = (() => throw StateError('override'));
        watched = StateNotifierProvider<_Count, int>.value(
          value: count,
          child: _Build((context) {
            builds++;
            context.watch<int>();
            return scene.root;
          }),
        );
      });
      void writeOnce() => scene.onPaint = () {
        scene.onPaint = null;
        count.add();
      };

      test(', with a report filed before pump', () async {
        scene.binding.attachRoot(watched);
        builds = 0;
        scene.events.clear();
        writeOnce();
        scene
          ..change()
          ..file('filed');
        expect(scene.binding.pump, throwsA(_stateError('override')));
        await pumpEventQueue();
        expect((scene.paints, builds), (1, 0));

        scene.binding.pump();
        expect(builds, 1);
      });

      test(', with a report filed during the mount', () async {
        writeOnce();
        scene.onBuild = () {
          scene
            ..onBuild = null
            ..file('filed');
        };
        expect(
          () => scene.binding.attachRoot(watched),
          throwsA(_stateError('override')),
        );
        expect(scene.binding.rootElement, isNotNull);
        await pumpEventQueue();
        expect((scene.paints, builds, scene.frames), (1, 1, 1));

        scene.binding.pump();
        expect(builds, 2);
      });

      test(', and so does the one it defers', () async {
        scene
          ..onReport = null
          ..attach()
          ..onPaint = () {
            if (scene.paints > 10) return;
            scene.binding.deferMark(
              () => scene.binding.deferMark(scene.change),
            );
            throw StateError('painter');
          }
          ..change()
          ..binding.pump();
        await pumpEventQueue();
        expect((scene.paints, scene.frames), (2, 2));
        expect(scene.takeErrors(), hasLength(2));
      });
    });
  });

  group('the elements of the report of a step', () {
    for (final failing in [0, 1]) {
      test('a paint step that throws names the document it came from, '
          'the ${failing == 0 ? 'first' : 'second'} of two', () {
        final scene = _Scene();
        final documents = [
          for (var i = 0; i < 2; i++)
            Document(
              painter: RecordingPainter((_) {
                if (i == failing) throw StateError('painter');
              }),
              child: Field('value', i),
            ),
        ];
        scene.binding.attachRoot(_Group(documents));
        final report = scene.takeErrors().single;
        expect(report.exception, _stateError('painter'));
        expect(
          report.elements,
          equals(_chainOf(scene.binding, documents[failing])),
        );
        expect(
          report.elements,
          isNot(equals(_chainOf(scene.binding, documents[1 - failing]))),
        );
      });
    }

    test('a render step that throws names its render root and those above '
        'it', () {
      final scene = _Scene();
      final surface = _Surface(
        renderOwner: PaintingRenderOwner((_) {}),
        onChildren: () => throw StateError('children'),
        child: const _Surface(),
      );
      scene.binding.attachRoot(_Build((_) => surface));
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('children'));
      expect(report.context, 'running the render step of PaintingRenderOwner');
      expect(report.elements, equals(_chainOf(scene.binding, surface)));
    });

    test('a paint step that throws names its render root under a renderer '
        'that is no document', () {
      final scene = _Scene();
      final surface = _Surface(
        renderOwner: PaintingRenderOwner((_) => throw StateError('painter')),
      );
      scene.binding.attachRoot(_Build((_) => surface));
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('painter'));
      expect(report.context, 'running the paint step of PaintingRenderOwner');
      expect(report.elements, equals(_chainOf(scene.binding, surface)));
    });

    test('a step that throws names at most twelve elements', () {
      final scene = _Scene();
      final document = Document(
        painter: RecordingPainter((_) => throw StateError('painter')),
        child: const Field('value', 0),
      );
      Component root = document;
      for (var i = 0; i < 14; i++) {
        final child = root;
        root = _Build((_) => child);
      }
      scene.binding.attachRoot(root);
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('painter'));
      expect(report.elements, hasLength(12));
      expect(
        report.elements,
        equals(_chainOf(scene.binding, document).take(12).toList()),
      );
    });

    for (final byParent in [true, false]) {
      test(
        'a step that dropped its own render root names where it stood, '
        'dropped by ${byParent ? 'its parent' : 'an element further up'}',
        () {
          final scene = _Scene();
          late final List<Object> stood;
          late final Document document;
          document = Document(
            painter: RecordingPainter((_) {
              stood = _chainOf(scene.binding, document);
              scene.binding.rootElement!.update(const _Group([]));
              throw StateError('painter');
            }),
            child: const Field('value', 0),
          );
          scene.binding.attachRoot(
            _Group([if (byParent) document else _Build((_) => document)]),
          );
          final report = scene.takeErrors().single;
          expect(report.exception, _stateError('painter'));
          expect(
            (scene.binding.rootElement! as MultiChildElement).children,
            isEmpty,
          );
          expect(stood, hasLength(byParent ? 3 : 4));
          expect(report.elements, equals(stood));
        },
      );
    }

    for (final byParent in [true, false]) {
      test('a render step that dropped its own render root names where it '
          'stood, dropped by '
          '${byParent ? 'its parent' : 'an element further up'}', () {
        final scene = _Scene();
        late final List<Object> stood;
        late final _Surface surface;
        surface = _Surface(
          renderOwner: _FlushingOwner(() {
            stood = _chainOf(scene.binding, surface);
            scene.binding.rootElement!.update(const _Group([]));
            throw StateError('render');
          }),
        );
        scene.binding.attachRoot(
          _Group([if (byParent) surface else _Build((_) => surface)]),
        );
        final report = scene.takeErrors().single;
        expect(report.exception, _stateError('render'));
        expect(report.context, 'running the render step of _FlushingOwner');
        expect(
          (scene.binding.rootElement! as MultiChildElement).children,
          isEmpty,
        );
        expect(stood, hasLength(byParent ? 3 : 4));
        expect(report.elements, equals(stood));
      });
    }

    test('a step that throws under a render owner without a root element '
        'names none', () {
      final scene = _Scene()..attach();
      final rootless = _FlushingOwner(() => throw StateError('render'));
      scene.binding
        ..addRenderOwner(rootless)
        ..pump();
      expect(rootless.root, isNull);
      final report = scene.takeErrors().single;
      expect(report.exception, _stateError('render'));
      expect(report.context, 'running the render step of _FlushingOwner');
      expect(report.elements, isEmpty);
    });
  });

  group('an override in a pump', () {
    test('that calls setState and returns gets one further frame', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = scene.change
        ..file('filed')
        ..binding.pump();
      expect(scene.builds, 0);
      await pumpEventQueue();
      expect(scene.builds, 1);
      expect(scene.events, ['report', 'paint']);
    });

    test('that calls setState and throws gets none, and the next pump builds '
        'the element', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          scene.change();
          throw StateError('override');
        }
        ..file('filed');
      expect(scene.binding.pump, throwsA(_stateError('override')));
      await pumpEventQueue();
      expect(scene.builds, 0);

      scene.binding.pump();
      expect(scene.builds, 1);
    });

    test('that threw leaves the next setState to schedule a frame', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          scene.change();
          throw StateError('override');
        }
        ..file('filed');
      expect(scene.binding.pump, throwsA(_stateError('override')));

      scene.change();
      await pumpEventQueue();
      expect(scene.builds, 1);
    });

    for (final throws in [false, true]) {
      test(
        'that writes a notifier and ${throws ? 'throws gets no frame, and '
                  'the next pump builds what it marked' : 'returns gets one '
                  'further frame'}',
        () async {
          final count = _Count();
          var builds = 0;
          final scene = _Scene();
          scene.binding.attachRoot(
            StateNotifierProvider<_Count, int>.value(
              value: count,
              child: _Build((context) {
                builds++;
                context.watch<int>();
                return scene.root;
              }),
            ),
          );
          builds = 0;
          scene
            ..onReport = () {
              count.add();
              if (throws) throw StateError('override');
            }
            ..file('filed');
          if (throws) {
            expect(scene.binding.pump, throwsA(_stateError('override')));
          } else {
            scene.binding.pump();
          }
          await pumpEventQueue();
          expect(builds, throws ? 0 : 1);
          scene.binding.pump();
          expect(builds, 1);
        },
      );
    }

    test('may not call pump in a delivery outside a frame either', () {
      final scene = _Scene()..attach();
      Object? refusal;
      scene
        ..onReport = (() => refusal = _errorOf(scene.binding.pump))
        ..file('filed')
        ..finalizeTree();
      expect(refusal, _stateError('a caught error is being reported'));
    });

    test('may call neither pump nor flush', () {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          expect(scene.binding.pump, throwsA(_stateError('a frame is')));
          expect(scene.binding.dispose, throwsA(_stateError('a frame is')));
          expect(scene.flush, throwsA(_stateError('a frame is')));
        }
        ..file('filed')
        ..binding.pump();
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  group('attachRoot', () {
    test('delivers what the mount filed once, after the first paint', () {
      final scene = _Scene();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..binding.attachRoot(scene.root);
      expect(scene.events, ['paint', 'report']);
      expect(scene.takeExceptions(), ['filed']);
      scene.binding.pump();
      expect(scene.errors, isEmpty);
    });

    test('whose mount throws delivers nothing, then or later', () {
      final scene = _Scene();
      scene.onInit = () {
        scene.file('filed');
        throw StateError('init');
      };
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('init')),
      );
      expect(scene.binding.rootElement, isNull);
      scene
        ..onInit = null
        ..binding.attachRoot(scene.root);
      expect(scene.errors, isEmpty);
    });

    test('whose mount throws leaves the owner free to deliver', () {
      final scene = _Scene()..onInit = (() => throw StateError('init'));
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('init')),
      );
      scene
        ..file('filed')
        ..flush();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('whose override throws keeps the root attached', () {
      final scene = _Scene();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..onReport = (() => throw StateError('override'));
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('override')),
      );
      expect(scene.binding.rootElement, isNotNull);
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  for (final (name, call) in <(String, void Function(TreeBinding))>[
    ('detachRoot', (binding) => binding.detachRoot()),
    ('dispose', (binding) => binding.dispose()),
  ]) {
    group(name, () {
      for (final (throws, overrideThrows) in [
        (false, false),
        (true, false),
        (true, true),
      ]) {
        test('delivers once, when the tree is down'
            '${throws ? ', with the error of a disposal' : ''}'
            '${overrideThrows ? ', and throws that of an override' : ''}', () {
          final scene = _Scene()..attach();
          // Checked outside the override, whose errors may be dropped.
          final seen = <Object?>[];
          scene
            ..onDispose = () {
              scene.file('filed');
              if (throws) throw StateError('dispose');
            }
            ..onReport = () {
              seen
                ..add(scene.binding.rootElement)
                ..add(scene.hasRoot)
                ..add(_errorOf(scene.binding.pump))
                ..add(_errorOf(scene.flush));
              if (overrideThrows) throw StateError('override');
            };
          if (overrideThrows) {
            expect(() => call(scene.binding), throwsA(_stateError('override')));
          } else {
            call(scene.binding);
          }
          expect(seen, [
            for (var reports = throws ? 2 : 1; reports > 0; reports--) ...[
              isNull,
              isFalse,
              isStateError,
              _stateError('the tree is being taken down'),
            ],
          ]);
          expect(scene.takeExceptions(), [
            'filed',
            if (throws) _stateError('dispose'),
          ]);
          call(scene.binding);
          expect(scene.errors, isEmpty);
        });
      }

      test('delivers what the owner holds when no root is attached', () {
        final scene = _Scene();
        call(scene.binding..owner.fileError(_filed));
        expect(scene.takeExceptions(), ['filed']);
      });

      test('throws the error of an override, and the owner can be driven '
          'again', () {
        final scene = _Scene()..attach();
        scene
          ..onReport = (() => throw StateError('override'))
          ..file('one')
          ..file('two');
        expect(() => call(scene.binding), throwsA(_stateError('override')));
        expect(scene.takeExceptions(), ['one', 'two']);

        scene
          ..onReport = null
          ..file('three')
          ..flush();
        expect(scene.takeExceptions(), ['three']);
      });
    });
  }

  test('dispose has given the callback back when it delivers', () {
    final scene = _Scene()..attach();
    scene
      ..onReport = (() => expect(scene.onNeedsFlush, isNull))
      ..file('filed')
      ..binding.dispose();
    expect(scene.takeExceptions(), ['filed']);
  });

  test('a disposed binding leaves the reports of the next one alone', () {
    final scene = _Scene()..attach();
    final first = scene.binding..dispose();
    final second = TreeBinding(owner: scene);
    addTearDown(second.dispose);
    scene.onPaint = () {
      scene.file('filed');
      first.detachRoot();
      expect(scene.errors, isEmpty);
    };
    second.attachRoot(scene.root);
    expect(scene.takeExceptions(), ['filed']);
  });
}

const _filed = TreeErrorDetails(exception: 'filed');
