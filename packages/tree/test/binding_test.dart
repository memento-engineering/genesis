import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';

/// A container with no artifact of its own.
class Row extends MultiChildComponent {
  const Row(List<Component> children, {super.key}) : super(children: children);
}

const _empty = Row([]);

/// Reaches the state of a mounted [Probe] from a test.
class Handle {
  _ProbeState? _state;
  int builds = 0;

  void mark() => _state!.setState(() {});
}

/// Builds what [onBuild] returns, and counts its builds on [handle].
class Probe extends StatefulComponent {
  const Probe(this.handle, this.onBuild, {this.onInit, this.onDispose});

  final Handle handle;
  final Component Function(BuildContext context) onBuild;

  /// No element between this one and the one above holds what it throws.
  final void Function()? onInit;
  final void Function()? onDispose;

  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> {
  @override
  void initState() {
    component.handle._state = this;
    component.onInit?.call();
  }

  @override
  Component build(BuildContext context) {
    component.handle.builds++;
    return component.onBuild(context);
  }

  @override
  void dispose() => component.onDispose?.call();
}

/// What a test sees of one [Screen], and the hooks it runs in each step.
class ScreenLog {
  ScreenLog({this.name = '', List<String>? events}) : events = events ?? [];

  final String name;
  final List<String> events;
  int frames = 0;
  int paints = 0;
  RenderOwner? owner;
  void Function()? onRender;
  void Function()? onPaint;
}

/// The root of a render tree of one object.
class Screen extends RenderComponent {
  const Screen(this.log, {this.child = _empty});

  final ScreenLog log;
  final Component child;

  @override
  RenderElement createElement() => _ScreenElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScreen();
}

class _RenderScreen extends RenderObject {}

class _ScreenElement extends RenderElement {
  _ScreenElement(Screen super.component);

  Element? _child;

  Screen get _screen => component as Screen;

  @override
  RenderOwner createRenderOwner() =>
      _screen.log.owner = _LoggingRenderOwner(_screen.log);

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _child = updateChild(_child, _screen.child, 0);
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _child = updateChild(_child, _screen.child, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

class _LoggingRenderOwner extends RenderOwner {
  _LoggingRenderOwner(this.log);

  final ScreenLog log;

  @override
  void flush(List<Element> rebuilt) {
    log.frames++;
    log.events.add('render${log.name}');
    super.flush(rebuilt);
    log.onRender?.call();
  }

  @override
  void paint() {
    log.paints++;
    log.events.add('paint${log.name}');
    super.paint();
  }

  @override
  void performPaint(RenderObject root) => log.onPaint?.call();
}

class Counter extends StateNotifier<int> {
  Counter() : super(0);

  void set(int value) => state = value;
}

/// Runs [body] and the microtasks it leaves, and returns the errors that
/// reached the zone.
Future<List<Object>> uncaughtErrorsOf(void Function() body) async {
  final errors = <Object>[];
  runZonedGuarded(body, (error, _) => errors.add(error));
  await pumpEventQueue();
  return errors;
}

void main() {
  group('claiming an owner', () {
    test('a binding refuses an owner that has a driver of its own', () {
      final owner = BuildOwner()..onNeedsFlush = () {};
      expect(() => TreeBinding(owner: owner), throwsStateError);
    });

    test('a second binding on one owner is refused', () {
      final owner = BuildOwner();
      final binding = TreeBinding(owner: owner);
      final claimed = owner.onNeedsFlush;
      expect(() => TreeBinding(owner: owner), throwsStateError);
      expect(owner.onNeedsFlush, claimed);
      binding.dispose();
      expect(owner.onNeedsFlush, isNull);
    });
  });

  group('scheduling', () {
    late TreeBinding binding;
    late ScreenLog log;
    late Handle handle;

    setUp(() {
      binding = TreeBinding();
      log = ScreenLog();
      handle = Handle();
      binding.attachRoot(Screen(log, child: Probe(handle, (_) => _empty)));
      log.frames = 0;
      handle.builds = 0;
    });
    tearDown(() => binding.dispose());

    test('one setState runs exactly one frame, in a microtask', () async {
      handle.mark();
      expect(log.frames, 0);
      await pumpEventQueue();
      expect(log.frames, 1);
      expect(handle.builds, 1);
    });

    test('several setStates before the microtask run one frame', () async {
      handle
        ..mark()
        ..mark()
        ..mark();
      await pumpEventQueue();
      expect(log.frames, 1);
      expect(handle.builds, 1);
    });

    test('a pump takes the place of the frame that was scheduled', () async {
      handle.mark();
      binding.pump();
      expect(log.frames, 1);
      await pumpEventQueue();
      expect(log.frames, 1);
    });

    test('a mark made after a pump, before the old microtask ran, gets one '
        'frame', () async {
      handle.mark();
      binding.pump();
      handle.mark();
      await pumpEventQueue();
      expect(log.frames, 2);
      expect(handle.builds, 2);
    });

    test('each mark made after a frame gets a frame of its own', () async {
      for (var i = 1; i <= 3; i++) {
        handle.mark();
        await pumpEventQueue();
        expect(log.frames, i);
      }
    });

    test('scheduleFrame runs one frame however often it is called', () async {
      binding
        ..scheduleFrame()
        ..scheduleFrame();
      await pumpEventQueue();
      expect(log.frames, 1);
      expect(handle.builds, 0);
    });

    test('a setState made by a painter builds in the next frame', () async {
      log.onPaint = () {
        log.onPaint = null;
        handle.mark();
      };
      log.owner!.requestPaint(log.owner!.root!);
      binding.pump();
      expect(handle.builds, 0);
      await pumpEventQueue();
      expect(handle.builds, 1);
      expect(log.frames, 2);
    });

    test('a setState made in the render step builds in the next '
        'frame', () async {
      log.onRender = () {
        log.onRender = null;
        handle.mark();
      };
      binding.pump();
      expect(handle.builds, 0);
      await pumpEventQueue();
      expect(handle.builds, 1);
      expect(log.frames, 2);
    });
  });

  test('a mark that the running build drains itself schedules no further '
      'frame', () async {
    final log = ScreenLog();
    final top = Handle();
    final reader = Handle();
    var value = 0;
    final watcher = Probe(reader, (context) {
      context.dependOnInheritedValueOfExactType<int>();
      return _empty;
    });
    final binding = TreeBinding()
      ..attachRoot(
        Screen(
          log,
          child: Probe(
            top,
            (_) => InheritedComponent<int>(value: value, child: watcher),
          ),
        ),
      );
    addTearDown(binding.dispose);
    log.frames = 0;
    reader.builds = 0;
    value = 1;
    top.mark();
    await pumpEventQueue();
    expect(reader.builds, 1);
    expect(log.frames, 1);
  });

  test('a paint asked for while the trees paint is owed a frame', () async {
    final log = ScreenLog();
    final binding = TreeBinding()..attachRoot(Screen(log));
    addTearDown(binding.dispose);
    log.onPaint = () {
      log.onPaint = null;
      log.owner!.root!.markNeedsPaint();
    };
    log.owner!.root!.markNeedsPaint();
    binding.pump();
    expect(log.paints, 2);
    expect(log.owner!.needsPaint, isTrue);
    await pumpEventQueue();
    expect(log.paints, 3);
  });

  group('a frame', () {
    test('builds, then renders, then paints', () {
      final log = ScreenLog();
      final handle = Handle();
      final binding = TreeBinding()
        ..attachRoot(
          Screen(
            log,
            child: Probe(handle, (_) {
              log.events.add('build');
              return _empty;
            }),
          ),
        );
      addTearDown(binding.dispose);
      log.events.clear();
      handle.mark();
      log.owner!.root!.markNeedsPaint();
      binding.pump();
      expect(log.events, ['build', 'render', 'paint']);
    });

    test('renders every tree before it paints any', () {
      final events = <String>[];
      final binding = TreeBinding()
        ..attachRoot(
          Row([
            Screen(ScreenLog(name: ' a', events: events)),
            Screen(ScreenLog(name: ' b', events: events)),
          ]),
        );
      addTearDown(binding.dispose);
      expect(events, ['render a', 'render b', 'paint a', 'paint b']);
    });

    test('does not paint a tree that did not change', () {
      final log = ScreenLog();
      final binding = TreeBinding()..attachRoot(Screen(log));
      addTearDown(binding.dispose);
      binding.pump();
      expect(log.frames, 2);
      expect(log.paints, 1);
    });

    test('refuses a pump made from a build', () {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      final handle = Handle();
      var nested = false;
      binding.attachRoot(
        Probe(handle, (_) {
          if (nested) binding.pump();
          return _empty;
        }),
      );
      nested = true;
      handle.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      nested = false;
      handle.mark();
      binding.pump();
      expect(handle.builds, 3);
    });

    test('refuses a pump made from the build of the first mount', () {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      expect(
        reportedBy(
          binding,
          () => binding.attachRoot(
            Probe(Handle(), (_) {
              binding.pump();
              return _empty;
            }),
          ),
        ),
        [isStateError],
      );
      final root = binding.rootElement! as BuildableElement;
      expect(root.component, isA<Probe>());
      expect(root.child!.component, isA<ErrorComponent>());
    });

    test('refuses a pump, a detach and a dispose made from a painter', () {
      final log = ScreenLog();
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(Screen(log));
      addTearDown(binding.dispose);
      for (final call in [binding.pump, binding.detachRoot, binding.dispose]) {
        log.onPaint = call;
        log.owner!.root!.markNeedsPaint();
        expect(reportedBy(binding, binding.pump), [isStateError]);
        expect(binding.rootElement, isNotNull);
      }
      log.onPaint = null;
      binding.pump();
    });
  });

  group('a notifier that a build writes to', () {
    for (final writerFirst in [true, false]) {
      final order = writerFirst ? 'before' : 'after';
      test('rebuilds its watcher in the next frame, with the writer $order '
          'the watcher', () {
        final counter = Counter();
        addTearDown(counter.dispose);
        final writer = Handle();
        final watcher = Handle();
        var next = 0;
        int? shown;
        final a = Probe(writer, (_) {
          counter.set(next);
          return _empty;
        });
        final b = Probe(watcher, (context) {
          shown = context.watch<int>();
          return _empty;
        });
        final binding = TreeBinding()
          ..attachRoot(
            StateNotifierProvider<Counter, int>.value(
              value: counter,
              child: Row(writerFirst ? [a, b] : [b, a]),
            ),
          );
        addTearDown(binding.dispose);
        expect(shown, 0);

        next = 1;
        writer.mark();
        binding.pump();
        expect(counter.state, 1);
        expect(shown, 0);
        binding.pump();
        expect(shown, 1);
      });
    }

    test('gets the next frame scheduled without a pump', () async {
      final counter = Counter();
      addTearDown(counter.dispose);
      final writer = Handle();
      var next = 0;
      int? shown;
      final binding = TreeBinding()
        ..attachRoot(
          StateNotifierProvider<Counter, int>.value(
            value: counter,
            child: Row([
              Probe(writer, (_) {
                counter.set(next);
                return _empty;
              }),
              Probe(Handle(), (context) {
                shown = context.watch<int>();
                return _empty;
              }),
            ]),
          ),
        );
      addTearDown(binding.dispose);
      next = 1;
      writer.mark();
      await pumpEventQueue();
      expect(shown, 1);
    });

    test('rebuilds its watcher in the next frame when it had also changed '
        'just before the frame', () {
      final counter = Counter();
      addTearDown(counter.dispose);
      final writer = Handle();
      var next = 0;
      int? shown;
      final binding = TreeBinding()
        ..attachRoot(
          StateNotifierProvider<Counter, int>.value(
            value: counter,
            child: Row([
              Probe(writer, (_) {
                counter.set(next);
                return _empty;
              }),
              Probe(Handle(), (context) {
                shown = context.watch<int>();
                return _empty;
              }),
            ]),
          ),
        );
      addTearDown(binding.dispose);
      counter.set(1);
      next = 2;
      writer.mark();
      binding
        ..pump()
        ..pump();
      expect(shown, 2);
    });
  });

  group('the root', () {
    test('has painted once when attachRoot returns, and no frame is left '
        'over', () async {
      final log = ScreenLog();
      final binding = TreeBinding()..attachRoot(Screen(log));
      addTearDown(binding.dispose);
      expect(log.events, ['render', 'paint']);
      expect(binding.rootElement!.component, isA<Screen>());
      await pumpEventQueue();
      expect(log.events, ['render', 'paint']);
    });

    test('is attached once', () {
      final binding = TreeBinding()..attachRoot(_empty);
      addTearDown(binding.dispose);
      final root = binding.rootElement;
      expect(() => binding.attachRoot(_empty), throwsStateError);
      expect(binding.rootElement, same(root));
    });

    test('is not kept when its mount throws, and another can be '
        'attached', () {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      final failed = ScreenLog();
      expect(
        () => binding.attachRoot(
          Screen(
            failed,
            child: Probe(
              Handle(),
              (_) => _empty,
              onInit: () => throw StateError('bomb'),
            ),
          ),
        ),
        throwsStateError,
      );
      expect(binding.rootElement, isNull);
      final log = ScreenLog();
      binding.attachRoot(Screen(log));
      expect(log.paints, 1);
      expect(failed.frames, 0);
    });

    test('is unmounted by detachRoot, and its renderers get no more '
        'frames', () {
      final log = ScreenLog();
      var disposed = 0;
      final binding = TreeBinding()
        ..attachRoot(
          Screen(
            log,
            child: Probe(Handle(), (_) => _empty, onDispose: () => disposed++),
          ),
        );
      addTearDown(binding.dispose);
      final root = binding.rootElement!;
      binding.detachRoot();
      expect(disposed, 1);
      expect(root.mounted, isFalse);
      expect(binding.rootElement, isNull);
      binding
        ..pump()
        ..detachRoot();
      expect(log.frames, 1);
    });

    test('refuses a pump made from a disposal while the root is detached, and '
        'paints nothing', () {
      final log = ScreenLog();
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      Object? error;
      binding.attachRoot(
        Screen(
          log,
          child: Probe(
            Handle(),
            (_) => _empty,
            onDispose: () {
              try {
                binding.pump();
              } catch (e) {
                error = e;
              }
            },
          ),
        ),
      );
      log.owner!.root!.markNeedsPaint();
      binding.detachRoot();
      expect(error, isStateError);
      expect(log.paints, 1);
    });

    test('can be replaced after detachRoot, with a frame still '
        'scheduled', () async {
      final handle = Handle();
      final binding = TreeBinding()..attachRoot(Probe(handle, (_) => _empty));
      addTearDown(binding.dispose);
      handle.mark();
      final log = ScreenLog();
      final second = Handle();
      binding
        ..detachRoot()
        ..attachRoot(Screen(log, child: Probe(second, (_) => _empty)));
      second.mark();
      await pumpEventQueue();
      expect(handle.builds, 1);
      expect(second.builds, 2);
      expect(log.frames, 2);
    });
  });

  group('dispose', () {
    test('gives onNeedsFlush back, and a scheduled frame does not '
        'run', () async {
      final owner = BuildOwner();
      final log = ScreenLog();
      final handle = Handle();
      final binding = TreeBinding(owner: owner)
        ..attachRoot(Screen(log, child: Probe(handle, (_) => _empty)));
      handle.mark();
      binding.dispose();
      expect(owner.onNeedsFlush, isNull);
      await pumpEventQueue();
      expect(log.frames, 1);
      expect(handle.builds, 1);
      TreeBinding(owner: owner).dispose();
    });

    test('may be called twice, and before a root was attached', () {
      final binding = TreeBinding()
        ..dispose()
        ..dispose();
      expect(binding.owner.onNeedsFlush, isNull);
    });

    test('leaves a callback alone that another driver has set since', () {
      void other() {}
      final binding = TreeBinding();
      binding.owner.onNeedsFlush = other;
      binding.dispose();
      expect(binding.owner.onNeedsFlush, other);
    });

    test('ends the use of the binding', () async {
      final binding = TreeBinding()..dispose();
      var ran = false;
      expect(binding.pump, throwsStateError);
      expect(() => binding.attachRoot(_empty), throwsStateError);
      binding
        ..scheduleFrame()
        ..deferMark(() => ran = true);
      await pumpEventQueue();
      expect(ran, isFalse);
    });

    test('drops a mark that waits for its microtask', () async {
      final binding = TreeBinding();
      var ran = false;
      binding
        ..deferMark(() => ran = true)
        ..dispose();
      await pumpEventQueue();
      expect(ran, isFalse);
    });

    test('gives onNeedsFlush back even when a state throws in its '
        'dispose', () {
      final owner = RecordingBuildOwner();
      final binding = TreeBinding(owner: owner)
        ..attachRoot(
          Probe(
            Handle(),
            (_) => _empty,
            onDispose: () => throw StateError('bomb'),
          ),
        );
      final root = binding.rootElement!;
      binding.dispose();
      expect(
        owner.errors.single.exception,
        isA<StateError>().having((e) => e.message, 'message', 'bomb'),
      );
      expect(root.mounted, isFalse);
      expect(owner.onNeedsFlush, isNull);
    });
  });

  group('looking the binding up', () {
    test('finds it anywhere in the tree it mounted', () {
      TreeBinding? maybe;
      TreeBinding? found;
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Row([
          Probe(Handle(), (context) {
            maybe = TreeBinding.maybeOf(context);
            found = TreeBinding.of(context);
            return _empty;
          }),
        ]),
      );
      expect(maybe, same(binding));
      expect(found, same(binding));
    });

    test('finds none in a tree on a bare owner, where of throws', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      TreeBinding? maybe;
      Object? error;
      owner.mountRoot(
        Probe(Handle(), (context) {
          maybe = TreeBinding.maybeOf(context);
          try {
            TreeBinding.of(context);
          } catch (e) {
            error = e;
          }
          return _empty;
        }),
      );
      expect(maybe, isNull);
      expect(error, isStateError);
    });
  });

  group('a step that throws', () {
    test('in a build is reported, what else was marked is built, the frame '
        'renders and paints, and no other follows', () async {
      final log = ScreenLog();
      final bad = Handle();
      final good = Handle();
      var fail = false;
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Screen(
            log,
            child: Row([
              Probe(bad, (_) => fail ? throw StateError('bomb') : _empty),
              Probe(good, (_) => _empty),
            ]),
          ),
        );
      addTearDown(binding.dispose);
      log.events.clear();
      fail = true;
      bad.mark();
      good.mark();
      log.owner!.root!.markNeedsPaint();
      expect(reportedBy(binding, binding.pump), [
        isA<StateError>().having((e) => e.message, 'message', 'bomb'),
      ]);
      expect(good.builds, 2);
      expect(log.events, ['render', 'paint']);
      expect(binding.owner.needsFlush, isFalse);

      await pumpEventQueue();
      expect(log.events, ['render', 'paint']);
    });

    test('in a build keeps no renderer from its render and paint steps', () {
      final events = <String>[];
      final first = ScreenLog(name: ' a', events: events);
      final second = ScreenLog(name: ' b', events: events);
      final bad = Handle();
      var fail = false;
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          Row([
            Screen(first),
            Probe(bad, (_) => fail ? throw StateError('bomb') : _empty),
            Screen(second),
          ]),
        );
      addTearDown(binding.dispose);
      events.clear();
      for (final log in [first, second]) {
        log.owner!.root!.markNeedsPaint();
      }
      fail = true;
      bad.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(events, ['render a', 'render b', 'paint a', 'paint b']);
    });

    test('in a build leaves no other build owed, and the next setState gets '
        'one frame', () async {
      final log = ScreenLog();
      final bad = Handle();
      final owed = Handle();
      final other = Handle();
      var fail = false;
      final binding = TreeBinding()
        ..attachRoot(
          Screen(
            log,
            child: Row([
              Probe(bad, (_) => fail ? throw StateError('bomb') : _empty),
              Probe(owed, (_) => _empty),
              Probe(other, (_) => _empty),
            ]),
          ),
        );
      addTearDown(binding.dispose);
      fail = true;
      // One error: the one frame that ran.
      expect(
        await uncaughtErrorsOf(() {
          bad.mark();
          owed.mark();
        }),
        [isStateError],
      );
      expect(bad.builds, 2);
      expect((owed.builds, other.builds), (2, 1));
      expect(binding.owner.needsFlush, isFalse);
      expect(log.frames, 2);

      other.mark();
      await pumpEventQueue();
      expect((owed.builds, other.builds), (2, 2));
      expect(log.frames, 3);
    });

    test('in a build delivers the marks it held, and one more frame builds '
        'what they marked', () async {
      final log = ScreenLog();
      final bad = Handle();
      final marked = Handle();
      final other = Handle();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      var fail = false;
      binding.attachRoot(
        Screen(
          log,
          child: Row([
            Probe(bad, (_) {
              if (!fail) return _empty;
              binding.deferMark(() {
                log.events.add('mark');
                marked.mark();
              });
              throw StateError('bomb');
            }),
            Probe(marked, (_) => _empty),
            Probe(other, (_) => _empty),
          ]),
        ),
      );
      log.events.clear();
      fail = true;
      bad.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(log.events, ['mark', 'render']);
      expect(marked.builds, 1);
      await pumpEventQueue();
      expect(marked.builds, 2);
      expect(log.frames, 3);

      other.mark();
      await pumpEventQueue();
      expect((marked.builds, other.builds), (2, 2));
      expect(log.frames, 4);
    });

    test('in a painter that marks its own tree every time runs twice for each '
        'frame that is asked for', () async {
      final log = ScreenLog();
      final owner = RecordingBuildOwner();
      final binding = TreeBinding(owner: owner)..attachRoot(Screen(log));
      addTearDown(binding.dispose);
      log.onPaint = () {
        // A run without end fails the test and does not hang it.
        if (log.paints > 20) return;
        log.owner!.root!.markNeedsPaint();
        throw StateError('bomb');
      };
      expect(log.paints, 1);
      for (final (ask, paints) in [
        (log.owner!.root!.markNeedsPaint, 3),
        (binding.pump, 5),
        (binding.scheduleFrame, 7),
      ]) {
        ask();
        await pumpEventQueue();
        expect(log.paints, paints);
        expect(
          [for (final report in owner.takeErrors()) report.exception],
          [isStateError, isStateError],
        );
      }
    });

    test('in a painter whose tree still has a paint owed leaves the next '
        'markNeedsPaint to schedule a frame', () async {
      final log = ScreenLog();
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(Screen(log));
      addTearDown(binding.dispose);
      final object = log.owner!.root!;
      log.onPaint = () {
        // A run without end fails the test and does not hang it.
        if (log.paints > 20) return;
        object.markNeedsPaint();
        throw StateError('bomb');
      };
      object.markNeedsPaint();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      await pumpEventQueue();
      expect(log.paints, 3);
      expect(log.owner!.needsPaint, isTrue);

      log.onPaint = null;
      object.markNeedsPaint();
      await pumpEventQueue();
      expect(log.paints, 4);
      expect(log.frames, 4);
      expect(log.owner!.needsPaint, isFalse);
    });

    test('reaches the zone from a scheduled frame, and later marks still get '
        'frames', () async {
      final handle = Handle();
      var fail = false;
      final binding = TreeBinding()
        ..attachRoot(
          Probe(handle, (_) => fail ? throw StateError('bomb') : _empty),
        );
      addTearDown(binding.dispose);
      fail = true;
      expect(await uncaughtErrorsOf(handle.mark), [isStateError]);
      expect(handle.builds, 2);
      fail = false;
      handle.mark();
      await pumpEventQueue();
      expect(handle.builds, 3);
    });

    test('does not lose a mark that the failed build held', () {
      final writer = Handle();
      final counter = Counter();
      addTearDown(counter.dispose);
      var fail = false;
      int? shown;
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(
          StateNotifierProvider<Counter, int>.value(
            value: counter,
            child: Row([
              Probe(writer, (_) {
                if (!fail) return _empty;
                counter.set(1);
                throw StateError('bomb');
              }),
              Probe(Handle(), (context) {
                shown = context.watch<int>();
                return _empty;
              }),
            ]),
          ),
        );
      addTearDown(binding.dispose);
      fail = true;
      writer.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(shown, 0);
      binding.pump();
      expect(shown, 1);
    });

    test('in one renderer does not keep another from painting', () {
      final first = ScreenLog();
      final second = ScreenLog();
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(Row([Screen(first), Screen(second)]));
      addTearDown(binding.dispose);
      void fail() => throw StateError('bomb');
      for (final log in [first, second]) {
        log.owner!.root!.markNeedsPaint();
      }
      first
        ..onRender = fail
        ..onPaint = fail;
      // One report for each step.
      expect(reportedBy(binding, binding.pump), [isStateError, isStateError]);
      expect(second.frames, 2);
      expect(second.paints, 2);
    });

    test('in a held mark lets the other marks and the frame run', () {
      final log = ScreenLog();
      final handle = Handle();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      var hold = false;
      var ran = false;
      binding.attachRoot(
        Screen(
          log,
          child: Probe(handle, (_) {
            if (hold) {
              binding
                ..deferMark(() => throw StateError('bomb'))
                ..deferMark(() => ran = true);
            }
            return _empty;
          }),
        ),
      );
      hold = true;
      handle.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(ran, isTrue);
      expect(log.frames, 2);
    });

    test('in a mark held by the first mount still leaves the root '
        'painted', () async {
      final log = ScreenLog();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      void attach() => binding.attachRoot(
        Screen(
          log,
          child: Probe(Handle(), (_) {
            binding.deferMark(() => throw StateError('bomb'));
            return _empty;
          }),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);
      expect(binding.rootElement, isNotNull);
      await pumpEventQueue();
      expect(log.paints, 1);
    });
  });

  group('deferMark', () {
    test('outside a build runs in a microtask, not at once', () async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      var ran = 0;
      binding.deferMark(() => ran++);
      expect(ran, 0);
      await Future<void>.microtask(() {});
      expect(ran, 1);
    });

    test('during a build runs when the build step is over, before the render '
        'step', () {
      final log = ScreenLog();
      final handle = Handle();
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Screen(
          log,
          child: Probe(handle, (_) {
            binding.deferMark(() => log.events.add('mark'));
            log.events.add('build');
            return _empty;
          }),
        ),
      );
      log.events.clear();
      handle.mark();
      binding.pump();
      expect(log.events, ['build', 'mark', 'render']);
    });

    test('called by a mark does not run inside that call', () async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      final order = <String>[];
      binding.deferMark(() {
        binding.deferMark(() => order.add('inner'));
        order.add('outer');
      });
      expect(order, isEmpty);
      await pumpEventQueue();
      expect(order, ['outer', 'inner']);
    });
  });

  group('a renderer that comes or goes', () {
    test('in the build step is painted by that frame, or by none', () {
      final log = ScreenLog();
      final handle = Handle();
      var show = false;
      final binding = TreeBinding()
        ..attachRoot(Probe(handle, (_) => show ? Screen(log) : _empty));
      addTearDown(binding.dispose);
      show = true;
      handle.mark();
      binding.pump();
      expect(log.events, ['render', 'paint']);
      show = false;
      handle.mark();
      binding.pump();
      expect(log.events, ['render', 'paint']);
    });

    test('in the render step is left to the next frame when it comes, and '
        'skipped at once when it goes', () async {
      final first = ScreenLog();
      final leaving = ScreenLog();
      final binding = TreeBinding()
        ..attachRoot(Row([Screen(first), Screen(leaving)]));
      addTearDown(binding.dispose);
      final coming = ScreenLog();
      final comingOwner = _LoggingRenderOwner(coming);
      first.onRender = () {
        first.onRender = null;
        binding
          ..removeRenderOwner(leaving.owner!)
          ..addRenderOwner(comingOwner);
      };
      leaving.owner!.root!.markNeedsPaint();
      binding.pump();
      expect(leaving.frames, 1);
      expect(leaving.paints, 1);
      expect(coming.frames, 0);
      await pumpEventQueue();
      expect(coming.frames, 1);
      expect(first.frames, 3);
    });

    test('outside a frame gets one scheduled', () async {
      final log = ScreenLog();
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.addRenderOwner(_LoggingRenderOwner(log));
      expect(log.frames, 0);
      await pumpEventQueue();
      expect(log.frames, 1);
    });
  });
}
