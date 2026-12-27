import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';

/// Runs [hook] at the named point of a state's life.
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
  const _Group({super.children});
}

/// A render object that can fail when its children change.
class _Box extends RenderObject {
  bool failNext = false;

  @override
  void childrenChanged() {
    if (!failNext) return;
    failNext = false;
    throw StateError('children refused');
  }
}

/// Counts the render steps it is asked for.
class _CountingOwner extends PaintingRenderOwner {
  _CountingOwner(super.onPaint);

  int renders = 0;

  @override
  void flush(List<Element> rebuilt) {
    renders++;
    super.flush(rebuilt);
  }
}

/// A render element's component with one child, and the root of a render tree
/// when it is given [renderOwner].
class _Render extends RenderComponent {
  const _Render({this.renderOwner, this.box, this.child = const _Leaf()});

  final RenderOwner? renderOwner;
  final _Box? box;
  final Component child;

  @override
  RenderElement createElement() => _RenderBoxElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => box ?? _Box();
}

class _RenderBoxElement extends RenderElement {
  _RenderBoxElement(_Render super.component);

  Element? _child;

  @override
  RenderOwner? createRenderOwner() => (component as _Render).renderOwner;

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

class _Counter extends StateNotifier<int> {
  _Counter() : super(0);

  void increment() => state++;
}

void main() {
  group('attaching and taking down', () {
    test('a binding made on an owner that already owes a flush runs a frame '
        'for it', () async {
      final owner = BuildOwner();
      late _ProbeState state;
      var builds = 0;
      owner.mountRoot(
        _Probe(
          onInit: (s) => state = s,
          onBuild: (_) {
            builds++;
            return const _Leaf();
          },
        ),
      );
      state.mark();
      expect(owner.needsFlush, isTrue);

      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      await pumpEventQueue();

      expect(builds, 2);
      expect(owner.needsFlush, isFalse);
    });

    test('dispose gives onNeedsFlush back when a State.dispose throws', () {
      final owner = RecordingBuildOwner();
      final binding = TreeBinding(owner: owner)
        ..attachRoot(_Probe(onDispose: () => throw StateError('dispose')));
      final root = binding.rootElement!;

      binding.dispose();

      expect(
        owner.errors.single.exception,
        isA<StateError>().having((e) => e.message, 'message', 'dispose'),
      );
      expect(root.mounted, isFalse);
      expect(owner.onNeedsFlush, isNull);
    });

    test('attachRoot from a State.dispose of detachRoot leaves nothing '
        'attached when it throws', () {
      final binding = TreeBinding();
      Object? refused;
      var mounted = 0;
      binding.attachRoot(
        _Probe(
          onDispose: () {
            try {
              binding.attachRoot(_Probe(onInit: (_) => mounted++));
            } catch (error) {
              refused = error;
            }
          },
        ),
      );

      binding.detachRoot();

      expect(refused, isStateError);
      expect(mounted, 0);
      expect(binding.rootElement, isNull);
    });

    test('attachRoot paints the first frame when a held mark throws', () async {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      var paints = 0;
      final app = _Render(
        renderOwner: PaintingRenderOwner((_) => paints++),
        child: _Probe(
          onInit: (_) => binding.deferMark(() => throw StateError('mark')),
        ),
      );

      expect(reportedBy(binding, () => binding.attachRoot(app)), [
        isStateError,
      ]);
      expect(binding.rootElement, isNotNull);
      await pumpEventQueue();

      expect(paints, 1);
    });
  });

  group('frames', () {
    test('a provided value that changes takes one frame', () async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      final renderOwner = _CountingOwner((_) {});
      late _ProbeState state;
      var value = 0;
      final seen = <int?>[];
      final reader = _Probe(
        onBuild: (context) {
          seen.add(context.dependOnInheritedValueOfExactType<int>());
          return const _Leaf();
        },
      );
      binding.attachRoot(
        _Render(
          renderOwner: renderOwner,
          child: _Probe(
            onInit: (s) => state = s,
            onBuild: (_) =>
                InheritedComponent<int>(value: value, child: reader),
          ),
        ),
      );
      await pumpEventQueue();
      final before = renderOwner.renders;

      value = 1;
      state.mark();
      await pumpEventQueue();

      expect(seen, [0, 1]);
      expect(renderOwner.renders - before, 1);
    });

    test('a render tree marked by a later painter is painted again', () async {
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      final box = _Box();
      var firstPaints = 0;
      var secondPaints = 0;
      final first = PaintingRenderOwner((_) => firstPaints++);
      final second = PaintingRenderOwner((_) {
        if (secondPaints++ == 0) box.markNeedsPaint();
      });
      binding.attachRoot(
        _Group(
          children: [
            _Render(renderOwner: first, box: box),
            _Render(renderOwner: second),
          ],
        ),
      );
      expect(first.needsPaint, isTrue);

      await pumpEventQueue();

      expect(firstPaints, 2);
      expect(first.needsPaint, isFalse);
    });

    test('a renderer whose mount threw is not painted', () {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      late _ProbeState state;
      var show = false;
      var paints = 0;
      binding.attachRoot(
        _Probe(
          onInit: (s) => state = s,
          onBuild: (_) => show
              ? _Render(
                  renderOwner: PaintingRenderOwner((_) => paints++),
                  child: _Probe(onInit: (_) => throw StateError('init')),
                )
              : const _Leaf(),
        ),
      );

      show = true;
      state.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);

      expect(paints, 0);
    });

    test('a render object that throws does not stop the lists of the others '
        'from being made', () async {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      final a = _Box();
      final b = _Box();
      late _ProbeState stateA;
      late _ProbeState stateB;
      var show = false;
      Component content(BuildContext _) =>
          show ? const _Render() : const _Leaf();
      binding.attachRoot(
        _Render(
          renderOwner: PaintingRenderOwner((_) {}),
          child: _Group(
            children: [
              _Render(
                box: a,
                child: _Probe(onInit: (s) => stateA = s, onBuild: content),
              ),
              _Render(
                box: b,
                child: _Probe(onInit: (s) => stateB = s, onBuild: content),
              ),
            ],
          ),
        ),
      );
      a.failNext = true;
      show = true;
      stateA.mark();
      stateB.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(b.children, hasLength(1));
      binding.pump();

      expect(a.children, hasLength(1));
      expect(b.children, hasLength(1));
    });

    test('a build that keeps throwing does not keep frames running', () async {
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      late _ProbeState state;
      var builds = 0;
      var fail = false;
      binding.attachRoot(
        _Probe(
          onInit: (s) => state = s,
          onBuild: (_) {
            builds++;
            if (fail) throw StateError('build');
            return const _Leaf();
          },
        ),
      );
      fail = true;
      state.mark();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      await pumpEventQueue();
      expect(builds, 2);

      fail = false;
      state.mark();
      await pumpEventQueue();
      expect(builds, 3);
    });
  });

  group('delivery', () {
    test('a state change reaches its watchers beneath a provider of another '
        'binding', () async {
      final other = TreeBinding()..dispose();
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      final counter = _Counter();
      final seen = <int>[];
      binding.attachRoot(
        Provider<TreeBinding>.value(
          value: other,
          child: StateNotifierProvider<_Counter, int>.value(
            value: counter,
            child: _Probe(
              onBuild: (context) {
                seen.add(context.watch<int>());
                return const _Leaf();
              },
            ),
          ),
        ),
      );

      counter.increment();
      await pumpEventQueue();

      expect(seen, [0, 1]);
    });

    for (final when in ['build', 'paint', 'dispose']) {
      test(
        'a state change made during a $when reaches its watchers once',
        () async {
          final binding = TreeBinding();
          addTearDown(binding.dispose);
          final counter = _Counter();
          final seen = <int>[];
          late _ProbeState state;
          var armed = false;
          void fire(String at) {
            if (!armed || at != when) return;
            armed = false;
            counter.increment();
          }

          var show = true;
          final watcher = _Probe(
            onBuild: (context) {
              seen.add(context.watch<int>());
              return const _Leaf();
            },
          );
          final box = _Box();
          binding.attachRoot(
            StateNotifierProvider<_Counter, int>.value(
              value: counter,
              child: _Render(
                box: box,
                renderOwner: PaintingRenderOwner((_) => fire('paint')),
                child: _Group(
                  children: [
                    watcher,
                    _Probe(
                      onInit: (s) => state = s,
                      onBuild: (_) {
                        fire('build');
                        return show
                            ? _Probe(onDispose: () => fire('dispose'))
                            : const _Leaf();
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
          armed = true;
          show = false;
          box.markNeedsPaint();
          state.mark();
          await pumpEventQueue();

          expect(armed, isFalse);
          expect(seen, [0, 1]);
        },
      );
    }
  });
}
