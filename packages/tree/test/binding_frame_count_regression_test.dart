// How many frames a TreeBinding runs, for each way to ask for one and each
// moment to ask, and what is left after a refusal or a reconcile in a frame.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';

/// Counts its flushes. One flush is one frame of the binding on it.
class _CountingBuildOwner extends RecordingBuildOwner {
  int flushes = 0;

  @override
  List<Element> flush() {
    flushes++;
    // A run without end fails the test and does not hang it.
    if (flushes > 50) throw StateError('frames without end');
    return super.flush();
  }
}

class _Handle {
  _ProbeState? state;
  int builds = 0;

  void mark() => state!.setState(() {});
}

/// Runs a hook at each named point of a state's life.
class _Probe extends StatefulComponent {
  const _Probe({
    this.handle,
    this.onInit,
    this.onBuild,
    this.onDispose,
    super.key,
  });

  final _Handle? handle;
  final void Function(_ProbeState state)? onInit;
  final Component Function(BuildContext context)? onBuild;
  final void Function()? onDispose;

  @override
  _ProbeState createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    component.handle?.state = this;
    component.onInit?.call(this);
  }

  @override
  Component build(BuildContext context) {
    component.handle?.builds++;
    return component.onBuild?.call(context) ?? const _Leaf();
  }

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
  const _Group({super.children});
}

class _Counter extends StateNotifier<int> {
  _Counter() : super(0);

  void increment() => state++;
}

class _Box extends RenderObject {}

/// A render owner with a hook at the end of its render step.
class _HookedOwner extends RenderOwner {
  _HookedOwner(this.hooks);

  final _Hooks hooks;

  @override
  void flush(List<Element> rebuilt) {
    super.flush(rebuilt);
    final onRender = hooks.onRender;
    hooks.onRender = null;
    onRender?.call();
  }

  @override
  void performPaint(RenderObject root) => hooks.paint();
}

/// Each hook runs once, the next time its step does.
class _Hooks {
  int paints = 0;
  void Function()? onRender;
  void Function()? onPaint;

  void paint() {
    paints++;
    final hook = onPaint;
    onPaint = null;
    hook?.call();
  }
}

/// A render component with one child, the root of a render tree when it has
/// [hooks].
class _Render extends RenderComponent {
  const _Render({this.hooks, this.child = const _Leaf()});

  final _Hooks? hooks;
  final Component child;

  @override
  RenderElement createElement() => _RenderBoxElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _Box();
}

class _RenderBoxElement extends RenderElement {
  _RenderBoxElement(_Render super.component);

  Element? _child;

  RenderObject get object => renderObject;

  @override
  RenderOwner? createRenderOwner() {
    final hooks = (component as _Render).hooks;
    return hooks == null ? null : _HookedOwner(hooks);
  }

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
    final child = (component as _Render).child;
    _child = updateChild(_child, child, 0);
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

void main() {
  late _CountingBuildOwner owner;
  late TreeBinding binding;

  setUp(() {
    owner = _CountingBuildOwner();
    binding = TreeBinding(owner: owner);
  });
  tearDown(() => binding.dispose());

  group('one request', () {
    late _Hooks hooks;
    late _Handle target;
    late _Handle trigger;
    late _Counter counter;
    late List<int> seen;
    void Function()? inBuild;
    void Function()? inDispose;

    // The tree has a render tree, a state to mark, a watcher of a notifier,
    // and a trigger whose rebuild runs one hook and drops one state.
    Future<void> attach() async {
      hooks = _Hooks();
      target = _Handle();
      trigger = _Handle();
      counter = _Counter();
      seen = [];
      inBuild = null;
      inDispose = null;
      binding.attachRoot(
        _Render(
          hooks: hooks,
          child: _Group(
            children: [
              _Probe(handle: target),
              StateNotifierProvider<_Counter, int>.value(
                value: counter,
                child: _Probe(
                  onBuild: (context) {
                    seen.add(context.watch<int>());
                    return const _Leaf();
                  },
                ),
              ),
              _Probe(
                handle: trigger,
                onBuild: (_) {
                  final hook = inBuild;
                  inBuild = null;
                  hook?.call();
                  return _Probe(
                    key: ValueKey(trigger.builds),
                    onDispose: () {
                      final hook = inDispose;
                      inDispose = null;
                      hook?.call();
                    },
                  );
                },
              ),
              const _Render(),
            ],
          ),
        ),
      );
      await pumpEventQueue();
      expect((owner.flushes, hooks.paints), (1, 1));
      owner.flushes = 0;
      hooks.paints = 0;
    }

    _RenderBoxElement root() => binding.rootElement! as _RenderBoxElement;

    final requests = <String, void Function()>{
      'a setState': () => target.mark(),
      'a notifier': () => counter.increment(),
      'a paint': () => root().object.markNeedsPaint(),
      'a children list': () => root().update(root().component),
      'scheduleFrame': () => binding.scheduleFrame(),
    };

    // The moment, and the frames each request takes there. A moment inside a
    // frame counts that frame too.
    final moments =
        <String, (void Function(void Function() ask), List<int> frames)>{
          'between frames': ((ask) => ask(), [1, 1, 1, 1, 1]),
          'in a mark': ((ask) => binding.deferMark(ask), [1, 1, 1, 1, 1]),
          'in a held mark': (
            (ask) {
              inBuild = () => binding.deferMark(ask);
              trigger.mark();
            },
            [2, 2, 1, 1, 2],
          ),
          'in a State.dispose': (
            (ask) {
              inDispose = ask;
              trigger.mark();
            },
            [2, 2, 1, 1, 2],
          ),
          'in the render step': (
            (ask) {
              hooks.onRender = ask;
              trigger.mark();
            },
            [2, 2, 1, 2, 2],
          ),
          'in a painter': (
            (ask) {
              hooks.onPaint = ask;
              root().object.markNeedsPaint();
            },
            [2, 2, 2, 2, 2],
          ),
        };

    for (final MapEntry(key: moment, value: (arrange, frames))
        in moments.entries) {
      for (final (index, request) in requests.entries.indexed) {
        test('${request.key} $moment takes ${frames[index]} frame(s), and the '
            'next request is served', () async {
          await attach();
          arrange(request.value);
          await pumpEventQueue();
          expect(owner.flushes, frames[index]);
          if (request.key == 'a setState') expect(target.builds, 2);
          if (request.key == 'a notifier') expect(seen, [0, 1]);
          if (request.key == 'a paint') expect(hooks.paints, greaterThan(0));

          owner.flushes = 0;
          final builds = target.builds;
          target.mark();
          await pumpEventQueue();
          expect((owner.flushes, target.builds), (1, builds + 1));
        });
      }
    }
  });

  group('a reconcile made inside a frame, after its build step', () {
    // The new value marks its watcher, and the same reconcile builds it. The
    // frame then ends with nothing owed, and the owner has announced a flush
    // that nobody scheduled.
    test('in a painter does not lose the setStates that come after the '
        'frame', () async {
      final hooks = _Hooks();
      final handle = _Handle();
      final seen = <int>[];
      Component provide(int value) => Provider<int>.value(
        value: value,
        child: _Probe(
          handle: handle,
          onBuild: (context) {
            seen.add(context.watch<int>());
            return const _Leaf();
          },
        ),
      );
      binding.attachRoot(_Render(hooks: hooks, child: provide(1)));
      Element? provider;
      void find(Element element) {
        if (element.component is Provider<int>) provider = element;
        element.visitChildren(find);
      }

      find(binding.rootElement!);
      hooks.onPaint = () => provider!.update(provide(2));
      (binding.rootElement! as _RenderBoxElement).object.markNeedsPaint();
      await pumpEventQueue();
      expect(seen, [1, 2]);

      handle.mark();
      await pumpEventQueue();
      expect(seen, [1, 2, 2]);
    });

    test('in a held mark does not lose the setStates that come after the '
        'frame', () async {
      final handle = _Handle();
      final trigger = _Handle();
      void Function()? inBuild;
      binding.attachRoot(
        _Group(
          children: [
            _Probe(handle: handle),
            _Probe(
              handle: trigger,
              onBuild: (_) {
                inBuild?.call();
                return const _Leaf();
              },
            ),
          ],
        ),
      );
      final root = binding.rootElement!;
      inBuild = () => binding.deferMark(() {
        inBuild = null;
        handle.mark();
        root.update(
          _Group(
            children: [
              _Probe(handle: handle),
              _Probe(handle: trigger),
            ],
          ),
        );
      });
      trigger.mark();
      await pumpEventQueue();
      expect(inBuild, isNull);

      final builds = handle.builds;
      handle.mark();
      await pumpEventQueue();
      expect(handle.builds, builds + 1);
    });
  });

  group('after detachRoot', () {
    test('no frame runs for a render tree that is gone', () async {
      binding.attachRoot(_Render(hooks: _Hooks(), child: const _Render()));
      await pumpEventQueue();
      final before = owner.flushes;
      binding.detachRoot();
      await pumpEventQueue();
      expect(owner.flushes, before);
    });

    test('no frame runs for a tree without a renderer', () async {
      binding.attachRoot(const _Probe());
      await pumpEventQueue();
      final before = owner.flushes;
      binding.detachRoot();
      await pumpEventQueue();
      expect(owner.flushes, before);
    });
  });

  test('a provider that a frame puts above a keyed watcher gives it the value '
      'within two frames', () async {
    final host = _Handle();
    final seen = <int?>[];
    // One instance, so that only its own mark rebuilds the watcher.
    final watcher = _Probe(
      key: GlobalKey(),
      onBuild: (context) {
        seen.add(context.watch<int?>());
        return const _Leaf();
      },
    );
    binding.attachRoot(
      _Probe(
        handle: host,
        onBuild: (_) => host.builds.isEven
            ? Provider<int>.value(value: 7, child: watcher)
            : watcher,
      ),
    );
    await pumpEventQueue();
    owner.flushes = 0;
    host.mark();
    await pumpEventQueue();
    expect(seen.last, 7);
    expect(owner.flushes, lessThanOrEqualTo(2));
    host.mark();
    await pumpEventQueue();
    expect(seen.last, isNull);
    expect(owner.flushes, lessThanOrEqualTo(4));
  });

  test('a notifier that changes while a failed build keeps its keyed watcher '
      'out of the tree reaches the watcher when it is back', () async {
    final counter = _Counter();
    final key = GlobalKey();
    final seen = <int>[];
    final host = _Handle();
    final provider = StateNotifierProvider<_Counter, int>.value(
      value: counter,
      key: key,
      child: _Probe(
        onBuild: (context) {
          seen.add(context.watch<int>());
          return const _Leaf();
        },
      ),
    );
    binding.attachRoot(
      _Probe(
        handle: host,
        onBuild: (_) => switch (host.builds) {
          1 => _Group(children: [provider]),
          2 => _Probe(
            onBuild: (_) {
              counter.increment();
              throw StateError('build');
            },
          ),
          _ => provider,
        },
      ),
    );
    host.mark();
    expect(binding.pump, throwsStateError);
    host.mark();
    binding.pump();
    await pumpEventQueue();
    expect(seen.last, 1);
  });

  group('errors', () {
    test('a mark, a render step and a paint step that throw are each reported, '
        'a build that throws is rethrown and keeps the render and paint steps '
        'from running, and the next frame that is asked for serves what is '
        'owed', () async {
      final hooks = _Hooks();
      final handle = _Handle();
      var fail = false;
      binding.attachRoot(
        _Render(
          hooks: hooks,
          child: _Probe(
            handle: handle,
            onBuild: (_) {
              if (fail) throw StateError('build');
              return const _Leaf();
            },
          ),
        ),
      );
      void arm({required bool build}) {
        fail = build;
        hooks
          ..onRender = (() => throw StateError('render'))
          ..onPaint = (() => throw StateError('paint'));
        (binding.rootElement! as _RenderBoxElement).object.markNeedsPaint();
        handle.mark();
      }

      // One frame that reports [reported] and throws [thrown], and none after
      // it.
      Future<void> expectOneFrame({
        List<String> reported = const [],
        String? thrown,
      }) async {
        final before = owner.flushes;
        String? caught;
        try {
          binding.pump();
        } on StateError catch (error) {
          caught = error.message;
        }
        expect(caught, thrown);
        await pumpEventQueue();
        expect(owner.flushes, before + 1);
        expect([
          for (final report in owner.takeErrors())
            (report.exception as StateError).message,
        ], reported);
      }

      void failMark() => throw StateError('mark');
      final stepsLeft = (isNotNull, isNotNull);
      void expectHooks((Matcher, Matcher) left) {
        expect(hooks.onRender, left.$1);
        expect(hooks.onPaint, left.$2);
      }

      // Every step but the build throws: each of them ran.
      arm(build: false);
      binding.deferMark(failMark);
      await expectOneFrame(reported: ['mark', 'render', 'paint']);
      expectHooks((isNull, isNull));
      expect(hooks.paints, 2);

      arm(build: false);
      await expectOneFrame(reported: ['render', 'paint']);
      expectHooks((isNull, isNull));
      expect(hooks.paints, 3);

      // The build throws too: nothing after it ran.
      arm(build: true);
      binding.deferMark(failMark);
      await expectOneFrame(reported: ['mark'], thrown: 'build');
      expectHooks(stepsLeft);
      expect(hooks.paints, 3);

      arm(build: true);
      await expectOneFrame(thrown: 'build');
      expectHooks(stepsLeft);
      expect(hooks.paints, 3);

      fail = false;
      hooks
        ..onRender = null
        ..onPaint = null;
      final (builds, flushes) = (handle.builds, owner.flushes);
      handle.mark();
      await pumpEventQueue();
      expect((handle.builds, hooks.paints), (builds + 1, 4));
      expect(owner.flushes, flushes + 1);
    });
  });

  group('re-entry', () {
    Map<String, void Function()> entries(TreeBinding of) => {
      'pump': of.pump,
      'attachRoot': () => of.attachRoot(const _Leaf()),
      'detachRoot': of.detachRoot,
      'dispose': of.dispose,
    };

    test('from a State.dispose run by finalizeTree is refused and changes '
        'nothing', () async {
      final handle = _Handle();
      final errors = <String, Object>{};
      binding.attachRoot(
        _Group(
          children: [
            _Probe(handle: handle),
            _Probe(
              onDispose: () {
                for (final MapEntry(:key, :value) in entries(binding).entries) {
                  try {
                    value();
                  } catch (error) {
                    errors[key] = error;
                  }
                }
                binding.scheduleFrame();
              },
            ),
          ],
        ),
      );
      final root = binding.rootElement!;
      root.update(_Group(children: [_Probe(handle: handle)]));
      owner.finalizeTree();
      expect(errors.keys, ['pump', 'attachRoot', 'detachRoot', 'dispose']);
      expect(errors.values, everyElement(isStateError));
      expect(binding.rootElement, same(root));

      owner.flushes = 0;
      final builds = handle.builds;
      handle.mark();
      await pumpEventQueue();
      expect((owner.flushes, handle.builds), (1, builds + 1));
    });

    test('from the mount of another owner is accepted, because this one is '
        'idle', () async {
      final handle = _Handle();
      binding.attachRoot(_Probe(handle: handle));
      handle.mark();
      final other = BuildOwner();
      addTearDown(other.unmountRoot);
      other.mountRoot(_Probe(onInit: (_) => binding.pump()));
      expect(handle.builds, 2);
      final before = owner.flushes;
      await pumpEventQueue();
      expect(owner.flushes, before);
    });
  });

  test('two bindings whose trees write to one notifier each take one frame '
      'for a change, and both show the last state', () async {
    final otherOwner = _CountingBuildOwner();
    final other = TreeBinding(owner: otherOwner);
    addTearDown(other.dispose);
    final counter = _Counter();
    final seen = <List<int>>[[], []];
    final writers = [_Handle(), _Handle()];
    var write = false;
    Component tree(int index) => StateNotifierProvider<_Counter, int>.value(
      value: counter,
      child: _Group(
        children: [
          _Probe(
            onBuild: (context) {
              seen[index].add(context.watch<int>());
              return const _Leaf();
            },
          ),
          _Probe(
            handle: writers[index],
            onBuild: (_) {
              if (write) counter.increment();
              return const _Leaf();
            },
          ),
        ],
      ),
    );
    binding.attachRoot(tree(0));
    other.attachRoot(tree(1));
    await pumpEventQueue();
    owner.flushes = otherOwner.flushes = 0;

    counter.increment();
    await pumpEventQueue();
    expect((owner.flushes, otherOwner.flushes), (1, 1));

    write = true;
    for (final writer in writers) {
      writer.mark();
    }
    await pumpEventQueue();
    expect(seen[0].last, counter.state);
    expect(seen[1].last, counter.state);
    expect(owner.flushes, lessThanOrEqualTo(4));
    expect(otherOwner.flushes, lessThanOrEqualTo(4));

    binding.dispose();
    write = false;
    counter.increment();
    await pumpEventQueue();
    expect(seen[1].last, counter.state);
  });
}
