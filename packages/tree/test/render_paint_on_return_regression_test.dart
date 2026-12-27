// Attacks the render tree where it meets the element lifecycle: objects that
// change while they are away, several reconciles between two frames, a render
// owner that remembers which objects changed, and frames that the binding
// schedules itself.
import 'dart:async';
import 'dart:collection';
import 'dart:math' show Random;

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';

/// Thrown on purpose by a component of this file.
class Planned implements Exception {
  Planned(this.what);
  final String what;
  @override
  String toString() => 'Planned: $what';
}

// --- The renderer ---

/// What a test runs at a point of an object's or an element's life.
class Hooks {
  void Function()? onUpdate;
  void Function()? onChildren;
  void Function()? onDeactivate;
}

class Shape extends RenderObject {
  Shape(this._label, this.hooks);

  static int _next = 0;
  final int id = _next++;
  final Hooks? hooks;

  String _label;
  String get label => _label;
  set label(String value) {
    if (value == _label) return;
    _label = value;
    if (owner case final RecordingOwner owner) owner.relabelled = true;
    markNeedsPaint();
  }

  // A children list that changes is not reported through requestPaint: the
  // object whose list it is hears of it here.
  @override
  void childrenChanged() {
    if (owner case final RecordingOwner owner) owner.heard.add(this);
    hooks?.onChildren?.call();
  }

  /// What this object shows itself.
  String get own => '$id:$label${[for (final c in children) (c as Shape).id]}';

  /// This object and what is beneath it.
  String describe() =>
      '$id:$label(${children.map((c) => (c as Shape).describe()).join(' ')})';
}

/// Remembers each object it was told of, as a renderer that paints object by
/// object does.
class RecordingOwner extends PaintingRenderOwner {
  RecordingOwner(super.onPaint);

  final Set<RenderObject> heard = Set.identity();

  /// Whether a label in the tree changed since the last paint. It may have
  /// changed back, and then two paints in a row show the same.
  bool relabelled = false;

  void Function(RenderObject object)? onTold;

  @override
  void requestPaint(RenderObject object) {
    heard.add(object);
    onTold?.call(object);
    super.requestPaint(object);
  }
}

/// What one root painted, and what was wrong with it.
class Screen {
  final List<String> paints = [];
  int idlePaints = 0;
  final List<String> untold = [];
  final Map<Shape, String> _known = Map.identity();
  late final RecordingOwner owner = RecordingOwner(_paint);
  void Function()? onPaint;

  void _paint(RenderObject root) {
    final shown = (root as Shape).describe();
    if (paints.lastOrNull == shown && !owner.relabelled) idlePaints++;
    owner.relabelled = false;
    paints.add(shown);
    final visited = <Shape>[];
    void visit(Shape shape) {
      visited.add(shape);
      final own = shape.own;
      // The root itself is looked at by a test of its own.
      final first = !_known.containsKey(shape);
      if (_known[shape] != own &&
          !owner.heard.contains(shape) &&
          !(first && shape == root)) {
        untold.add(own);
      }
      _known[shape] = own;
      for (final child in shape.children) {
        visit(child as Shape);
      }
    }

    visit(root);
    // What it was told of an object that is away is kept: a test of its own
    // looks at an owner that forgets it.
    owner.heard.removeAll(visited);
    onPaint?.call();
  }
}

class Box extends RenderComponent {
  const Box(
    this.label, {
    this.children = const [],
    this.hooks,
    this.onCreate,
    super.key,
  });

  final String label;
  final List<Component> children;
  final Hooks? hooks;
  final void Function(BoxElement element)? onCreate;

  Box copy(String label, List<Component> children) => Box(
    label,
    children: children,
    hooks: hooks,
    onCreate: onCreate,
    key: key,
  );

  @override
  RenderElement createElement() => BoxElement(this);

  @override
  Shape createRenderObject(BuildContext context) => Shape(label, hooks);

  @override
  void updateRenderObject(BuildContext context, Shape object) {
    hooks?.onUpdate?.call();
    object.label = label;
  }
}

/// Draws again only the objects it was told of since the last paint, and puts
/// the document together from what it drew.
class ObjectPainter extends RenderOwner {
  final Map<RenderObject, String> _drawn = Map.identity();
  final List<String> documents = [];
  final Set<RenderObject> _told = Set.identity();

  @override
  void requestPaint(RenderObject object) {
    _told.add(object);
    super.requestPaint(object);
  }

  @override
  void paint() {
    for (final object in _told) {
      // One that has left the tree is not drawn.
      if (identical(object.owner, this)) {
        _drawn[object] = (object as Shape).label;
      }
    }
    _told.clear();
    super.paint();
  }

  @override
  void performPaint(RenderObject root) {
    String put(RenderObject object) =>
        '${_drawn[object] ?? 'never drawn'}'
        '(${object.children.map(put).join(' ')})';
    documents.add(put(root));
  }
}

/// The root of a render tree that an [ObjectPainter] paints.
class ObjectSurface extends Box {
  const ObjectSurface(super.label, this.painter, {super.children});
  final ObjectPainter painter;
  @override
  RenderElement createElement() => ObjectSurfaceElement(this);
}

class ObjectSurfaceElement extends BoxElement {
  ObjectSurfaceElement(ObjectSurface super.component);
  @override
  RenderOwner createRenderOwner() => (component as ObjectSurface).painter;
}

/// The root of a render tree.
class Surface extends Box {
  const Surface(
    super.label, {
    super.children,
    super.hooks,
    super.onCreate,
    super.key,
  });

  @override
  Surface copy(String label, List<Component> children) => Surface(
    label,
    children: children,
    hooks: hooks,
    onCreate: onCreate,
    key: key,
  );

  @override
  RenderElement createElement() => SurfaceElement(this);
}

class BoxElement extends RenderElement {
  BoxElement(Box super.component);

  List<Element> _children = const [];

  Box get box => component as Box;
  Shape get shape => renderObject as Shape;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    box.onCreate?.call(this);
    _reconcile();
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _reconcile();
  }

  void _reconcile() {
    _children = updateChildren(_children, box.children);
  }

  @override
  void deactivate() {
    box.hooks?.onDeactivate?.call();
    super.deactivate();
  }

  @override
  void visitChildren(void Function(Element child) visitor) =>
      _children.forEach(visitor);

  @override
  void forgetChild(Element child) {
    _children = [
      for (final held in _children)
        if (!identical(held, child)) held,
    ];
    super.forgetChild(child);
  }
}

class SurfaceElement extends BoxElement {
  SurfaceElement(Surface super.component);
  final Screen screen = Screen();
  @override
  RenderOwner createRenderOwner() => screen.owner;
}

// --- Components that show nothing themselves ---

class Group extends MultiChildComponent {
  const Group(List<Component> children, {super.key})
    : super(children: children);
}

class Turner extends StatefulComponent {
  const Turner(this.children, this.fuzz, {super.key});
  final List<Component> children;
  final Fuzz fuzz;
  @override
  State<Turner> createState() => TurnerState();
}

class TurnerState extends State<Turner> {
  bool _reversed = false;
  bool failing = false;
  bool failOnDispose = false;

  void turn() => setState(() => _reversed = !_reversed);
  void again() => setState(() {});

  @override
  void initState() => component.fuzz.states.add(this);

  @override
  void dispose() {
    component.fuzz.states.remove(this);
    if (failOnDispose) throw Planned('dispose');
  }

  @override
  Component build(BuildContext context) {
    if (failing) throw Planned('build');
    return Group(
      _reversed ? component.children.reversed.toList() : component.children,
    );
  }
}

class Host extends StatefulComponent {
  const Host(this.initial, this.onCreate);
  final Component initial;
  final void Function(HostState state) onCreate;
  @override
  State<Host> createState() {
    final state = HostState();
    onCreate(state);
    return state;
  }
}

class HostState extends State<Host> {
  Component? _shown;
  void show(Component next) => setState(() => _shown = next);
  void again() => setState(() {});
  @override
  Component build(BuildContext context) => _shown ?? component.initial;
}

/// Counts the frames that run on it.
class CountingOwner extends RecordingBuildOwner {
  int flushes = 0;
  @override
  List<Element> flush() {
    flushes++;
    return super.flush();
  }
}

(TreeBinding, HostState) mount(Component initial) {
  final binding = TreeBinding(owner: CountingOwner());
  late HostState host;
  binding.attachRoot(Host(initial, (state) => host = state));
  return (binding, host);
}

List<Element> elementsFrom(Element root) {
  final out = <Element>[];
  void visit(Element element) {
    out.add(element);
    element.visitChildren(visit);
  }

  visit(root);
  return out;
}

/// Compares each object of [made] with the element tree of [binding].
void expectAgreement(
  TreeBinding binding,
  Iterable<BoxElement> made,
  String reason,
) {
  final beneath = Map<BoxElement, List<Shape>>.identity();
  void visit(Element element, BoxElement? above) {
    if (!element.active) fail('$reason: inactive in the tree');
    var next = above;
    if (element is BoxElement) {
      next = element;
      beneath[element] = [];
      final shape = element.shape;
      final isRoot = element is SurfaceElement;
      final parent = isRoot ? null : above?.shape;
      final owner = isRoot ? element.screen.owner : parent?.owner;
      if (!identical(shape.parent, parent)) fail('$reason: parent');
      if (!identical(shape.owner, owner)) fail('$reason: owner');
      if (shape.depth != (parent == null ? 0 : parent.depth + 1)) {
        fail('$reason: depth');
      }
      if (parent != null) beneath[above]!.add(shape);
    }
    element.visitChildren((child) => visit(child, next));
  }

  visit(binding.rootElement!, null);
  beneath.forEach((element, children) {
    if (element.shape.owner == null) return;
    expect(element.shape.children, children, reason: '$reason: children');
  });
  for (final element in made) {
    if (beneath.containsKey(element)) continue;
    // A root that was dropped keeps its owner until it unmounts.
    if (element is SurfaceElement && element.mounted) continue;
    if (element.shape.parent != null || element.shape.owner != null) {
      fail('$reason: one that left is still attached');
    }
  }
}

// --- Random trees ---

class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;
  final List<BoxElement> made = [];
  final Set<TurnerState> states = Set.identity();
  final List<GlobalKey> keys = List.generate(10, (_) => GlobalKey());
  final Queue<void Function()> microtasks = Queue();
  (Object, StackTrace)? uncaught;

  /// Runs the oldest microtask, and throws what it throws.
  void runMicrotask() {
    microtasks.removeFirst()();
    final error = uncaught;
    uncaught = null;
    if (error != null) Error.throwWithStackTrace(error.$1, error.$2);
  }

  /// Whether hooks may throw, and whether they may change other objects.
  bool mayFail = false;
  bool mayMark = false;
  int threw = 0;

  /// What the last [attempt] threw, or null.
  Object? error;

  /// How many errors of a render or paint step were reported, how many of a
  /// disposal, and how many follow-up frames ran after a frame that reported.
  /// The errors of builds are counted by frame, in [failedBuilds].
  int reportedSteps = 0;
  int reportedDisposals = 0;
  int followUps = 0;

  /// Takes what was reported to [owner], and says whether that was anything
  /// and whether an error of a build was among it. It may only be an error
  /// that this test provokes in a build, in a disposal or, when a frame ran,
  /// in one of its [steps].
  ({bool any, bool build}) takeReports(
    CountingOwner owner, {
    bool steps = false,
  }) {
    final reports = owner.takeErrors();
    var build = false;
    for (final report in reports) {
      switch (report.exception) {
        case Planned(what: 'dispose'):
          reportedDisposals++;
        case Planned(what: 'children' || 'paint') when steps:
          reportedSteps++;
        case Planned(what: 'build' || 'update' || 'deactivate'):
          build = true;
        case StateError(:final message)
            when message.contains('Duplicate GlobalKey'):
          build = true;
        default:
          fail('an unexpected report: $report');
      }
    }
    return (any: reports.isNotEmpty, build: build);
  }

  /// How many frames had a build that failed.
  int failedBuilds = 0;
  int good = 0;
  int awayMarks = 0;
  int _labels = 0;

  bool chance(int percent) => random.nextInt(100) < percent;
  String label() => 'n${_labels++}';

  /// Changes some object, in a tree or not.
  void markOne() {
    if (made.isEmpty) return;
    final element = made[random.nextInt(made.length)];
    if (!element.mounted) return;
    if (element.shape.owner == null) awayMarks++;
    element.shape.label = label();
  }

  Hooks hooks() {
    final hooks = Hooks();
    void Function() hook(String what, int fail) => () {
      if (mayMark && chance(8)) markOne();
      if (mayFail && chance(fail)) throw Planned(what);
    };
    return hooks
      ..onUpdate = hook('update', 5)
      ..onChildren = hook('children', 5)
      ..onDeactivate = hook('deactivate', 4);
  }

  List<Component> children(List<GlobalKey> free, int depth) => [
    for (var i = random.nextInt(4); i > 0; i--) one(free, depth),
  ];

  Component one(List<GlobalKey> free, int depth) {
    GlobalKey? key;
    if (free.isNotEmpty && chance(65)) {
      key = free.removeAt(random.nextInt(free.length));
    }
    final type = key != null ? keys.indexOf(key) % 5 : random.nextInt(5);
    final inner = depth == 0 ? const <Component>[] : children(free, depth - 1);
    return switch (type) {
      0 => Group(inner, key: key),
      1 => Turner(inner, this, key: key),
      2 => Surface(
        label(),
        key: key,
        hooks: hooks(),
        onCreate: _created,
        children: inner,
      ),
      _ => Box(
        label(),
        key: key,
        hooks: hooks(),
        onCreate: _created,
        children: inner,
      ),
    };
  }

  void _created(BoxElement element) {
    made.add(element);
    if (element is SurfaceElement) {
      element.screen.onPaint = () {
        if (mayMark && chance(6)) markOne();
        if (mayFail && chance(3)) throw Planned('paint');
      };
    }
  }

  Component tree() => Group(children(List.of(keys), 4));

  Set<GlobalKey> keysIn(Component component) => {
    if (component.key case final GlobalKey key) key,
    for (final child in switch (component) {
      Group(:final children) => children,
      Turner(:final children) => children,
      Box(:final children) => children,
      _ => const <Component>[],
    })
      ...keysIn(child),
  };

  /// Runs [work] and says whether it threw one of the errors that this test
  /// provokes.
  bool attempt(void Function() work) {
    error = null;
    try {
      work();
      good++;
      return false;
    } on Planned catch (e) {
      error = e;
      threw++;
      return true;
    } on StateError catch (e) {
      if (!e.message.contains('Duplicate GlobalKey')) rethrow;
      error = e;
      threw++;
      return true;
    }
  }
}

void _run(Fuzz fuzz, int seed, {required int steps}) {
  final (binding, host) = mount(fuzz.tree());
  // Whether the next paint may repeat the one before.
  var loose = false;

  final owner = binding.owner as CountingOwner;
  // Whether the last frame reported, and what it left waits to be asked for.
  var waiting = false;

  // The trees agree after every frame, and every surface shows itself as it
  // stands, unless a hook marked it since it was painted.
  void checkFrame(String reason) {
    expectAgreement(binding, fuzz.made, reason);
    for (final element in elementsFrom(binding.rootElement!)) {
      if (element is! SurfaceElement) continue;
      final screen = element.screen;
      if (screen.owner.needsFlush || screen.owner.needsPaint) continue;
      if (screen.paints.isEmpty) fail('$reason: never painted');
      expect(
        screen.paints.last,
        element.shape.describe(),
        reason: '$reason: stale after a frame',
      );
    }
  }

  // Runs [work], which runs one frame or none. No frame throws, and each
  // renders and paints, one with a failed build included. One that reported an
  // error schedules at most one, which runs here, and a follow-up that reports
  // too schedules none.
  void frame(String reason, void Function() work, {bool isFollowUp = false}) {
    final flushes = owner.flushes;
    if (fuzz.attempt(work)) fail('$reason: a frame threw ${fuzz.error}');
    // A microtask whose frame a pump has run since.
    if (owner.flushes == flushes) return;
    final reported = fuzz.takeReports(owner, steps: true);
    if (reported.build) {
      fuzz.failedBuilds++;
      fuzz.threw++;
    }
    checkFrame(reason);
    waiting = reported.any;
    if (!waiting) return;
    loose = true;
    for (var left = fuzz.microtasks.length; left > 0; left--) {
      // One that a pump has overtaken runs no frame.
      final before = owner.flushes;
      frame(reason, fuzz.runMicrotask, isFollowUp: true);
      if (owner.flushes == before) continue;

      if (isFollowUp) {
        fail('$reason: a follow-up that reported scheduled another');
      }
      fuzz.followUps++;
      return;
    }
  }

  // Asks for a frame in one of the ways there are.
  void ask() {
    final attached = [
      for (final element in fuzz.made)
        if (element.mounted && element.shape.owner != null) element.shape,
    ];
    switch (fuzz.random.nextInt(3)) {
      case 0 when attached.isNotEmpty:
        attached[fuzz.random.nextInt(attached.length)].markNeedsPaint();
      case 1:
        host.again();
      default:
        binding.scheduleFrame();
    }
  }

  // Runs what is scheduled, asks for a frame after one that reported, and
  // fails when that does not end.
  void settle(String reason) {
    for (var i = 0; waiting || fuzz.microtasks.isNotEmpty; i++) {
      if (i > 60) fail('$reason: frames without end');
      // A painter that keeps marking is ended here, not by the binding.
      if (i > 8) fuzz.mayMark = fuzz.mayFail = false;
      if (fuzz.microtasks.isEmpty) {
        ask();
        if (fuzz.microtasks.isEmpty) fail('$reason: no frame was scheduled');
      }
      frame(reason, fuzz.runMicrotask);
    }
  }

  void check(String reason) {
    expectAgreement(binding, fuzz.made, reason);
    for (final element in elementsFrom(binding.rootElement!)) {
      if (element is! SurfaceElement) continue;
      final screen = element.screen;
      if (screen.owner.needsFlush) fail('$reason: a list is owed');
      if (screen.owner.needsPaint) fail('$reason: a paint is owed');
      final paints = screen.paints;
      if (paints.isEmpty) fail('$reason: never painted');
      expect(paints.last, element.shape.describe(), reason: '$reason: stale');
      expect(screen.untold, isEmpty, reason: '$reason: owner not told');
      if (!loose && screen.idlePaints > 0) {
        fail('$reason: painted without a change');
      }
      screen.idlePaints = 0;
    }
    loose = false;
  }

  settle('seed $seed, mount');
  check('seed $seed, mount');
  for (var step = 0; step < steps; step++) {
    final reason = 'seed $seed, step $step';
    fuzz.mayFail = fuzz.chance(35);
    fuzz.mayMark = fuzz.chance(50);
    final changes = 1 + fuzz.random.nextInt(4);
    var outside = 0;
    for (var i = 0; i < changes; i++) {
      final here = elementsFrom(binding.rootElement!);
      switch (fuzz.random.nextInt(7)) {
        case 0:
          fuzz.markOne();
        case 1:
          for (final state in List.of(fuzz.states)) {
            if (!state.context.mounted || !fuzz.chance(30)) continue;
            state.failing = fuzz.mayFail && fuzz.chance(25);
            state.failOnDispose = fuzz.mayFail && fuzz.chance(10);
            try {
              state.turn();
            } on StateError {
              // Its element is inactive.
            }
          }
        case 2:
          // A render element updated outside a frame, which may take a key
          // from elsewhere.
          outside++;
          final boxes = here.whereType<BoxElement>().toList();
          if (boxes.isEmpty) continue;
          final element = boxes[fuzz.random.nextInt(boxes.length)];
          final free = fuzz.chance(15)
              ? List.of(fuzz.keys)
              : fuzz.keysIn(element.box).toList();
          for (Element? e = element; e != null; e = _parentIn(here, e)) {
            free.remove(e.key);
          }
          if (fuzz.attempt(
            () => element.update(
              element.box.copy(fuzz.label(), fuzz.children(free, 3)),
            ),
          )) {
            loose = true;
            // It may have thrown before anything asked for a frame. What it
            // owes is served by the next one, which is asked for here.
            binding.scheduleFrame();
          }
        case 3:
          // The whole tree reconciled outside a frame.
          outside++;
          late Element top;
          binding.rootElement!.visitChildren((child) => top = child);
          if (top.component is ErrorComponent) {
            // What stands for the tree that failed takes no other in place.
            host.show(fuzz.tree());
            continue;
          }
          if (fuzz.attempt(() => top.update(fuzz.tree()))) loose = true;
          for (final element in fuzz.made) {
            if (element is SurfaceElement && element.mounted) {
              element.screen.owner.markAllChildrenDirty();
            }
          }
          if (fuzz.chance(10)) {
            if (fuzz.attempt(owner.finalizeTree)) loose = true;
            fuzz.takeReports(owner);
          }
        default:
          host.show(fuzz.tree());
      }
    }
    // Two reconciles may take an object away and bring it back.
    if (outside > 0) loose = true;
    if (fuzz.chance(40)) frame(reason, binding.pump);
    settle(reason);
    check(reason);
    if (fuzz.chance(50)) {
      fuzz.mayFail = fuzz.mayMark = false;
      for (final state in List.of(fuzz.states)) {
        state.failing = state.failOnDispose = false;
        if (!state.context.mounted || !fuzz.chance(70)) continue;
        try {
          state.again();
        } on StateError {
          // Its element is inactive.
        }
      }
      loose = true;
      settle('$reason, repair');
      check('$reason, repair');
    }
  }
  fuzz.mayFail = fuzz.mayMark = false;
  for (final state in fuzz.states) {
    state.failOnDispose = false;
  }
  binding.dispose();
  fuzz.takeReports(owner);
  for (final element in fuzz.made) {
    if (element.shape.owner != null || element.shape.parent != null) {
      fail('seed $seed: attached after dispose');
    }
  }
}

Element? _parentIn(List<Element> elements, Element child) {
  for (final element in elements) {
    var found = false;
    element.visitChildren((c) => found |= identical(c, child));
    if (found) return element;
  }
  return null;
}

Fuzz run(int seed, {int steps = 10}) {
  final fuzz = Fuzz(seed);
  runZoned(
    () => _run(fuzz, seed, steps: steps),
    zoneSpecification: ZoneSpecification(
      scheduleMicrotask: (self, parent, zone, work) =>
          fuzz.microtasks.add(work),
      handleUncaughtError: (self, parent, zone, error, stackTrace) =>
          fuzz.uncaught = (error, stackTrace),
    ),
  );
  return fuzz;
}

void main() {
  const seeds = int.fromEnvironment('seeds', defaultValue: 500);
  const from = int.fromEnvironment('from');

  test('random changes to objects in and out of a tree, with several '
      'reconciles between frames, are all painted in the next frame, also '
      'when a build fails in it, and a frame that reported schedules at most '
      'one, and a follow-up that reported none', () {
    var threw = 0;
    var good = 0;
    var away = 0;
    var failedBuilds = 0;
    var steps = 0;
    var disposals = 0;
    var followUps = 0;
    final failures = <String>[];
    for (var seed = from; seed < from + seeds; seed++) {
      try {
        final fuzz = run(seed);
        threw += fuzz.threw;
        good += fuzz.good;
        away += fuzz.awayMarks;
        failedBuilds += fuzz.failedBuilds;
        steps += fuzz.reportedSteps;
        disposals += fuzz.reportedDisposals;
        followUps += fuzz.followUps;
      } catch (error, stackTrace) {
        failures.add('seed $seed: $error\n$stackTrace');
      }
    }
    expect(
      failures,
      isEmpty,
      reason: '${failures.length} failed; ${failures.firstOrNull}',
    );
    expect(threw, greaterThan(seeds ~/ 2));
    expect(good, greaterThan(seeds));
    expect(away, greaterThan(seeds ~/ 10));
    expect(failedBuilds, greaterThan(seeds ~/ 10));
    expect(steps, greaterThan(seeds ~/ 10));
    expect(disposals, greaterThan(seeds ~/ 10));
    expect(followUps, greaterThan(0));
  }, timeout: const Timeout(Duration(minutes: 10)));

  group('a renderer that paints object by object', () {
    test('is told of an object that changed just before it left, when that '
        'object comes back', () {
      final painter = ObjectPainter();
      late BoxElement moving;
      final box = Box('old', key: GlobalKey(), onCreate: (e) => moving = e);
      Component tree({Component? inside, Component? outside}) => Group([
        ObjectSurface('root', painter, children: [?inside]),
        Group([?outside]),
      ]);
      final (binding, host) = mount(tree(inside: box));
      addTearDown(binding.dispose);
      expect(painter.documents.last, contains('old'));

      moving.shape.label = 'new';
      host.show(tree(outside: box));
      binding.pump();
      host.show(tree(inside: box));
      binding.pump();
      expect(moving.shape.owner, same(painter));
      expect(painter.documents.last, contains('new()'));
    });

    test('is told of the root when it mounts', () {
      final painter = ObjectPainter();
      final (binding, _) = mount(ObjectSurface('root', painter));
      addTearDown(binding.dispose);
      expect(painter.documents, ['root()']);
    });
  });

  test('an object that outlives its root and changes in no tree is painted by '
      'a root that mounts later', () {
    late BoxElement moving;
    final roots = <SurfaceElement>[];
    final box = Box('old', key: GlobalKey(), onCreate: (e) => moving = e);
    Surface root(List<Component> children) => Surface(
      'root',
      key: GlobalKey(),
      onCreate: (e) => roots.add(e as SurfaceElement),
      children: children,
    );
    final (binding, host) = mount(
      Group([
        root([box]),
      ]),
    );
    addTearDown(binding.dispose);

    host.show(Group([box]));
    binding.pump();
    expect(roots.single.mounted, isFalse);
    expect(moving.shape.owner, isNull);
    moving.shape.label = 'new';
    host.show(Group([root(const []), box]));
    binding.pump();
    host.show(
      Group([
        root([box]),
      ]),
    );
    binding.pump();
    expect(roots.last.screen.paints.last, contains('new'));
    expect(roots.last.screen.untold, isEmpty);
  });

  test('a child that changed while it and its parent were in no tree is told '
      'when both come back, and the parent is not', () {
    late BoxElement child;
    late BoxElement parent;
    late SurfaceElement root;
    final box = Box(
      'parent',
      key: GlobalKey(),
      onCreate: (e) => parent = e,
      children: [Box('old', onCreate: (e) => child = e)],
    );
    Component tree({Component? inside, Component? outside}) => Group([
      Surface(
        'root',
        onCreate: (e) => root = e as SurfaceElement,
        children: [?inside],
      ),
      Group([?outside]),
    ]);
    final (binding, host) = mount(tree(inside: box));
    addTearDown(binding.dispose);
    host.show(tree(outside: box));
    binding.pump();
    child.shape.label = 'new';
    host.show(tree(inside: box));
    final told = <RenderObject>[];
    root.screen.owner.onTold = told.add;
    binding.pump();
    expect(told, contains(child.shape));
    expect(told, isNot(contains(parent.shape)));
    expect(root.screen.paints.last, contains('new'));
  });

  test('taking the tree down leaves no frame over', () async {
    final owner = CountingOwner();
    final binding = TreeBinding(owner: owner)
      ..attachRoot(const Surface('root', children: [Box('a')]));
    addTearDown(binding.dispose);
    binding.detachRoot();
    final flushes = owner.flushes;
    await Future<void>.delayed(Duration.zero);
    expect(owner.flushes, flushes);
  });
}
