// Frames, held marks and re-entry of a TreeBinding: what it runs, how often,
// and what is left when a call is refused or a step throws.
import 'dart:async';
import 'dart:math';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';

/// Counts its flushes, and stops asking for more after [limit], so that a run
/// without end fails a test instead of hanging it.
class _CountingBuildOwner extends RecordingBuildOwner {
  int flushes = 0;
  int limit = 1 << 30;

  @override
  bool get needsFlush => flushes < limit && super.needsFlush;

  @override
  List<Element> flush() {
    flushes++;
    return super.flush();
  }
}

/// Runs a hook at each named point of a state's life.
class _Probe extends StatefulComponent {
  const _Probe({this.onInit, this.onBuild, this.onDispose});

  final void Function(_ProbeState state)? onInit;
  final Component Function(BuildContext context)? onBuild;
  final void Function()? onDispose;

  @override
  _ProbeState createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  void mark() => setState(() {});

  @override
  void initState() => component.onInit?.call(this);

  @override
  Component build(BuildContext context) =>
      component.onBuild?.call(context) ?? const _Leaf();

  @override
  void dispose() => component.onDispose?.call();
}

class _Leaf extends Component {
  const _Leaf();

  @override
  Element createElement() => _LeafElement(this);
}

class _LeafElement extends Element {
  _LeafElement(super.component);
}

class _Group extends MultiChildComponent {
  const _Group({super.children, super.key});
}

/// Throws from its build while its id is in [failing].
class _Flaky extends StatelessComponent {
  const _Flaky(this.id, this.failing, {required this.child, super.key});

  final int id;
  final Set<int> failing;
  final Component child;

  @override
  Component build(BuildContext context) {
    if (failing.contains(id)) throw StateError('build $id');
    return child;
  }
}

class _Shape extends RenderObject {}

/// The root of a render tree that holds nothing else.
class _Surface extends RenderComponent {
  const _Surface({required this.onPaint});

  final void Function(RenderObject root) onPaint;

  @override
  RenderElement createElement() => _SurfaceElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _Shape();
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);

  @override
  RenderOwner createRenderOwner() =>
      PaintingRenderOwner((component as _Surface).onPaint);
}

class _Counter extends StateNotifier<int> {
  _Counter() : super(0);

  void increment() => state++;
}

void main() {
  late _CountingBuildOwner owner;
  late TreeBinding binding;

  setUp(() {
    owner = _CountingBuildOwner();
    binding = TreeBinding(owner: owner);
  });
  tearDown(() {
    binding.dispose();
    // A test that shows a refused detach leaves the tree on the owner.
    owner.unmountRoot();
    // A test that expects a report takes it.
    expect(owner.errors, isEmpty);
  });

  Component watcher(List<int> seen) => _Probe(
    onBuild: (context) {
      seen.add(context.watch<int>());
      return const _Leaf();
    },
  );

  group('the count of frames', () {
    test(
      'a notifier written just before a pump takes that one frame',
      () async {
        final counter = _Counter();
        final seen = <int>[];
        binding.attachRoot(
          StateNotifierProvider<_Counter, int>.value(
            value: counter,
            child: watcher(seen),
          ),
        );
        await pumpEventQueue();
        final before = owner.flushes;

        counter.increment();
        binding.pump();
        expect(seen, [0, 1]);
        await pumpEventQueue();

        expect(owner.flushes - before, 1);
      },
    );

    test('a setState and a notifier written after it take one frame', () async {
      final counter = _Counter();
      final seen = <int>[];
      late _ProbeState state;
      binding.attachRoot(
        StateNotifierProvider<_Counter, int>.value(
          value: counter,
          child: _Group(
            children: [
              _Probe(onInit: (s) => state = s),
              watcher(seen),
            ],
          ),
        ),
      );
      await pumpEventQueue();
      final before = owner.flushes;

      state.mark();
      counter.increment();
      await pumpEventQueue();

      expect(seen, [0, 1]);
      expect(owner.flushes - before, 1);
    });

    test('a notifier written during the first mount leaves no frame over '
        'when attachRoot returns', () async {
      final counter = _Counter();
      final seen = <int>[];
      binding.attachRoot(
        StateNotifierProvider<_Counter, int>.value(
          value: counter,
          child: _Group(
            children: [
              watcher(seen),
              _Probe(onInit: (_) => counter.increment()),
            ],
          ),
        ),
      );
      expect(seen, [0, 1]);
      await pumpEventQueue();

      expect(owner.flushes, 1);
    });

    for (final step in ['build', 'paint']) {
      test('scheduleFrame called in the $step step runs one more '
          'frame', () async {
        late _ProbeState state;
        var armed = false;
        void ask(String at) {
          if (!armed || at != step) return;
          armed = false;
          binding.scheduleFrame();
        }

        binding.attachRoot(
          _Group(
            children: [
              _Probe(
                onInit: (s) => state = s,
                onBuild: (_) {
                  ask('build');
                  // Another key mounts a new surface, which paints.
                  return _Group(
                    key: ValueKey<bool>(armed),
                    children: [_Surface(onPaint: (_) => ask('paint'))],
                  );
                },
              ),
            ],
          ),
        );
        await pumpEventQueue();
        final before = owner.flushes;

        armed = true;
        state.mark();
        await pumpEventQueue();

        expect(armed, isFalse);
        expect(owner.flushes - before, 2);
      });
    }

    test('ends for any arrangement of moved keys and failing builds, '
        'duplicate keys included', () async {
      var frames = 0;
      var errors = 0;
      final uncaught = <Object>[];
      final endless = <String>[];
      for (var seed = 0; seed < 1500; seed++) {
        final random = Random(seed);
        final owner = _CountingBuildOwner();
        final binding = TreeBinding(owner: owner);
        final keys = [for (var i = 0; i < 4; i++) GlobalKey()];
        final failing = <int>{};
        final states = <_ProbeState?>[null, null, null, null];
        final shown = <Component>[for (var i = 0; i < 4; i++) const _Leaf()];

        Component build(int depth) {
          final id = random.nextInt(4);
          return _Flaky(
            id,
            failing,
            key: keys[id],
            child: _Group(
              children: [
                if (depth < 3)
                  for (var n = random.nextInt(3); n > 0; n--) build(depth + 1),
                _Surface(onPaint: (_) {}),
              ],
            ),
          );
        }

        await runZonedGuarded(() async {
          binding.attachRoot(
            _Group(
              children: [
                for (var i = 0; i < 4; i++)
                  _Probe(
                    onInit: (s) => states[i] = s,
                    onBuild: (_) => shown[i],
                  ),
              ],
            ),
          );
          for (var step = 0; step < 8; step++) {
            failing.clear();
            for (var i = 0; i < 4; i++) {
              if (random.nextInt(4) == 0) failing.add(i);
              if (random.nextBool()) {
                shown[i] = _Group(
                  children: [
                    for (var n = random.nextInt(3); n > 0; n--) build(0),
                  ],
                );
                states[i]!.mark();
              }
            }
            final before = owner.flushes;
            owner.limit = before + 40;
            await pumpEventQueue(times: 60);
            frames += owner.flushes - before;
            errors += owner.takeErrors().length;
            if (owner.flushes - before >= 40) {
              endless.add('seed $seed, step $step');
            }
          }
        }, (error, _) => uncaught.add(error));
        runZonedGuarded(binding.dispose, (error, _) => uncaught.add(error));
      }
      expect(endless, isEmpty);
      expect(uncaught, isEmpty);
      // The arrangements did build, and did fail.
      expect(frames, greaterThan(1500));
      expect(errors, greaterThan(1500));
    });
  });

  group('a call made from a reconcile outside a frame', () {
    // A direct update of an element builds with no frame running.
    void updateOutsideAFrame(void Function() during) {
      late Element host;
      binding.attachRoot(_Probe(onBuild: (_) => const _Leaf()));
      host = binding.rootElement!;
      host.update(
        _Probe(
          onBuild: (_) {
            during();
            return const _Leaf();
          },
        ),
      );
    }

    test('detachRoot is refused and leaves the root attached', () {
      Object? refused;
      updateOutsideAFrame(() {
        try {
          binding.detachRoot();
        } catch (error) {
          refused = error;
        }
      });
      expect(refused, isStateError);

      expect(binding.rootElement, isNotNull);
      binding.detachRoot();
      binding.attachRoot(const _Leaf());
      expect(binding.rootElement, isNotNull);
    });

    test('dispose is refused and the binding still works', () async {
      Object? refused;
      updateOutsideAFrame(() {
        try {
          binding.dispose();
        } catch (error) {
          refused = error;
        }
      });
      expect(refused, isStateError);

      expect(owner.onNeedsFlush, isNotNull);
      binding.detachRoot();
      binding.attachRoot(const _Leaf());
    });

    test('pump is refused and runs no mark and paints nothing', () async {
      Object? refused;
      var paints = 0;
      var marks = 0;
      final during = <int>[];
      binding.attachRoot(
        _Group(
          children: [
            _Surface(onPaint: (_) => paints++),
            const _Probe(),
          ],
        ),
      );
      late Element host;
      late RenderObject object;
      void find(Element element) {
        if (element.component is _Probe) host = element;
        // ignore: invalid_use_of_protected_member
        if (element is RenderElement) object = element.renderObject;
        element.visitChildren(find);
      }

      find(binding.rootElement!);
      object.markNeedsPaint();
      binding.deferMark(() => marks++);
      host.update(
        _Probe(
          onBuild: (_) {
            try {
              binding.pump();
            } catch (error) {
              refused = error;
            }
            during.addAll([paints, marks]);
            return const _Leaf();
          },
        ),
      );
      expect(refused, isStateError);
      expect(during, [1, 0]);
    });
  });

  group('held marks', () {
    test('a mark that disposes the binding ends the marks after it', () async {
      var ran = 0;
      binding
        ..deferMark(binding.dispose)
        ..deferMark(() => ran++);
      await pumpEventQueue();

      expect(ran, 0);
    });

    test('a mark made before an attachRoot that fails still runs', () async {
      var ran = 0;
      binding.deferMark(() => ran++);
      expect(
        () => binding.attachRoot(
          _Probe(onInit: (_) => throw StateError('mount')),
        ),
        throwsStateError,
      );
      await pumpEventQueue();

      expect(ran, 1);
    });

    test('a mark may pump, and the marks after it still run', () async {
      final log = <String>[];
      late _ProbeState state;
      binding.attachRoot(
        _Probe(
          onInit: (s) => state = s,
          onBuild: (_) {
            log.add('build');
            return const _Leaf();
          },
        ),
      );
      log.clear();
      binding
        ..deferMark(() {
          state.mark();
          binding.pump();
          log.add('pumped');
        })
        ..deferMark(() {
          log.add('second');
          state.mark();
        });
      await pumpEventQueue();

      expect(log, ['build', 'pumped', 'second', 'build']);
    });

    test('a mark may replace the root', () async {
      final log = <String>[];
      binding.attachRoot(_Probe(onDispose: () => log.add('old gone')));
      binding.deferMark(() {
        binding
          ..detachRoot()
          ..attachRoot(_Probe(onInit: (_) => log.add('new')));
      });
      await pumpEventQueue();

      expect(log, ['old gone', 'new']);
      expect(owner.needsFlush, isFalse);
    });

    test('a mark error is reported beside a build error, and the sibling of '
        'the failed build is painted', () async {
      late _ProbeState state;
      late _ProbeState shown;
      var fail = false;
      var paints = 0;
      binding.attachRoot(
        _Group(
          children: [
            _Probe(
              onInit: (s) => shown = s,
              // Another key mounts a new surface, which paints.
              onBuild: (_) => _Group(
                key: ValueKey<bool>(fail),
                children: [_Surface(onPaint: (_) => paints++)],
              ),
            ),
            _Probe(
              onInit: (s) => state = s,
              onBuild: (_) => fail ? throw StateError('build') : const _Leaf(),
            ),
          ],
        ),
      );
      expect(paints, 1);
      fail = true;
      final before = owner.flushes;
      state.mark();
      shown.mark();
      binding.deferMark(() => throw ArgumentError('mark'));

      expect(reportedBy(binding, binding.pump), [
        isArgumentError,
        isStateError,
      ]);
      expect(paints, 2);
      await pumpEventQueue();
      expect(owner.flushes - before, 1);
      expect(owner.needsFlush, isFalse);

      fail = false;
      state.mark();
      binding.pump();
      expect(owner.needsFlush, isFalse);
    });
  });

  test('a State.dispose that throws in a frame is reported, and that frame '
      'renders, paints and leaves no frame over', () async {
    late _ProbeState state;
    var show = true;
    var paints = 0;
    binding.attachRoot(
      _Probe(
        onInit: (s) => state = s,
        onBuild: (_) => show
            ? _Probe(onDispose: () => throw StateError('dispose'))
            : _Surface(onPaint: (_) => paints++),
      ),
    );
    show = false;
    state.mark();
    final before = owner.flushes;
    binding.pump();
    expect(paints, 1);
    expect(
      owner.takeErrors().single.exception,
      isA<StateError>().having((e) => e.message, 'message', 'dispose'),
    );
    await pumpEventQueue();
    expect(paints, 1);
    expect(owner.flushes - before, 1);
    expect(owner.needsFlush, isFalse);
  });

  group('a notifier', () {
    test('written before detachRoot reaches nobody and throws '
        'nothing', () async {
      final counter = _Counter();
      final seen = <int>[];
      Component app() => StateNotifierProvider<_Counter, int>.value(
        value: counter,
        child: watcher(seen),
      );
      binding.attachRoot(app());
      counter.increment();
      binding.detachRoot();
      counter.increment();
      await pumpEventQueue();
      expect(seen, [0]);

      binding.attachRoot(app());
      counter.increment();
      await pumpEventQueue();
      expect(seen, [0, 2, 3]);
    });

    test('written by a build that then throws reaches its watcher in the one '
        'follow-up frame', () async {
      final counter = _Counter();
      final seen = <int>[];
      late _ProbeState state;
      var fail = false;
      binding.attachRoot(
        StateNotifierProvider<_Counter, int>.value(
          value: counter,
          child: _Group(
            children: [
              watcher(seen),
              _Probe(
                onInit: (s) => state = s,
                onBuild: (_) {
                  if (!fail) return const _Leaf();
                  counter.increment();
                  throw StateError('build');
                },
              ),
            ],
          ),
        ),
      );
      fail = true;
      state.mark();
      final before = owner.flushes;
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(seen, [0]);
      expect(owner.flushes - before, 1);

      await pumpEventQueue();
      expect(seen, [0, 1]);
      expect(owner.needsFlush, isFalse);
      expect(owner.flushes - before, 2);
    });

    test('of one binding written by a painter of another reaches its '
        'watcher', () async {
      final counter = _Counter();
      final seen = <int>[];
      final other = TreeBinding();
      addTearDown(other.dispose);
      binding.attachRoot(
        StateNotifierProvider<_Counter, int>.value(
          value: counter,
          child: _Probe(
            onBuild: (context) {
              seen.add(context.watch<int>());
              // The other tree runs a whole frame inside this build.
              if (other.rootElement == null) {
                other.attachRoot(_Surface(onPaint: (_) => counter.increment()));
              }
              return const _Leaf();
            },
          ),
        ),
      );
      await pumpEventQueue();

      expect(seen, [0, 1]);
      expect(owner.needsFlush, isFalse);
      expect(other.owner.needsFlush, isFalse);
    });
  });
}
