// What a frame shows in which a build failed, and which frame follows it.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:genesis_tree/src/data_renderer.dart' show DocumentOwner;
import 'package:test/test.dart';

import 'src/document_scene.dart' show Group, describeRendered;
import 'src/fixtures.dart' show Host, HostState, elementsWhere;
import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

class _CountingBuildOwner extends RecordingBuildOwner {
  int flushes = 0;

  @override
  List<Element> flush() {
    flushes++;
    return super.flush();
  }
}

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe);
  final Component Function() describe;
  @override
  Component build(BuildContext context) => describe();
}

/// Throws when it mounts, while [fails] says so.
class _FailsAtMount extends StatefulComponent {
  const _FailsAtMount(this.fails, this.child);
  final bool Function() fails;
  final Component child;
  @override
  State<_FailsAtMount> createState() => _FailsAtMountState();
}

class _FailsAtMountState extends State<_FailsAtMount> {
  @override
  void initState() {
    if (component.fails()) throw StateError('mount');
  }

  @override
  Component build(BuildContext context) => component.child;
}

/// Declares what [order] returns at each of its rebuilds.
class _Changing extends MultiChildComponent {
  const _Changing(this.order);
  final List<Component> Function() order;
  @override
  List<Component> get children => order();
}

class _Shape extends RenderObject {}

/// The root of a render tree that counts how often it was told to make every
/// children list again.
class _Surface extends RenderComponent {
  const _Surface({required this.owner, required this.child});
  final _SurfaceOwner owner;
  final Component child;
  @override
  RenderElement createElement() => _SurfaceElement(this);
  @override
  RenderObject createRenderObject(BuildContext context) => _Shape();
}

class _SurfaceOwner extends PaintingRenderOwner {
  _SurfaceOwner(super.onPaint);
  int remade = 0;
  @override
  void markAllChildrenDirty() {
    remade++;
    super.markAllChildrenDirty();
  }
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);
  Element? _child;
  _Surface get _surface => component as _Surface;
  @override
  RenderOwner createRenderOwner() => _surface.owner;
  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _child = updateChild(_child, _surface.child, 0);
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

/// The pattern of what [describeRendered] says of the [number]th stand-in of a
/// document, for a [part] whose build threw `StateError(message)`.
String _errorNode(int number, String message, String part) =>
    '"error-$number"{"message"="Bad state: $message",'
    '"context"="building $part#\\d+"}';

void main() {
  late _CountingBuildOwner owner;
  late TreeBinding binding;

  setUp(() {
    owner = _CountingBuildOwner();
    binding = TreeBinding(owner: owner);
  });
  tearDown(() {
    binding.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });

  List<Element> partsOf(Element root) =>
      elementsWhere(root, (e) => e.component is _Part);

  /// Every render object that an element at or beneath [element] made.
  List<Element> renderElementsBeneath(Element element) =>
      elementsWhere(element, (e) => e is RenderElement);

  test('a part whose build throws on each rebuild costs the other part no '
      'frame, and keeps no render object of a failed build', () {
    var value = 0;
    var fails = false;
    final shown = <String>[];
    final failing = <String>[];
    final painter = RecordingPainter(
      (context) => shown.add(describeRendered(context.root)),
    );
    final other = RecordingPainter(
      (context) => failing.add(describeRendered(context.root)),
    );
    binding.attachRoot(
      Group([
        _Part(
          () => fails
              ? throw StateError('build')
              : Document(painter: other, child: Field('failing', value)),
        ),
        _Part(() => Document(painter: painter, child: Field('good', value))),
      ]),
    );
    expect(shown, ['"good"=0']);
    expect(failing, ['"failing"=0']);
    final [broken, good] = partsOf(binding.rootElement!);
    final sizeAtFirst = <int>{};

    fails = true;
    for (value = 1; value <= 1000; value++) {
      broken.markNeedsRebuild();
      good.markNeedsRebuild();
      binding.pump();
      expect(shown.last, '"good"=$value');
      expect(owner.takeErrors(), hasLength(1));
      sizeAtFirst.add(elementsWhere(binding.rootElement!, (_) => true).length);
      expect(renderElementsBeneath(broken), isEmpty);
    }
    expect(shown, hasLength(1001));
    expect(failing, hasLength(1));
    expect(sizeAtFirst, hasLength(1));

    fails = false;
    value = 7;
    broken.markNeedsRebuild();
    binding.pump();
    expect(failing.last, '"failing"=7');
  });

  test('a document with a child that fails is painted in each frame, and '
      'records nothing for the next', () {
    var round = 0;
    late DocumentOwner documentOwner;
    late DataPaintingContext last;
    final painter = RecordingPainter((context) {
      last = context;
      documentOwner = context.root!.owner! as DocumentOwner;
    });
    binding.attachRoot(
      _Part(
        () => Document(
          painter: painter,
          child: Node(
            'root',
            children: [
              // Mounted before the build beside it throws.
              Node(
                'fresh',
                key: ValueKey<int>(round),
                children: [Field('round', round)],
              ),
              _Part(() => throw StateError('build')),
            ],
          ),
        ),
      ),
    );
    expect(owner.takeErrors(), hasLength(1));
    final part = partsOf(binding.rootElement!).first;
    for (round = 1; round <= 1000; round++) {
      part.markNeedsRebuild();
      binding.pump();
      expect(owner.takeErrors(), hasLength(1));
      // The mount made the first stand-in.
      expect(
        describeRendered(last.root),
        matches(
          '^"root"{"fresh"{"round"=$round},'
          '${_errorNode(round + 1, 'build', '_Part')}}\$',
        ),
      );
      expect(documentOwner.debugRecordedCount, 0);
    }
  });

  group('a multi-child element whose reconcile throws from the dirty '
      'queue', () {
    late List<Component> children;
    late Element changing;

    test('stays with the children it reached, and a reorder it finished is '
        'shown', () {
      final paints = <String>[];
      final painter = RecordingPainter(
        (context) => paints.add(describeRendered(context.root)),
      );
      Component group(List<String> names) =>
          Group([for (final n in names) Field(n, 1, key: ValueKey<String>(n))]);
      children = [
        group(['a', 'b']),
        const Field('last', 1),
      ];
      binding.attachRoot(
        Document(
          painter: painter,
          child: Node('root', children: [_Changing(() => children)]),
        ),
      );
      expect(paints, ['"root"{"a"=1,"b"=1,"last"=1}']);
      changing = elementsWhere(
        binding.rootElement!,
        (e) => e.component is _Changing,
      ).single;
      final reached = elementsWhere(
        changing,
        (e) => e.component is Group,
      ).single;

      children = [
        group(['b', 'a']),
        _FailsAtMount(() => true, const Field('new', 1)),
        const Field('last', 2),
      ];
      changing.markNeedsRebuild();
      binding.pump();

      final report = owner.takeErrors().single;
      expect(report.context, 'while rebuilding dirty elements');
      expect(changing.active, isTrue);
      expect(reached.active, isTrue);
      expect(elementsWhere(changing, (e) => e == reached), hasLength(1));
      expect(paints.last, startsWith('"root"{"b"=1,"a"=1'));
    });

    test('is among those that flush returns, and the frame makes every list '
        'again', () {
      final surface = _SurfaceOwner((_) {});
      children = [const Group([])];
      binding.attachRoot(
        _Surface(owner: surface, child: _Changing(() => children)),
      );
      changing = elementsWhere(
        binding.rootElement!,
        (e) => e.component is _Changing,
      ).single;
      changing.markNeedsRebuild();
      binding.pump();
      expect(surface.remade, 0);

      children = [_FailsAtMount(() => true, const Group([]))];
      changing.markNeedsRebuild();
      binding.pump();
      expect(owner.takeErrors(), hasLength(1));
      expect(surface.remade, 1);

      binding.pump();
      expect(surface.remade, 1);

      changing.markNeedsRebuild();
      expect(owner.flush(), [changing]);
      expect(owner.takeErrors(), hasLength(1));
    });
  });

  test('a frame makes every list again after finalizeTree gave a robbed parent '
      'its render child back', () {
    final surface = _SurfaceOwner((_) {});
    final key = GlobalKey();
    final shown = <String>[];
    final painter = RecordingPainter(
      (context) => shown.add(describeRendered(context.root)),
    );
    Component moved() => Field('moved', 1, key: key);
    binding.attachRoot(
      Group([
        _Surface(owner: surface, child: const Group([])),
        Document(
          painter: painter,
          child: Node(
            'root',
            children: [Host(moved(), (_) {}), Host(const Group([]), (_) {})],
          ),
        ),
      ]),
    );
    expect(shown, ['"root"{"moved"=1}']);
    final [robbed, taker] = elementsWhere(
      binding.rootElement!,
      (e) => e.component is Host,
    );
    final child = elementsWhere(robbed, (e) => e.key == key).single;
    binding.pump();
    expect(surface.remade, 0);

    // Outside a flush: the taker takes the child, fails and is dropped.
    taker.update(
      Host(
        Group([moved(), _FailsAtMount(() => true, const Group([]))]),
        (_) {},
      ),
    );
    expect(elementsWhere(robbed, (e) => e.key == key), isEmpty);
    owner.finalizeTree();
    expect(elementsWhere(robbed, (e) => e.key == key), [same(child)]);
    expect(surface.remade, 0);

    binding.pump();
    expect(owner.takeErrors(), hasLength(1));
    expect(surface.remade, 1);
    expect(
      shown.last,
      matches('^"root"{"moved"=1,${_errorNode(1, 'mount', 'Host')}}\$'),
    );

    binding.pump();
    expect(surface.remade, 1);
  });

  group('the frame in which a build fails', () {
    late HostState failing;
    late HostState marked;
    late void Function() beforeThrow;
    late int paints;

    setUp(() async {
      beforeThrow = () {};
      paints = 0;
      final painter = RecordingPainter((_) => paints++);
      late HostState shown;
      binding.attachRoot(
        Group([
          Host(const Group([]), (state) => failing = state),
          Host(const Group([]), (state) => marked = state),
          Host(
            Document(painter: painter, child: const Field('value', 0)),
            (state) => shown = state,
          ),
        ]),
      );
      await pumpEventQueue();
      expect(paints, 1);
      // Each frame that a test starts has something to paint.
      shown.show(Document(painter: painter, child: const Field('value', 1)));
      failing.show(
        _Part(() {
          beforeThrow();
          throw StateError('build');
        }),
      );
      owner.flushes = 0;
    });

    test('renders and paints, and schedules no other', () async {
      await pumpEventQueue();
      expect(paints, 2);
      expect(owner.takeErrors(), hasLength(1));
      expect(owner.flushes, 1);
      expect(owner.needsFlush, isFalse);
    });

    test('schedules one follow-up for what was marked during it', () async {
      beforeThrow = () => binding.deferMark(() => marked.show(const Group([])));
      await pumpEventQueue();
      expect(paints, 2);
      expect(owner.takeErrors(), hasLength(1));
      expect(owner.flushes, 2);
      expect(owner.needsFlush, isFalse);
    });

    test('schedules none after a follow-up that reports too', () async {
      var faulty = true;
      Component fault() => _Part(() {
        if (!faulty) return const Group([]);
        binding.deferMark(() => marked.show(fault()));
        throw StateError('again');
      });
      beforeThrow = () => binding.deferMark(() => marked.show(fault()));
      await pumpEventQueue();
      expect(owner.takeErrors(), hasLength(2));
      expect(owner.flushes, 2);
      // What the follow-up marked waits for a frame from outside.
      expect(owner.needsFlush, isTrue);

      faulty = false;
      binding.scheduleFrame();
      await pumpEventQueue();
      expect(owner.flushes, 3);
      expect(owner.needsFlush, isFalse);
    });
  });
}
