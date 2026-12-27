// Drives a renderer through moves, nested roots, failing builds with their
// repair, and updates made outside a frame, and compares the render tree with
// the element tree after each frame, one with a failed build included.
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

/// A one-shot or lasting order to throw, and what the test keeps of it.
class Trap {
  bool armed = false;

  /// Throws when armed. With [once] the trap is disarmed by it.
  void spring(String what, {bool once = false}) {
    if (!armed) return;
    if (once) armed = false;
    throw Planned(what);
  }
}

// --- The renderer ---

class Shape extends RenderObject {
  Shape(this._label, this.kind, this.childrenTrap);

  static int _next = 0;
  final int id = _next++;

  final int kind;
  final Trap? childrenTrap;

  String _label;
  String get label => _label;
  set label(String value) {
    if (value == _label) return;
    _label = value;
    markNeedsPaint();
  }

  @override
  bool acceptsChild(RenderObject child) => child is Shape && child.kind == kind;

  @override
  void childrenChanged() => childrenTrap?.spring('childrenChanged', once: true);

  /// This object and what is beneath it, each with its identity.
  String describe() =>
      '$id:$label(${children.map((c) => (c as Shape).describe()).join(' ')})';
}

class SurfaceLog {
  final List<String> paints = [];
  RenderOwner? owner;
}

/// A shape with children.
class Box extends RenderComponent {
  const Box(
    this.label, {
    this.children = const [],
    this.kind = 0,
    this.updateTrap,
    this.childrenTrap,
    this.deactivateTrap,
    this.labelWhenDropped,
    this.onCreate,
    super.key,
  });

  final String label;
  final List<Component> children;
  final int kind;
  final Trap? updateTrap;
  final Trap? childrenTrap;
  final Trap? deactivateTrap;
  final String? labelWhenDropped;
  final void Function(BoxElement element, Shape shape)? onCreate;

  Box withChildren(String label, List<Component> children) => Box(
    label,
    children: children,
    kind: kind,
    updateTrap: updateTrap,
    childrenTrap: childrenTrap,
    onCreate: onCreate,
    key: key,
  );

  @override
  RenderElement createElement() => BoxElement(this);

  @override
  Shape createRenderObject(BuildContext context) =>
      Shape(label, kind, childrenTrap);

  @override
  void updateRenderObject(BuildContext context, Shape object) {
    updateTrap?.spring('updateRenderObject', once: true);
    object.label = label;
  }
}

/// The root of a render tree.
class Surface extends Box {
  const Surface(
    super.label,
    this.log, {
    super.children,
    super.kind,
    super.onCreate,
    super.key,
  });

  final SurfaceLog log;

  @override
  Surface withChildren(String label, List<Component> children) => Surface(
    label,
    log,
    children: children,
    kind: kind,
    onCreate: onCreate,
    key: key,
  );

  @override
  RenderElement createElement() => Root(this);
}

/// A box and a root of another renderer: types of their own, so that an
/// update never gives an object of one renderer the component of the other.
class OtherBox extends Box {
  const OtherBox(
    super.label, {
    super.children,
    super.updateTrap,
    super.childrenTrap,
    super.onCreate,
    super.key,
  }) : super(kind: 1);

  @override
  Box withChildren(String label, List<Component> children) => OtherBox(
    label,
    children: children,
    updateTrap: updateTrap,
    childrenTrap: childrenTrap,
    onCreate: onCreate,
    key: key,
  );
}

class OtherSurface extends Surface {
  const OtherSurface(
    super.label,
    super.log, {
    super.children,
    super.onCreate,
    super.key,
  }) : super(kind: 1);

  @override
  Surface withChildren(String label, List<Component> children) => OtherSurface(
    label,
    log,
    children: children,
    onCreate: onCreate,
    key: key,
  );
}

class BoxElement extends RenderElement {
  BoxElement(Box super.component);

  List<Element> _children = const [];

  Box get box => component as Box;
  Shape get shape => renderObject as Shape;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    box.onCreate?.call(this, shape);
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
    box.deactivateTrap?.spring('deactivate', once: true);
    super.deactivate();
    final label = box.labelWhenDropped;
    if (label != null) shape.label = label;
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

class Root extends BoxElement {
  Root(Surface super.component);

  /// The log it mounted with. A later component may carry another.
  late final SurfaceLog log = (component as Surface).log;

  late final RenderOwner renderOwner;

  /// What this root painted. A failed build may mount one component twice,
  /// so its log may serve two roots.
  final List<String> paints = [];

  @override
  RenderOwner createRenderOwner() {
    final log = this.log;
    return renderOwner = log.owner = PaintingRenderOwner((root) {
      final shown = (root as Shape).describe();
      paints.add(shown);
      log.paints.add(shown);
    });
  }
}

// --- Components that show nothing themselves ---

class Group extends MultiChildComponent {
  const Group(List<Component> children, {super.key})
    : super(children: children);
}

class Pass extends StatelessComponent {
  const Pass(this.child, {super.key});
  final Component child;
  @override
  Component build(BuildContext context) => child;
}

/// Shows its children in a group, in reverse when its state was turned. Its
/// build throws while its trap is armed.
class Turner extends StatefulComponent {
  const Turner(this.children, this.trap, this.states, {super.key});
  final List<Component> children;
  final Trap trap;
  final Set<TurnerState> states;
  @override
  State<Turner> createState() => TurnerState();
}

class TurnerState extends State<Turner> {
  bool _reversed = false;

  void turn() => setState(() => _reversed = !_reversed);
  void again() => setState(() {});

  @override
  void initState() => component.states.add(this);

  @override
  void dispose() => component.states.remove(this);

  @override
  Component build(BuildContext context) {
    component.trap.spring('build');
    return Group(
      _reversed ? component.children.reversed.toList() : component.children,
    );
  }
}

/// Throws from `initState`, so no element between it and the one above holds
/// the error.
class InitBomb extends StatefulComponent {
  const InitBomb();
  @override
  State<InitBomb> createState() => InitBombState();
}

class InitBombState extends State<InitBomb> {
  @override
  void initState() => throw Planned('initState');

  @override
  Component build(BuildContext context) => const Group([]);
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
  @override
  Component build(BuildContext context) => _shown ?? component.initial;
}

(TreeBinding, HostState) mount(Component initial, {BuildOwner? owner}) {
  final binding = TreeBinding(owner: owner);
  late HostState host;
  binding.attachRoot(Host(initial, (state) => host = state));
  addTearDown(binding.dispose);
  return (binding, host);
}

// --- The comparison ---

/// Every element beneath [root], [root] included, parents first.
List<Element> elementsFrom(Element root) {
  final out = <Element>[];
  void visit(Element element) {
    out.add(element);
    element.visitChildren(visit);
  }

  visit(root);
  return out;
}

/// Compares each render object in [made] with the element tree of [binding].
void expectAgreement(
  TreeBinding binding,
  Map<BoxElement, Shape> made,
  String reason,
) {
  final beneath = Map<BoxElement, List<Shape>>.identity();
  final seen = Set<Element>.identity();
  void visit(Element element, BoxElement? above) {
    expect(element.active, isTrue, reason: '$reason: inactive in the tree');
    if (element is! BoxElement) {
      element.visitChildren((child) => visit(child, above));
      return;
    }
    seen.add(element);
    beneath[element] = [];
    final shape = element.shape;
    final isRoot = element is Root;
    final parent = isRoot ? null : above?.shape;
    expect(shape.parent, same(parent), reason: '$reason: parent');
    expect(shape.depth, parent == null ? 0 : parent.depth + 1, reason: reason);
    expect(
      shape.owner,
      same(isRoot ? element.renderOwner : parent?.owner),
      reason: '$reason: owner',
    );
    if (!isRoot && above != null) beneath[above]!.add(shape);
    element.visitChildren((child) => visit(child, element));
  }

  visit(binding.rootElement!, null);
  beneath.forEach((element, children) {
    if (element.shape.owner == null) return;
    expect(element.shape.children, children, reason: '$reason: children');
  });
  made.forEach((element, shape) {
    if (seen.contains(element)) return;

    expect(shape.parent, isNull, reason: '$reason: parent of one that left');
    expect(shape.owner, isNull, reason: '$reason: owner of one that left');
  });
}

// --- Random trees ---

class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;
  final Map<BoxElement, Shape> made = Map.identity();
  final Set<TurnerState> states = Set.identity();
  final List<Trap> traps = [];

  // A key belongs to one type of component for good, and so does a trap.
  final List<GlobalKey> keys = List.generate(12, (_) => GlobalKey());
  final Map<Key, SurfaceLog> keyedLogs = {};
  final Map<Root, int> checked = Map.identity();
  int _labels = 0;
  bool mayFail = false;

  bool chance(int percent) => random.nextInt(100) < percent;

  Trap trap(int percent) {
    final trap = Trap()..armed = mayFail && chance(percent);
    traps.add(trap);
    return trap;
  }

  /// A list of components that uses each key in [free] at most once.
  List<Component> children(List<GlobalKey> free, int depth, int kind) => [
    for (var i = random.nextInt(4); i > 0; i--) one(free, depth, kind),
  ];

  Component one(List<GlobalKey> free, int depth, int kind) {
    GlobalKey? key;
    if (free.isNotEmpty && chance(55)) {
      key = free[random.nextInt(free.length)];
      // Everything keyed holds boxes of the first renderer, except a root.
      final fits = kind == 0 || keys.indexOf(key) % 6 == 3;
      if (fits || (mayFail && chance(10))) {
        free.remove(key);
      } else {
        key = null;
      }
    }
    final type = key != null ? keys.indexOf(key) % 6 : random.nextInt(6);
    List<Component> inner(int kind) =>
        depth == 0 ? const [] : children(free, depth - 1, kind);
    switch (type) {
      case 0:
        return Group(inner(kind), key: key);
      case 1:
        return Turner(inner(kind), trap(20), states, key: key);
      case 2:
        // A chain of elements that show nothing.
        Component chain = Group(inner(kind));
        for (var i = random.nextInt(4); i > 0; i--) {
          chain = Pass(chain);
        }
        return Pass(chain, key: key);
      case 3:
        final label = 'r${_labels++}';
        if (key == null && chance(20)) {
          return OtherSurface(
            label,
            SurfaceLog(),
            onCreate: _created,
            children: inner(1),
          );
        }
        return Surface(
          label,
          key == null
              ? SurfaceLog()
              : keyedLogs.putIfAbsent(key, SurfaceLog.new),
          onCreate: _created,
          key: key,
          children: inner(0),
        );
      default:
        final label = chance(50) ? 'same' : 'b${_labels++}';
        final wrong = key == null && mayFail && chance(2);
        final own = key != null ? 0 : (wrong ? 1 - kind : kind);
        return (own == 0 ? Box.new : OtherBox.new)(
          label,
          updateTrap: trap(8),
          childrenTrap: trap(8),
          onCreate: _created,
          key: key,
          children: inner(own),
        );
    }
  }

  void _created(BoxElement element, Shape shape) => made[element] = shape;

  Component tree() => Group(
    children(List.of(keys), 4, 0) +
        [
          Surface(
            'main',
            keyedLogs.putIfAbsent(const ValueKey('main'), SurfaceLog.new),
            onCreate: _created,
            key: const ValueKey('main'),
            children: const [],
          ),
        ],
  );

  /// The global keys used in [component].
  Set<GlobalKey> keysIn(Component component) {
    final key = component.key;
    return {
      if (key is GlobalKey) key,
      for (final child in switch (component) {
        Group(:final children) => children,
        Turner(:final children) => children,
        Box(:final children) => children,
        Pass(:final child) => [child],
        _ => const <Component>[],
      })
        ...keysIn(child),
    };
  }
}

/// Whether [error] is one that this test provokes in a build: a trap that
/// springs, or a render object under one of another kind.
bool isOfBuild(Object error) => switch (error) {
  Planned(:final what) => what != 'childrenChanged',
  StateError(:final message) => message.contains('cannot stand beneath'),
  _ => false,
};

/// Returns how many frames and updates met an error, how many frames did not,
/// and in how many frames a build failed.
(int, int, int) run(int seed, {int steps = 14}) {
  final fuzz = Fuzz(seed);
  final owner = RecordingBuildOwner();
  final (binding, host) = mount(fuzz.tree(), owner: owner);
  var threw = 0;
  var good = 0;
  var failedBuilds = 0;
  var unsettled = false;

  void check(String reason) {
    expectAgreement(binding, fuzz.made, reason);
    for (final element in elementsFrom(binding.rootElement!)) {
      if (element is! Root) continue;
      final paints = element.paints;
      expect(paints, isNotEmpty, reason: '$reason: never painted');
      expect(paints.last, element.shape.describe(), reason: '$reason: paint');
      // After an update outside a frame, and after a failed one, a label may
      // change and change back before it is painted.
      for (var i = fuzz.checked[element] ?? 1; i < paints.length; i++) {
        if (unsettled) break;
        expect(
          paints[i],
          isNot(paints[i - 1]),
          reason: '$reason: painted without a change',
        );
      }
      fuzz.checked[element] = paints.length;
    }
  }

  // Runs one frame, compares the trees, and returns whether every build in it
  // was good.
  bool frame(String reason) {
    binding.pump();
    // Failed builds, and the one trap that springs in the render step.
    var built = true;
    final reports = owner.takeErrors();
    for (final report in reports) {
      if (isOfBuild(report.exception)) {
        built = false;
        continue;
      }
      expect(
        report.exception,
        isA<Planned>().having((e) => e.what, 'what', 'childrenChanged'),
        reason: reason,
      );
    }
    final failed = reports.isNotEmpty;
    if (failed) {
      threw++;
      unsettled = true;
    } else {
      good++;
    }
    if (!built) failedBuilds++;
    check(reason);
    unsettled = failed;
    return built;
  }

  // Asks for frames until one has a good build.
  void settle(String reason) {
    for (var i = 0; !frame('$reason, again $i'); i++) {
      if (i > 20) fail('$reason: no build is good');
    }
  }

  check('seed $seed, mount');
  for (var step = 0; step < steps; step++) {
    final reason = 'seed $seed, step $step';
    fuzz.mayFail = fuzz.chance(40);
    for (final state in List.of(fuzz.states)) {
      if (state.context.mounted && fuzz.chance(25)) {
        try {
          state.turn();
        } on StateError {
          // Its element is inactive.
        }
      }
    }
    switch (fuzz.random.nextInt(4)) {
      case 0:
        break;
      case 1:
        unsettled = true;
        // An update of a render element outside a frame, with what is
        // beneath it now.
        final boxes = elementsFrom(
          binding.rootElement!,
        ).whereType<BoxElement>().toList();
        if (boxes.isEmpty) {
          // A stand-in is all there is.
          host.show(fuzz.tree());
          break;
        }
        final element = boxes[fuzz.random.nextInt(boxes.length)];
        final free = fuzz.keysIn(element.box)..remove(element.box.key);
        try {
          element.update(
            element.box.withChildren(
              'u$step',
              fuzz.children(free.toList(), 3, element.shape.kind),
            ),
          );
        } on Planned {
          threw++;
        } on StateError catch (error) {
          if (!error.message.contains('cannot stand beneath')) rethrow;
          threw++;
        }
      default:
        host.show(fuzz.tree());
    }
    // Half of the stand-ins of failed builds are left for the repair or the
    // next step to meet right after that frame.
    var settled = frame(reason);
    if (!settled && fuzz.chance(50)) {
      settle(reason);
      settled = true;
    }
    // The repair: what failed builds again, in place or from a new tree.
    if (fuzz.chance(50)) {
      for (final trap in fuzz.traps) {
        trap.armed = false;
      }
      for (final state in List.of(fuzz.states)) {
        if (!state.context.mounted || !fuzz.chance(60)) continue;
        try {
          state.again();
        } on StateError {
          // Its element is inactive.
        }
      }
      settled = frame('$reason, repair');
      if (settled) settled = frame('$reason, idle');
    }
    if (!settled && step == steps - 1) settle(reason);
  }
  binding.dispose();
  return (threw, good, failedBuilds);
}

void main() {
  test('random moves, nested roots, failing builds, repairs and updates '
      'outside a frame keep the trees in agreement and painted after every '
      'frame, one with a failed build included', () {
    var threw = 0;
    var good = 0;
    var failedBuilds = 0;
    for (var seed = 0; seed < 1000; seed++) {
      final (t, g, f) = run(seed);
      threw += t;
      good += g;
      failedBuilds += f;
    }
    expect(threw, greaterThan(100));
    expect(good, greaterThan(100));
    expect(failedBuilds, greaterThan(100));
  });

  test('an object whose deactivate threw leaves its render tree when its '
      'element is taken back outside every render tree', () {
    final key = GlobalKey();
    final log = SurfaceLog();
    final trap = Trap();
    final made = <BoxElement, Shape>{};
    late Shape moving;
    final box = Box(
      'x',
      key: key,
      deactivateTrap: trap,
      onCreate: (element, shape) {
        made[element] = shape;
        moving = shape;
      },
      children: const [Box('y')],
    );
    Component tree({Component? inside, Component? outside}) => Group([
      Surface('root', log, children: [?inside]),
      Group([?outside]),
    ]);

    final (binding, _) = mount(tree(inside: box));
    late Element top;
    binding.rootElement!.visitChildren((child) => top = child);
    // No element holds the error of a direct update, so the element of the
    // box waits for a place until the frame ends.
    trap.armed = true;
    expect(() => top.update(tree(outside: box)), throwsA(isA<Planned>()));
    top.update(tree(outside: box));
    binding.pump();

    final paints = log.paints.length;
    moving.markNeedsPaint();
    binding.pump();
    expect(log.paints, hasLength(paints));
    expectAgreement(binding, made, 'after the second frame');
  });

  test('a change made to an object under another root is painted when an '
      'update that failed is repaired and the object is back where it was', () {
    final boxKey = GlobalKey();
    final rootKey = GlobalKey();
    final log = SurfaceLog();
    Box box(String label) => Box(label, key: boxKey);
    Surface root(Component child) =>
        Surface('root', log, key: rootKey, children: [child]);

    Component tree(List<Component> first, List<Component> second) =>
        Group([Group(first), Group(second)]);

    final (binding, _) = mount(tree([root(box('old'))], []));
    late Element top;
    binding.rootElement!.visitChildren((child) => top = child);
    expect(log.paints.last, contains('old'));

    // The root is dropped, its object goes to another root and changes there,
    // and the update fails with nothing above that holds the error.
    expect(
      () => top.update(
        tree([], [
          Surface('other', SurfaceLog(), children: [box('new')]),
          const InitBomb(),
        ]),
      ),
      throwsA(isA<Planned>()),
    );

    // The next update takes both back, before either has unmounted.
    top.update(tree([root(box('new'))], []));
    binding.pump();
    final shown = (log.owner!.root! as Shape).describe();
    expect(shown, contains('new'));
    expect(log.paints.last, shown);
  });

  test('a change made between two updates outside a frame that move an object '
      'out of its tree and back is painted', () {
    final key = GlobalKey();
    final log = SurfaceLog();
    Component tree({Component? inside, Component? outside}) => Group([
      Group([?outside]),
      Surface('root', log, children: [?inside]),
    ]);
    final (binding, _) = mount(tree(inside: Box('old', key: key)));
    final group = binding.rootElement!;
    late Element top;
    group.visitChildren((child) => top = child);

    top.update(tree(outside: Box('new', key: key)));
    top.update(tree(inside: Box('new', key: key)));
    log.owner!.markAllChildrenDirty();
    binding.pump();
    final shown = (log.owner!.root! as Shape).describe();
    expect(shown, contains('new'));
    expect(log.paints.last, shown);
  });

  test('a change made to an object while a move has it out of its tree is '
      'painted', () {
    final key = GlobalKey();
    final log = SurfaceLog();
    final box = Box('x', key: key, labelWhenDropped: 'moved');
    Component tree(List<Component> a, List<Component> b) =>
        Surface('root', log, children: [Group(a), Group(b)]);

    final (binding, host) = mount(tree([box], []));
    host.show(tree([], [box]));
    binding.pump();
    expect(log.paints.last, (log.owner!.root! as Shape).describe());
  });

  test('an update of a render element outside a frame that only reorders is '
      'painted by the frame that was asked for', () async {
    final log = SurfaceLog();
    BoxElement? element;
    Surface tree(List<String> labels) => Surface(
      'root',
      log,
      onCreate: (created, _) => element = created,
      children: [
        Group([for (final label in labels) Box(label, key: ValueKey(label))]),
      ],
    );
    final (binding, _) = mount(tree(['a', 'b']));
    element!.update(tree(['b', 'a']));
    binding.scheduleFrame();
    await Future<void>.delayed(Duration.zero);
    expect(log.paints, hasLength(2));
    expect(log.paints.last, matches(RegExp(r'b\(\).*a\(\)')));
  });
}
