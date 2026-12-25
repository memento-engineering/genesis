/// The locality suite against the real live loop: stream event -> dirty set
/// -> a frame of the TreeBinding in a microtask -> build -> flow relayout ->
/// repaint exactly the dirty regions' rects -> double-buffered diff ->
/// minimal ANSI.
///
/// The regions of the render tree paint themselves, and the FrameRecord
/// carries the verbatim return of the build step.
library;

import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/snapshots.dart';

/// Whether [inner] lies entirely inside [outer].
bool rectWithin(Rect inner, Rect outer) =>
    inner.left >= outer.left &&
    inner.right <= outer.right &&
    inner.top >= outer.top &&
    inner.bottom <= outer.bottom;

/// The sole child of [element], via the public traversal contract.
Element innerOf(Element element) {
  late Element inner;
  var count = 0;
  element.visitChildren((child) {
    inner = child;
    count++;
  });
  expect(count, 1, reason: 'expected exactly one child under $element');
  return inner;
}

/// Fault and counter hooks for one [_ProbeText]. Test-only: the probe is the
/// shipped [Text] leaf with fault injection, not a new node vocabulary.
class _Probe {
  /// When set, the probe's paint calls [beforeThrow] and then throws.
  bool throwOnPaint = false;

  /// When set, the probe's layout throws.
  bool throwOnLayout = false;

  /// Layout passes the probe has run.
  int layouts = 0;

  /// Called just before a paint throw.
  void Function()? beforeThrow;

  /// The mounted probe element.
  _ProbeTextElement? element;

  /// The render owner the probe last laid out under, kept after an unmount
  /// detaches the region from it.
  StageRenderOwner? renderOwner;
}

/// The real [Text] leaf, mounting a [_ProbeTextElement] that shows a
/// [_ProbeRenderText].
class _ProbeText extends Text {
  const _ProbeText(this.probe, super.content);

  final _Probe probe;

  @override
  TextElement createElement() => _ProbeTextElement(this);

  @override
  RenderText createRenderObject(BuildContext context) =>
      _ProbeRenderText(probe, content);
}

/// The real [TextElement], which hands itself to its [_Probe].
class _ProbeTextElement extends TextElement {
  _ProbeTextElement(_ProbeText super.component);

  @override
  void mount(Element? parent, Object? slot) {
    (component as _ProbeText).probe.element = this;
    super.mount(parent, slot);
  }
}

/// The real [RenderText], plus [_Probe]'s fault and counter hooks.
class _ProbeRenderText extends RenderText {
  _ProbeRenderText(this._probe, super.content);

  final _Probe _probe;

  @override
  void paint(CellGrid grid) {
    if (_probe.throwOnPaint) {
      _probe.beforeThrow?.call();
      throw StateError('probe paint');
    }
    super.paint(grid);
  }

  @override
  void performLayout() {
    _probe.layouts++;
    _probe.renderOwner = owner as StageRenderOwner?;
    if (_probe.throwOnLayout) throw StateError('probe layout');
    super.performLayout();
  }
}

/// Byte sink fake that records payloads and calls [onAdd] after each one.
class _HookSink implements Sink<List<int>> {
  final List<List<int>> payloads = [];
  void Function()? onAdd;

  @override
  void add(List<int> data) {
    payloads.add(data);
    onAdd?.call();
  }

  @override
  void close() {}
}

/// The shared paint log of a set of [_CountingBox]es, plus their fault
/// hooks. Test-only: the counting box is the shipped [Box] with a paint
/// counter, not a new node vocabulary.
class _PaintLog {
  /// Every counting region's paint, in call order.
  final List<RenderRegion> painted = [];

  /// When set, this region's paint throws.
  RenderRegion? thrower;

  /// When set, this region requests its own repaint once, from inside its
  /// next paint.
  RenderRegion? requester;
}

/// The real [Box], creating a [_CountingRenderBox].
class _CountingBox extends Box {
  const _CountingBox(this.log, {required super.title, super.children});

  final _PaintLog log;

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _CountingRenderBox(log, title: title);
}

/// The real [RenderBox], logging each paint to its [_PaintLog].
class _CountingRenderBox extends RenderBox {
  _CountingRenderBox(this._log, {required super.title});

  final _PaintLog _log;

  @override
  void paint(CellGrid grid) {
    _log.painted.add(this);
    if (identical(_log.thrower, this)) throw StateError('box paint');
    if (identical(_log.requester, this)) {
      _log.requester = null;
      markNeedsPaint();
    }
    super.paint(grid);
  }
}

/// A [_CountingBox] whose region overrides `paintSubtree` to paint only
/// itself, without calling `super` — a leaf's legitimate override.
class _LeafOverrideBox extends _CountingBox {
  const _LeafOverrideBox(super.log, {required super.title});

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _LeafOverrideRenderBox(log, title: title);
}

/// A [_CountingRenderBox] whose `paintSubtree` is just its own `paint`.
class _LeafOverrideRenderBox extends _CountingRenderBox {
  _LeafOverrideRenderBox(super._log, {required super.title});

  @override
  void paintSubtree(CellGrid grid) => paint(grid);
}

/// A [_CountingBox] whose region overrides `paintSubtree` to paint itself
/// and then each child region's subtree directly, without calling `super` —
/// a container's legitimate override that reports nothing to the stage.
class _ContainerOverrideBox extends _CountingBox {
  const _ContainerOverrideBox(
    super.log, {
    required super.title,
    super.children,
  });

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _ContainerOverrideRenderBox(log, title: title);
}

/// A [_CountingRenderBox] whose `paintSubtree` walks its children itself.
class _ContainerOverrideRenderBox extends _CountingRenderBox {
  _ContainerOverrideRenderBox(super._log, {required super.title});

  @override
  void paintSubtree(CellGrid grid) {
    paint(grid);
    for (final region in regions) {
      region.paintSubtree(grid);
    }
  }
}

/// A chain of [depth] nested [_CountingBox]es sharing [log].
Component _countingChain(_PaintLog log, int depth) {
  Component? inner;
  for (var i = depth - 1; i >= 0; i--) {
    inner = _CountingBox(
      log,
      title: 'c$i',
      children: [if (inner != null) inner],
    );
  }
  return inner!;
}

/// The chain under [stage], outermost first, following each region's sole
/// child down.
List<RenderRegion> _chainOf(StageElement stage) {
  final chain = <RenderRegion>[];
  var children = stage.region.regions;
  while (children.isNotEmpty) {
    final next = children.single;
    chain.add(next);
    children = next.regions;
  }
  return chain;
}

void main() {
  group('Stage live loop', () {
    late LocalityFixture fx;
    late RecordingSink sink;
    late TreeBinding binding;
    late StageElement stage;

    setUp(() {
      sink = RecordingSink();
      fx = LocalityFixture(sink: sink);
      binding = TreeBinding();
      binding.attachRoot(fx.stageSeed);
      stage = binding.rootElement! as StageElement;
    });

    tearDown(() async {
      binding.dispose();
      await fx.dispose();
    });

    /// The top-level render boxes, in render-tree (flow) order:
    /// 0 = ticker, 1 = static, 2 = feed.
    List<RenderRegion> boxes() => stage.region.regions;

    test('mounting the stage paints frame 0 — painting just happens', () {
      expect(stage.frames, hasLength(1));
      expect(stage.flushCount, 0, reason: 'frame 0 is a paint, not a flush');
      final f0 = stage.frames[0];
      expect(f0.rebuilt, isEmpty, reason: 'nothing flushed at mount');
      expect(
        f0.repainted,
        contains(stage.region.rect),
        reason: 'frame 0 repaints the whole stage',
      );
      expect(f0.changes, isNotEmpty);
      expect(f0.bytes, isNotEmpty);
      expect(sink.payloads, hasLength(1));
      expect(stage.grid.frontToString().trimRight(), initialSnapshot);
    });

    test('flow layout v1: boxes stacked top-to-bottom full-width; text '
        'lines inside the border', () {
      expect(boxes(), hasLength(3));
      expect(boxes()[0].rect, const Rect.fromLTWH(0, 0, 40, 4));
      expect(boxes()[1].rect, const Rect.fromLTWH(0, 4, 40, 4));
      expect(boxes()[2].rect, const Rect.fromLTWH(0, 8, 40, 3));
      final tickerLines = boxes()[0].regions;
      expect(tickerLines, hasLength(2));
      expect(tickerLines[0].rect, const Rect.fromLTWH(2, 1, 36, 1));
      expect(tickerLines[1].rect, const Rect.fromLTWH(2, 2, 36, 1));
      expect(stage.region.rect, const Rect.fromLTWH(0, 0, 40, 12));
    });

    test('one stream event -> exactly one flush pass; changed cells '
        'confined to the rebuilt render element\'s rect (LOCALITY)', () async {
      fx.ticker.add(7);
      await pumpEventQueue();

      expect(stage.flushCount, 1, reason: 'one event must cost one flush pass');
      expect(stage.frames, hasLength(2));
      final f = stage.frames[1];
      final tickerRect = boxes()[0].rect;
      final staticRect = boxes()[1].rect;
      final feedRect = boxes()[2].rect;

      expect(f.repainted, isNotEmpty);
      for (final r in f.repainted) {
        expect(
          rectWithin(r, tickerRect),
          isTrue,
          reason: 'repainted rect $r escaped the ticker box $tickerRect',
        );
      }
      expect(f.changes, isNotEmpty);
      for (final c in f.changes) {
        expect(
          tickerRect.contains(c.x, c.y),
          isTrue,
          reason: '$c escaped the rebuilt render element\'s rect $tickerRect',
        );
      }
      expect(
        f.changes.where((c) => staticRect.contains(c.x, c.y)),
        isEmpty,
        reason: 'zero cells may change inside the static box',
      );
      expect(
        f.changes.where((c) => feedRect.contains(c.x, c.y)),
        isEmpty,
        reason: 'zero cells may change inside the other live box',
      );

      // Economy: the diff frame must be far cheaper than a full redraw.
      final fullRedraw = stage.encoder.fullRedrawBytes(stage.grid);
      expect(
        f.bytesEmitted,
        lessThan(fullRedraw ~/ 10),
        reason: 'diff bytes ${f.bytesEmitted} vs full redraw $fullRedraw',
      );
    });

    test('identical-value event -> repaint happens but 0 cells diff '
        '(double-buffer dedup)', () async {
      fx.ticker.add(7);
      await pumpEventQueue();
      final framesBefore = stage.frames.length;
      final buildsBefore = fx.tickerBuilds;
      final payloadsBefore = sink.payloads.length;

      fx.ticker.add(7); // same value: rebuild happens, pixels identical
      await pumpEventQueue();

      expect(
        fx.tickerBuilds,
        buildsBefore + 1,
        reason: 'the Watch DID rebuild on the duplicate event',
      );
      expect(
        stage.frames,
        hasLength(framesBefore + 1),
        reason: 'a flush pass DID run',
      );
      final f = stage.frames.last;
      expect(
        f.repainted,
        isNotEmpty,
        reason: 'the rects WERE repainted into the back buffer',
      );
      expect(
        f.changes,
        isEmpty,
        reason: 'double-buffer diff dedups the identical repaint',
      );
      expect(f.bytes, isEmpty, reason: 'zero changed cells -> zero bytes');
      expect(
        sink.payloads,
        hasLength(payloadsBefore),
        reason: 'empty frames are not written to the sink',
      );
    });

    test('K successive events -> expected final front buffer; per-frame '
        'diffs small relative to grid size', () async {
      final tickerValues = [1, 2, 3, 42, 137];
      final changedPerFrame = <int>[];
      final bytesPerFrame = <int>[];
      for (final v in tickerValues) {
        fx.ticker.add(v);
        await pumpEventQueue();
        changedPerFrame.add(stage.frames.last.cellsChanged);
        bytesPerFrame.add(stage.frames.last.bytesEmitted);
      }
      fx.feed.add('done');
      await pumpEventQueue();
      changedPerFrame.add(stage.frames.last.cellsChanged);
      bytesPerFrame.add(stage.frames.last.bytesEmitted);

      expect(stage.flushCount, 6);
      expect(stage.grid.frontToString().trimRight(), finalSnapshot);

      final cellCount = stage.grid.cellCount;
      final fullRedraw = stage.encoder.fullRedrawBytes(stage.grid);
      // The per-frame economy record (README quotes these):
      // ignore: avoid_print
      print(
        'typesetting: grid=${stage.grid.width}x'
        '${stage.grid.height} ($cellCount cells); per-frame changed '
        'cells=$changedPerFrame; per-frame ANSI bytes=$bytesPerFrame; '
        'fullRedrawBytes=$fullRedraw',
      );
      for (final n in changedPerFrame) {
        expect(n, greaterThan(0), reason: 'every distinct event changes cells');
        expect(
          n,
          lessThan(cellCount ~/ 10),
          reason:
              'per-frame diff must stay under 10% of the grid '
              '(got $n of $cellCount)',
        );
      }
    });

    test('the static subtree is never rebuilt and never repainted', () async {
      final staticBoxBefore = boxes()[1];
      expect(fx.staticBuilds, 1, reason: 'built exactly once, at mount');
      expect(fx.tickerBuilds, 1);
      expect(fx.feedBuilds, 1);

      fx.ticker.add(1);
      await pumpEventQueue();
      fx.ticker.add(2);
      await pumpEventQueue();
      fx.feed.add('hi');
      await pumpEventQueue();

      expect(
        fx.staticBuilds,
        1,
        reason: 'no stream event may rebuild the static subtree',
      );
      expect(fx.tickerBuilds, 3, reason: 'mount + 2 ticker events');
      expect(fx.feedBuilds, 2, reason: 'mount + 1 feed event');
      expect(
        identical(boxes()[1], staticBoxBefore),
        isTrue,
        reason: 'same render element instance across all events',
      );
      final staticRect = staticBoxBefore.rect;
      for (final frame in stage.frames.skip(1)) {
        expect(
          frame.repainted.contains(staticRect),
          isFalse,
          reason: 'the static box must never be repainted',
        );
        expect(
          frame.changes.where((c) => staticRect.contains(c.x, c.y)),
          isEmpty,
          reason: 'no frame may change cells inside the static box',
        );
      }
    });

    test('instrumentation carries the VERBATIM flush() return — no side '
        'channels', () async {
      // Locate the ticker Watch element independently, via the public
      // traversal contract: stage child 0 is the render-scope wrapper; its
      // sole child is the Watch element.
      final wrappers = <Element>[];
      stage.visitChildren(wrappers.add);
      expect(wrappers, hasLength(3));
      final tickerWatch = innerOf(wrappers[0]);

      fx.ticker.add(9);
      await pumpEventQueue();

      final f = stage.frames.last;
      // The drained list is exactly the Watch element the event dirtied
      // (A9-cascade force-rebuilds are excluded by the flush inclusion
      // rule, A14).
      expect(f.rebuilt, hasLength(1));
      expect(
        identical(f.rebuilt.single, tickerWatch),
        isTrue,
        reason: 'FrameRecord.rebuilt must be the verbatim flush return',
      );
    });

    test(
      'a whole-tree repaint records every rect and emits no bytes',
      () async {
        final all = <RenderRegion>[];
        void collect(RenderRegion element) {
          all.add(element);
          element.regions.forEach(collect);
        }

        collect(stage.region);
        expect(all.length, greaterThan(3));
        final framesBefore = stage.frames.length;
        final payloadsBefore = sink.payloads.length;

        for (final element in all) {
          element.markNeedsPaint();
        }
        await pumpEventQueue();

        expect(stage.frames, hasLength(framesBefore + 1));
        final f = stage.frames.last;
        expect(f.repainted, {for (final e in all) e.rect});
        expect(f.changes, isEmpty);
        expect(f.bytes, isEmpty);
        expect(sink.payloads, hasLength(payloadsBefore));
        expect(stage.grid.frontToString().trimRight(), initialSnapshot);
      },
    );
  });

  group('Stage follow-up frames', () {
    late List<TreeBinding> bindings;
    late List<Future<void> Function()> closers;
    late _HookSink sink;
    void Function(FrameRecord frame)? onFrameHook;

    setUp(() {
      bindings = [];
      closers = [];
      sink = _HookSink();
      onFrameHook = null;
    });

    tearDown(() async {
      for (final binding in bindings) {
        binding.dispose();
      }
      for (final close in closers) {
        await close();
      }
    });

    StreamController<T> controller<T>() {
      final c = StreamController<T>();
      closers.add(c.close);
      return c;
    }

    StageElement mountStage(List<Component> children) {
      final binding = TreeBinding();
      bindings.add(binding);
      binding.attachRoot(
        Stage(
          width: 20,
          height: 8,
          sink: sink,
          children: children,
          onFrame: (frame) => onFrameHook?.call(frame),
        ),
      );
      return binding.rootElement! as StageElement;
    }

    test('a repaint requested from onFrame gets exactly one follow-up '
        'frame', () async {
      final events = controller<String>();
      final stage = mountStage([
        Watch<String>(events.stream, (v) => Text(v), initialValue: 'a'),
        const Text('b'),
      ]);
      await pumpEventQueue();
      expect(stage.frames, hasLength(1));
      final b = stage.region.regions[1];
      onFrameHook = (frame) {
        onFrameHook = null;
        b.markNeedsPaint();
      };

      events.add('x');
      await pumpEventQueue();

      expect(stage.frames, hasLength(3), reason: 'frame 1 + one follow-up');
      expect(stage.frames[2].repainted, {b.rect});
      expect(stage.flushCount, 2);
      await pumpEventQueue();
      expect(stage.frames, hasLength(3), reason: 'no further frame');
    });

    test('a repaint requested from the sink add gets exactly one follow-up '
        'frame', () async {
      final events = controller<String>();
      final stage = mountStage([
        Watch<String>(events.stream, (v) => Text(v), initialValue: 'a'),
        const Text('b'),
      ]);
      await pumpEventQueue();
      final b = stage.region.regions[1];
      sink.onAdd = () {
        sink.onAdd = null;
        b.markNeedsPaint();
      };

      events.add('x');
      await pumpEventQueue();

      expect(stage.frames, hasLength(3));
      expect(stage.frames[1].bytes, isNotEmpty, reason: 'the sink was fed');
      expect(stage.frames[2].repainted, {b.rect});
      await pumpEventQueue();
      expect(stage.frames, hasLength(3), reason: 'no further frame');
    });

    test('a repaint requested from onFrame during frame 0 gets exactly one '
        'follow-up frame', () async {
      final probe = _Probe();
      onFrameHook = (frame) {
        onFrameHook = null;
        probe.element!.region.markNeedsPaint();
      };
      final stage = mountStage([_ProbeText(probe, 'p'), const Text('b')]);
      expect(stage.frames, hasLength(1));

      await pumpEventQueue();
      expect(stage.frames, hasLength(2));
      expect(stage.frames[1].repainted, {probe.element!.region.rect});
      await pumpEventQueue();
      expect(stage.frames, hasLength(2), reason: 'no further frame');
    });

    test('a repaint requested from a component build during flush is '
        'painted in that same pass', () async {
      final events = controller<String>();
      late RenderRegion target;
      final stage = mountStage([
        Watch<String>(events.stream, (value) {
          // Deliberately impure and test-only: a build-time repaint request
          // is one of the covered sources under test.
          if (value == 'poke') target.markNeedsPaint();
          return Text(value);
        }, initialValue: 'idle'),
        const Text('t'),
      ]);
      await pumpEventQueue();
      target = stage.region.regions[1];

      events.add('poke');
      await pumpEventQueue();

      expect(stage.frames, hasLength(2));
      expect(stage.frames[1].repainted, contains(target.rect));
      await pumpEventQueue();
      expect(
        stage.frames,
        hasLength(2),
        reason: 'the running pass consumed the request',
      );
    });

    test('three requests raised within one pass coalesce into one follow-up '
        'frame', () async {
      final events = controller<String>();
      final stage = mountStage([
        Watch<String>(events.stream, (v) => Text(v), initialValue: 'a'),
        const Text('b'),
      ]);
      await pumpEventQueue();
      final wrappers = <Element>[];
      stage.visitChildren(wrappers.add);
      final watch = innerOf(wrappers[0]);
      final b = stage.region.regions[1];
      onFrameHook = (frame) {
        onFrameHook = null;
        b.markNeedsPaint();
        stage.region.markNeedsLayout();
        watch.markNeedsRebuild();
      };

      events.add('x');
      await pumpEventQueue();

      expect(stage.frames, hasLength(3), reason: 'frame 1 + one follow-up');
      expect(stage.flushCount, 2);
      final followUp = stage.frames[2];
      expect(followUp.rebuilt, hasLength(1));
      expect(identical(followUp.rebuilt.single, watch), isTrue);
      expect(followUp.repainted, contains(b.rect));
      await pumpEventQueue();
      expect(stage.frames, hasLength(3), reason: 'no further frame');
    });

    test('a pass whose layout moves rects buys no follow-up frame', () async {
      final counts = controller<int>();
      final stage = mountStage([
        Watch<int>(
          counts.stream,
          (n) => Box(
            title: 'g',
            children: [
              for (var i = 0; i < n; i++) Text('line $i', key: ValueKey(i)),
            ],
          ),
          initialValue: 1,
        ),
        const Text('tail'),
      ]);
      await pumpEventQueue();
      expect(stage.frames, hasLength(1), reason: 'mount buys only frame 0');
      expect(stage.flushCount, 0);
      final tail = stage.region.regions[1];
      final tailBefore = tail.rect;

      counts.add(3);
      await pumpEventQueue();

      expect(tail.rect, isNot(tailBefore), reason: 'the relayout moved it');
      expect(stage.frames, hasLength(2));
      expect(stage.flushCount, 1);
      await pumpEventQueue();
      expect(stage.frames, hasLength(2), reason: 'no further frame');
    });

    test('a throwing paint reaches the zone, schedules no follow-up, and '
        'keeps unpainted elements queued', () async {
      final probe = _Probe();
      final stage = mountStage([
        _ProbeText(probe, 'p'),
        const Box(title: 'v', children: [Text('victim')]),
      ]);
      await pumpEventQueue();
      final thrower = probe.element!.region;
      final victim = stage.region.regions[1].regions.single;
      expect(
        thrower.depth,
        lessThan(victim.depth),
        reason: 'the thrower drains before the deeper victim',
      );
      final errors = <Object>[];
      runZonedGuarded(() {
        probe.throwOnPaint = true;
        probe.beforeThrow = thrower.markNeedsLayout;
        victim.markNeedsPaint();
        thrower.markNeedsPaint();
      }, (error, _) => errors.add(error));

      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      expect(
        stage.frames,
        hasLength(1),
        reason:
            'the throwing pass records nothing and buys no follow-up, '
            'despite the relayout its paint requested',
      );

      // The thrower stays armed: a retry would throw outside the zone.
      stage.region.markNeedsLayout();
      await pumpEventQueue();

      expect(stage.frames, hasLength(2));
      expect(stage.frames.last.repainted, {victim.rect});
      expect(errors, hasLength(1), reason: 'the thrower is not retried');
    });

    test('a throwing layout keeps the relayout flagged for the next '
        'pass', () async {
      final probe = _Probe();
      final stage = mountStage([_ProbeText(probe, 'p'), const Text('s')]);
      await pumpEventQueue();
      final sibling = stage.region.regions[1];
      final errors = <Object>[];
      runZonedGuarded(() {
        probe.throwOnLayout = true;
        stage.region.markNeedsLayout();
      }, (error, _) => errors.add(error));

      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      expect(stage.frames, hasLength(1), reason: 'no follow-up frame');

      probe.throwOnLayout = false;
      final layoutsBefore = probe.layouts;
      sibling.markNeedsPaint();
      await pumpEventQueue();

      expect(
        probe.layouts,
        layoutsBefore + 1,
        reason: 'the unfinished relayout runs in the next pass',
      );
      expect(stage.frames, hasLength(2));
    });

    test('a throwing frame 0 propagates out of attachRoot, leaves the root '
        'attached and is not retried', () async {
      final probe = _Probe()..throwOnLayout = true;
      final errors = <Object>[];
      Object? mountError;
      runZonedGuarded(() {
        try {
          mountStage([_ProbeText(probe, 'p'), const Text('s')]);
        } on StateError catch (e) {
          mountError = e;
        }
      }, (error, _) => errors.add(error));
      expect(mountError, isA<StateError>());
      expect(probe.layouts, 1);

      await pumpEventQueue();

      expect(
        probe.layouts,
        1,
        reason: 'no frame may re-run the layout unasked',
      );
      expect(errors, isEmpty, reason: 'no automatic retry threw again');
      expect(
        probe.element!.mounted,
        isTrue,
        reason: 'the mount succeeded; only the first frame threw',
      );
      expect(probe.renderOwner!.frames, isEmpty);
    });

    test('a dirty element under a dirty render ancestor paints once per '
        'frame', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _CountingBox(
          log,
          title: 'a',
          children: [
            _CountingBox(
              log,
              title: 'b',
              children: [_CountingBox(log, title: 'c')],
            ),
          ],
        ),
        _CountingBox(log, title: 's'),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions[0];
      final s = stage.region.regions[1];
      final b = a.regions.single;
      final c = b.regions.single;
      expect(stage.frames, hasLength(1));
      final afterMount = log.painted.length;

      // Frame one: the dirty ancestor is the direct parent.
      var mark = afterMount;
      c.markNeedsPaint();
      b.markNeedsPaint();
      await pumpEventQueue();
      expect(stage.frames, hasLength(2));
      expect(log.painted.sublist(mark), [b, c]);
      expect(stage.frames.last.repainted, {b.rect, c.rect});

      // Frame two: the dirty ancestor is a grandparent; b between is clean.
      mark = log.painted.length;
      c.markNeedsPaint();
      a.markNeedsPaint();
      await pumpEventQueue();
      expect(stage.frames, hasLength(3));
      expect(log.painted.sublist(mark), [a, b, c]);
      expect(stage.frames.last.repainted, {a.rect, c.rect});

      expect(
        log.painted.skip(afterMount).where((e) => identical(e, s)),
        isEmpty,
        reason: 'the untouched sibling is never painted after mount',
      );
      await pumpEventQueue();
      expect(stage.frames, hasLength(3), reason: 'no further frame');
    });

    test('a 200-deep chain marked dirty paints each element once in one '
        'frame', () async {
      final log = _PaintLog();
      final stage = mountStage([_countingChain(log, 200)]);
      await pumpEventQueue();
      final chain = _chainOf(stage);
      expect(chain, hasLength(200));
      final framesBefore = stage.frames.length;
      final mark = log.painted.length;

      for (final element in chain.reversed) {
        element.markNeedsPaint();
      }
      await pumpEventQueue();

      expect(stage.frames, hasLength(framesBefore + 1));
      final delta = log.painted.sublist(mark);
      expect(delta, hasLength(200));
      expect(Set<RenderRegion>.identity()..addAll(delta), hasLength(200));
      for (final element in chain) {
        expect(delta.where((e) => identical(e, element)), hasLength(1));
      }
      expect(stage.frames.last.repainted, {for (final e in chain) e.rect});
      await pumpEventQueue();
      expect(
        stage.frames,
        hasLength(framesBefore + 1),
        reason: 'covered elements buy no follow-up frame',
      );
    });

    test('frame 0 paints each render element once, parents first', () {
      final log = _PaintLog();
      final stage = mountStage([_countingChain(log, 200)]);

      expect(stage.frames, hasLength(1));
      final chain = _chainOf(stage);
      expect(chain, hasLength(200));
      expect(log.painted, hasLength(200));
      for (var i = 0; i < chain.length; i++) {
        expect(
          identical(log.painted[i], chain[i]),
          isTrue,
          reason: 'log index $i is the element at chain depth $i',
        );
      }
    });

    test('a dirty descendant of an ancestor whose paint threw stays '
        'queued', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _CountingBox(
          log,
          title: 'a',
          children: [_CountingBox(log, title: 'b')],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      log.thrower = a;
      final mark = log.painted.length;
      final errors = <Object>[];
      runZonedGuarded(() {
        b.markNeedsPaint();
        a.markNeedsPaint();
      }, (error, _) => errors.add(error));

      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.single, isA<StateError>());
      expect(stage.frames, hasLength(1), reason: 'no frame, no follow-up');
      expect(log.painted.sublist(mark).where((e) => identical(e, b)), isEmpty);

      // The thrower stays armed: a retry would throw outside the zone.
      final retryMark = log.painted.length;
      stage.region.markNeedsLayout();
      await pumpEventQueue();

      expect(stage.frames, hasLength(2));
      expect(stage.frames.last.repainted, {b.rect});
      final delta = log.painted.sublist(retryMark);
      expect(delta, hasLength(1));
      expect(identical(delta.single, b), isTrue, reason: 'b painted once');
      expect(errors, hasLength(1), reason: 'the thrower is not retried');
    });

    test('a descendant whose own paint threw inside an ancestor\'s paint is '
        'not retried', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _CountingBox(
          log,
          title: 'a',
          children: [
            _CountingBox(
              log,
              title: 'b',
              children: [_CountingBox(log, title: 'c')],
            ),
          ],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      final c = b.regions.single;
      log.thrower = b;
      final errors = <Object>[];
      runZonedGuarded(() {
        c.markNeedsPaint();
        b.markNeedsPaint();
        a.markNeedsPaint();
      }, (error, _) => errors.add(error));

      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(stage.frames, hasLength(1), reason: 'no frame, no follow-up');

      // b stays armed: a retry would throw outside the zone.
      final mark = log.painted.length;
      stage.region.markNeedsLayout();
      await pumpEventQueue();

      expect(stage.frames, hasLength(2));
      expect(stage.frames.last.repainted, {
        c.rect,
      }, reason: 'only the unreached descendant stayed queued');
      expect(log.painted.sublist(mark), [c]);
      expect(errors, hasLength(1), reason: 'the thrower is not retried');
    });

    test('a dirty leaf overriding paintSubtree without super paints once '
        'under a dirty parent', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _CountingBox(
          log,
          title: 'a',
          children: [_LeafOverrideBox(log, title: 'b')],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      expect(b, isA<_LeafOverrideRenderBox>());
      final framesBefore = stage.frames.length;
      final mark = log.painted.length;

      b.markNeedsPaint();
      a.markNeedsPaint();
      await pumpEventQueue();

      expect(stage.frames, hasLength(framesBefore + 1));
      expect(log.painted.sublist(mark), [a, b]);
      expect(stage.frames.last.repainted, {a.rect, b.rect});
      await pumpEventQueue();
      expect(
        stage.frames,
        hasLength(framesBefore + 1),
        reason: 'the covered leaf buys no follow-up frame',
      );
    });

    test('a dirty leaf override under a dirty container override paints '
        'once per frame', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _ContainerOverrideBox(
          log,
          title: 'a',
          children: [_LeafOverrideBox(log, title: 'b')],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      expect(a, isA<_ContainerOverrideRenderBox>());
      expect(b, isA<_LeafOverrideRenderBox>());
      final framesBefore = stage.frames.length;
      final mark = log.painted.length;

      b.markNeedsPaint();
      a.markNeedsPaint();
      await pumpEventQueue();

      expect(stage.frames, hasLength(framesBefore + 1));
      expect(log.painted.sublist(mark), [a, b]);
      expect(stage.frames.last.repainted, {a.rect, b.rect});
      await pumpEventQueue();
      expect(
        stage.frames,
        hasLength(framesBefore + 1),
        reason: 'the covered leaf buys no follow-up frame',
      );
    });

    test('a repaint requested inside a non-reporting override is served by '
        'the follow-up frame, not painted twice', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _ContainerOverrideBox(
          log,
          title: 'a',
          children: [_LeafOverrideBox(log, title: 'b')],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      final framesBefore = stage.frames.length;
      log.requester = b;
      final mark = log.painted.length;

      b.markNeedsPaint();
      a.markNeedsPaint();
      await pumpEventQueue();

      expect(
        stage.frames,
        hasLength(framesBefore + 2),
        reason: 'the frame + one follow-up',
      );
      expect(stage.frames[framesBefore].repainted, {a.rect});
      expect(stage.frames[framesBefore + 1].repainted, {b.rect});
      expect(log.painted.sublist(mark), [a, b, b]);
      await pumpEventQueue();
      expect(stage.frames, hasLength(framesBefore + 2));
    });

    test('a covered element that requests a repaint while painting gets '
        'one follow-up frame', () async {
      final log = _PaintLog();
      final stage = mountStage([
        _CountingBox(
          log,
          title: 'a',
          children: [_CountingBox(log, title: 'b')],
        ),
      ]);
      await pumpEventQueue();
      final a = stage.region.regions.single;
      final b = a.regions.single;
      log.requester = b;
      final mark = log.painted.length;

      b.markNeedsPaint();
      a.markNeedsPaint();
      await pumpEventQueue();

      expect(stage.frames, hasLength(3), reason: 'the frame + one follow-up');
      expect(stage.frames[1].repainted, {a.rect, b.rect});
      expect(stage.frames[2].repainted, {b.rect});
      expect(log.painted.sublist(mark), [a, b, b]);
      await pumpEventQueue();
      expect(stage.frames, hasLength(3), reason: 'no further frame');
    });

    test('a detached binding schedules nothing for a request', () async {
      final stage = mountStage([const Text('a')]);
      await pumpEventQueue();
      final region = stage.region;
      final renderOwner = region.owner! as StageRenderOwner;
      bindings.single.dispose();
      renderOwner.requestPaint(region);
      renderOwner.scheduleRelayout();
      await pumpEventQueue();
      expect(stage.frames, hasLength(1));

      final events = controller<String>();
      final second = mountStage([
        Watch<String>(events.stream, (v) => Text(v), initialValue: 'a'),
        const Text('b'),
      ]);
      await pumpEventQueue();
      final b = second.region.regions[1];
      final secondBinding = bindings.last;
      onFrameHook = (frame) {
        onFrameHook = null;
        b.markNeedsPaint();
        // A binding refuses to be disposed inside its own frame. This
        // microtask runs before the one of the follow-up frame.
        expect(secondBinding.dispose, throwsStateError);
        scheduleMicrotask(secondBinding.dispose);
      };

      events.add('x');
      await pumpEventQueue();
      await pumpEventQueue();

      expect(
        second.frames,
        hasLength(2),
        reason: 'frame 1 only; the dispose dropped the in-frame request',
      );
    });
  });
}
