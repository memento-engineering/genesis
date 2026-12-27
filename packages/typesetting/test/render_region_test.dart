/// The split between elements and regions: an element reconciles its children
/// and holds no geometry, its region holds the geometry and paints, and the
/// frame of a [TreeBinding] drives every stage of the tree.
library;

import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:isolate';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart' show RecordingBuildOwner, RecordingSink, reportedBy;

/// Holds what a [_Swap] shows, so a test can show something else.
class _Slot {
  _Slot(this._content);

  Component _content;
  _SwapState? _state;

  void show(Component content) => _state!.replace(() => _content = content);
}

/// Builds to the content of its [slot]. It is not a render component.
class _Swap extends StatefulComponent {
  const _Swap(this.slot);

  final _Slot slot;

  @override
  State<_Swap> createState() => _SwapState();
}

class _SwapState extends State<_Swap> {
  void replace(void Function() change) => setState(change);

  @override
  Component build(BuildContext context) {
    component.slot._state = this;
    return component.slot._content;
  }
}

/// Holds its children side by side. It is not a render component.
class _Group extends MultiChildComponent {
  const _Group(List<Component> children) : super(children: children);
}

/// A component that stands between a provider and a stage.
class _App extends StatelessComponent {
  const _App(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// Shows the name that a provider above it holds.
class _Greeting extends StatelessComponent {
  const _Greeting();

  @override
  Component build(BuildContext context) =>
      Text('hello ${context.watch<String>()}');
}

/// The real [Box], whose region logs each paint.
class _LoggedBox extends Box {
  const _LoggedBox(this.log, {required super.title, super.children});

  final List<String> log;

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _LoggedRenderBox(log, title: title, accent: accent);
}

class _LoggedRenderBox extends RenderBox {
  _LoggedRenderBox(this.log, {required super.title, super.accent});

  final List<String> log;

  @override
  void paint(CellGrid grid) {
    log.add('box $title');
    super.paint(grid);
  }
}

/// The real [Text], whose region logs each paint and then calls [onPaint].
class _LoggedText extends Text {
  const _LoggedText(this.log, super.content, {this.onPaint});

  final List<String> log;
  final void Function(RenderText region)? onPaint;

  @override
  RenderText createRenderObject(BuildContext context) =>
      _LoggedRenderText(log, content, onPaint);
}

class _LoggedRenderText extends RenderText {
  _LoggedRenderText(this.log, super.content, this.onPaint);

  final List<String> log;
  final void Function(RenderText region)? onPaint;

  @override
  void paint(CellGrid grid) {
    log.add('text $content');
    super.paint(grid);
    onPaint?.call(this);
  }
}

/// Every element of type [T] beneath the root of [binding], in tree order.
List<T> _all<T extends Element>(TreeBinding binding) {
  final found = <T>[];
  void visit(Element element) {
    if (element is T) found.add(element);
    element.visitChildren(visit);
  }

  final root = binding.rootElement;
  if (root != null) visit(root);
  return found;
}

BoxElement _box(TreeBinding binding, String title) => _all<BoxElement>(
  binding,
).singleWhere((element) => element.region.title == title);

/// A binding that is disposed when the test is over.
TreeBinding _binding() {
  final binding = TreeBinding();
  addTearDown(binding.dispose);
  return binding;
}

/// What a new stage of the same size shows for [children].
String _freshScreen(List<Component> children, {int height = 10}) {
  final binding = _binding()
    ..attachRoot(
      Stage(
        width: 20,
        height: height,
        sink: RecordingSink(),
        children: children,
      ),
    );
  return _all<StageElement>(binding).single.grid.frontToString();
}

/// Where the package's library file is, wherever the tests run from.
Future<Uri> _libraryUri() async => (await Isolate.resolvePackageUri(
  Uri.parse('package:genesis_typesetting/genesis_typesetting.dart'),
))!;

/// The source at [uri] without its comments.
String _source(Uri uri) =>
    File.fromUri(uri).readAsStringSync().replaceAll(RegExp('//.*'), '');

/// The body of class [name] in [source], from its header to the closing brace
/// at the start of a line.
String _classBody(String source, String name) {
  final match = RegExp(
    'class $name extends \\w+ \\{(.*?)^\\}',
    multiLine: true,
    dotAll: true,
  ).firstMatch(source);
  expect(match, isNotNull, reason: 'class $name is in the source');
  return match!.group(1)!;
}

void main() {
  group('elements and regions', () {
    late TreeBinding binding;

    setUp(() {
      binding = _binding()
        ..attachRoot(
          Stage(
            width: 20,
            height: 5,
            sink: RecordingSink(),
            children: const [
              Box(title: 'b', children: [Text('one'), Text('two')]),
            ],
          ),
        );
    });

    test('Box, Text and Stage each create their own region', () {
      final stage = binding.rootElement! as StageElement;
      final box = _all<BoxElement>(binding).single;
      final texts = _all<TextElement>(binding);

      expect(stage.region, isA<RenderStage>());
      expect(box.region, isA<RenderBox>());
      expect(box.region.title, 'b');
      expect(texts.map((text) => text.region), everyElement(isA<RenderText>()));
      expect(texts.map((text) => text.region.content), ['one', 'two']);

      expect(stage.region.regions, [same(box.region)]);
      expect(box.region.parent, same(stage.region));
      expect(box.region.regions, [
        same(texts[0].region),
        same(texts[1].region),
      ]);
      expect(stage.region.owner, isA<StageRenderOwner>());
      expect(texts[0].region.owner, same(stage.region.owner));
    });

    test('the geometry is on the region', () {
      final stage = binding.rootElement! as StageElement;
      final box = _all<BoxElement>(binding).single;
      final texts = _all<TextElement>(binding);

      for (final element in <Element>[stage, box, ...texts]) {
        expect(element, isNot(isA<RenderRegion>()));
      }
      expect(stage.region.rect, const Rect.fromLTWH(0, 0, 20, 5));
      expect(stage.region.flowHeight, 5);
      expect(box.region.rect, const Rect.fromLTWH(0, 0, 20, 4));
      expect(box.region.flowHeight, 4);
      expect(texts[0].region.rect, const Rect.fromLTWH(2, 1, 16, 1));
      expect(texts[1].region.rect, const Rect.fromLTWH(2, 2, 16, 1));
      expect(texts[0].region.flowHeight, 1);
    });

    test('no element class declares geometry or paint', () async {
      final library = await _libraryUri();
      final geometry = RegExp(
        r'\b_?(rect|flowHeight|layout|performLayout|paint|paintSubtree)\b',
      );
      for (final (file, element, region) in [
        ('box.dart', 'BoxElement', 'RenderBox'),
        ('text.dart', 'TextElement', 'RenderText'),
        ('stage.dart', 'StageElement', 'RenderStage'),
      ]) {
        final source = _source(library.resolve('src/$file'));
        expect(
          geometry
              .allMatches(_classBody(source, element))
              .map((match) => match[0]),
          isEmpty,
          reason: element,
        );
        // The same search finds the members where they belong.
        expect(
          geometry
              .allMatches(_classBody(source, region))
              .map((match) => match[0]),
          containsAll(['flowHeight', 'paint']),
          reason: region,
        );
      }
    });

    test('the library exports nothing of the old render tree', () async {
      final library = await _libraryUri();
      final directive = RegExp(
        r'''^export\s+['"]([^'"]+)['"]([^;]*);''',
        multiLine: true,
      );
      final exports = directive.allMatches(_source(library)).toList();
      final files = [for (final export in exports) export[1]!];

      expect(
        files,
        containsAll([
          'src/box.dart',
          'src/render_region.dart',
          'src/stage.dart',
          'src/stage_render_owner.dart',
          'src/text.dart',
        ]),
      );
      // Only files of this package, so nothing of genesis_tree comes along.
      expect(files, everyElement(startsWith('src/')));

      final declared = <String>{};
      for (final file in files) {
        final source = _source(library.resolve(file));
        expect(directive.hasMatch(source), isFalse, reason: '$file exports');
        declared.addAll(
          RegExp(
            r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
            r'(?:class|mixin|typedef|enum|extension type)\s+(\w+)',
            multiLine: true,
          ).allMatches(source).map((match) => match[1]!),
        );
      }
      expect(
        declared,
        containsAll(['Box', 'RenderRegion', 'Stage', 'StageRenderOwner']),
      );
      for (final gone in [
        'StageBinding',
        'RenderParentLink',
        'RenderElement',
      ]) {
        expect(declared, isNot(contains(gone)));
      }
    });
  });

  group('mounting', () {
    test('frame 0 is painted when attachRoot returns', () {
      final sink = RecordingSink();
      final seen = <FrameRecord>[];
      final binding = _binding()
        ..attachRoot(
          Stage(
            width: 12,
            height: 3,
            sink: sink,
            onFrame: seen.add,
            children: const [
              Box(title: 'b', children: [Text('hi')]),
            ],
          ),
        );
      final stage = binding.rootElement! as StageElement;

      expect(seen, hasLength(1));
      expect(seen.single.index, 0);
      expect(seen.single.rebuilt, isEmpty);
      expect(stage.flushCount, 0);
      expect(stage.lastFrame, same(seen.single));
      expect(sink.payloads, [seen.single.bytes]);
      expect(sink.totalBytes, greaterThan(0));
      expect(
        stage.grid.frontToString().trimRight(),
        '┌─ b ──────┐\n'
        '│ hi       │\n'
        '└──────────┘',
      );
    });

    test('frame 0 is not followed by another frame', () async {
      final records = <FrameRecord>[];
      final sink = RecordingSink();
      _binding().attachRoot(
        Stage(
          width: 12,
          height: 3,
          sink: sink,
          onFrame: records.add,
          children: const [Text('hi')],
        ),
      );
      await pumpEventQueue();

      expect(records, hasLength(1));
      expect(sink.payloads, hasLength(1));
    });

    test('a stage with no binding throws, and nothing stays mounted', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final sink = RecordingSink();

      expect(
        () => owner.mountRoot(
          Stage(width: 12, height: 3, sink: sink, children: const [Text('hi')]),
        ),
        throwsStateError,
      );
      expect(sink.payloads, isEmpty);

      // Nothing stayed mounted: a binding refuses an owner that holds a root.
      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      binding.attachRoot(
        Stage(width: 12, height: 3, sink: sink, children: const [Text('hi')]),
      );
      expect(sink.payloads, hasLength(1));
    });

    final nested = [
      isA<StateError>().having(
        (error) => error.message,
        'message',
        contains('A Stage cannot stand inside another Stage'),
      ),
    ];

    test('a stage that mounts inside another stage is reported, and only the '
        'outer one is shown', () {
      final outer = RecordingSink();
      final inner = RecordingSink();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);

      expect(
        reportedBy(
          binding,
          () => binding.attachRoot(
            Stage(
              width: 12,
              height: 5,
              sink: outer,
              children: [
                Box(
                  title: 'b',
                  children: [_App(Stage(width: 4, height: 1, sink: inner))],
                ),
              ],
            ),
          ),
        ),
        nested,
      );
      expect(
        _all<StageElement>(binding).single.grid.frontToString(),
        contains('b'),
      );
      expect(
        _all<TextElement>(binding).single.region.content,
        contains('A Stage cannot stand inside another Stage'),
      );
      expect(
        _all<Element>(
          binding,
        ).where((element) => element.component is ErrorComponent),
        isEmpty,
      );
      expect(outer.payloads, hasLength(1));
      expect(inner.payloads, isEmpty);
    });

    test('a stage that a later frame mounts inside a stage is reported', () {
      final inner = RecordingSink();
      final slot = _Slot(const Text('hi'));
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      binding.attachRoot(
        Stage(
          width: 12,
          height: 5,
          sink: RecordingSink(),
          children: [_Swap(slot)],
        ),
      );

      slot.show(Stage(width: 4, height: 1, sink: inner));
      expect(reportedBy(binding, binding.pump), nested);
      expect(inner.payloads, isEmpty);
      expect(_all<StageElement>(binding), hasLength(1));
    });
  });

  group('a stage among other components', () {
    test('shows a value that a provider above it holds', () async {
      final records = <FrameRecord>[];
      Component app(String name) => Provider<String>.value(
        value: name,
        child: _App(
          Stage(
            width: 16,
            height: 3,
            sink: RecordingSink(),
            onFrame: records.add,
            children: const [
              Box(title: 'b', children: [_Greeting()]),
            ],
          ),
        ),
      );
      final slot = _Slot(app('ada'));
      final binding = _binding()..attachRoot(_Swap(slot));
      final stage = _all<StageElement>(binding).single;

      expect(records, hasLength(1));
      expect(stage.grid.frontToString(), contains('│ hello ada    │'));

      slot.show(app('grace'));
      await pumpEventQueue();

      expect(_all<StageElement>(binding).single, same(stage));
      expect(records, hasLength(2));
      expect(stage.grid.frontToString(), contains('│ hello grace  │'));
    });

    test('two stages under one binding emit on their own', () async {
      final slots = [_Slot(const Text('a0')), _Slot(const Text('b0'))];
      final sinks = [RecordingSink(), RecordingSink()];
      final records = [<FrameRecord>[], <FrameRecord>[]];
      final binding = _binding()
        ..attachRoot(
          _Group([
            for (var i = 0; i < 2; i++)
              Stage(
                width: 8,
                height: 1,
                sink: sinks[i],
                onFrame: records[i].add,
                children: [_Swap(slots[i])],
              ),
          ]),
        );
      final stages = _all<StageElement>(binding);

      expect(stages, hasLength(2));
      expect(stages[0].region.owner, isNot(same(stages[1].region.owner)));
      expect(stages[0].grid.frontToString().trimRight(), 'a0');
      expect(stages[1].grid.frontToString().trimRight(), 'b0');
      expect(sinks.map((sink) => sink.payloads.length), [1, 1]);

      slots[0].show(const Text('a1'));
      await pumpEventQueue();
      expect(stages[0].grid.frontToString().trimRight(), 'a1');
      expect(sinks.map((sink) => sink.payloads.length), [2, 1]);
      expect(records.map((list) => list.length), [2, 1]);
      expect(stages.map((stage) => stage.flushCount), [1, 0]);

      slots[1].show(const Text('b1'));
      await pumpEventQueue();
      expect(stages[1].grid.frontToString().trimRight(), 'b1');
      expect(sinks.map((sink) => sink.payloads.length), [2, 2]);
      expect(records.map((list) => list.length), [2, 2]);
      expect(stages.map((stage) => stage.flushCount), [1, 1]);
    });

    test(
      'a stage that takes the place of another paints its frame 0',
      () async {
        final oldSink = RecordingSink();
        final newSink = RecordingSink();
        final oldRecords = <FrameRecord>[];
        final newRecords = <FrameRecord>[];
        Component stageOf(
          String text,
          RecordingSink sink,
          List<FrameRecord> records,
        ) => Stage(
          key: ValueKey(text),
          width: 8,
          height: 1,
          sink: sink,
          onFrame: records.add,
          children: [Text(text)],
        );
        final slot = _Slot(stageOf('old', oldSink, oldRecords));
        final binding = _binding()..attachRoot(_Swap(slot));
        final before = _all<StageElement>(binding).single;

        slot.show(stageOf('new', newSink, newRecords));
        binding.pump();
        final after = _all<StageElement>(binding).single;

        expect(after, isNot(same(before)));
        expect(before.mounted, isFalse);
        expect(oldRecords, hasLength(1));
        expect(oldSink.payloads, hasLength(1));
        expect(newRecords.single.index, 0);
        expect(newRecords.single.rebuilt, isEmpty);
        expect(after.flushCount, 0);
        expect(newSink.payloads, [newRecords.single.bytes]);
        expect(after.grid.frontToString().trimRight(), 'new');

        await pumpEventQueue();
        expect(newRecords, hasLength(1));
        expect(oldSink.payloads, hasLength(1));
        expect(newSink.payloads, hasLength(1));
      },
    );
  });

  group('a box moved by a GlobalKey', () {
    for (final (from, to) in [('left', 'right'), ('right', 'left')]) {
      test('from $from to $to keeps its region and leaves no cells', () async {
        final records = <FrameRecord>[];
        final moved = Box(
          key: GlobalKey(),
          title: 'moved',
          children: const [Text('cargo')],
        );
        List<Component> scene(String holder) => [
          for (final title in ['left', 'right'])
            Box(title: title, children: [if (title == holder) moved]),
        ];
        final slot = _Slot(_Group(scene(from)));
        final binding = _binding()
          ..attachRoot(
            Stage(
              width: 20,
              height: 10,
              sink: RecordingSink(),
              onFrame: records.add,
              children: [_Swap(slot)],
            ),
          );
        final stage = binding.rootElement! as StageElement;
        final region = _box(binding, 'moved').region;
        final oldRect = region.rect;
        final fromRegion = _box(binding, from).region;
        final toRegion = _box(binding, to).region;
        expect(region.parent, same(fromRegion));
        expect(stage.grid.frontToString(), _freshScreen(scene(from)));

        slot.show(_Group(scene(to)));
        await pumpEventQueue();

        expect(_box(binding, 'moved').region, same(region));
        expect(region.parent, same(toRegion));
        expect(toRegion.regions, [same(region)]);
        expect(fromRegion.regions, isEmpty);
        expect(region.rect, isNot(oldRect));
        expect(records, hasLength(2));
        // As on a surface that never held the box anywhere else.
        final screen = stage.grid.frontToString();
        expect(screen, _freshScreen(scene(to)));
        expect('moved'.allMatches(screen), hasLength(1));
        expect('cargo'.allMatches(screen), hasLength(1));
      });
    }
  });

  group('painting', () {
    test('a box and a text rebuilt in one frame paint once each', () async {
      final records = <FrameRecord>[];
      final log = <String>[];
      Component scene(int n) =>
          _LoggedBox(log, title: 'b$n', children: [_LoggedText(log, 't$n')]);
      final slot = _Slot(scene(0));
      final binding = _binding()
        ..attachRoot(
          Stage(
            width: 12,
            height: 3,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [_Swap(slot)],
          ),
        );
      final stage = binding.rootElement! as StageElement;
      expect(log, ['box b0', 'text t0']);
      log.clear();

      slot.show(scene(1));
      await pumpEventQueue();

      final box = _all<BoxElement>(binding).single;
      final text = _all<TextElement>(binding).single;
      expect(log, ['box b1', 'text t1']);
      expect(records, hasLength(2));
      expect(stage.grid.frontToString(), contains('─ b1 ─'));
      expect(stage.grid.frontToString(), contains('│ t1 '));
      expect(stage.lastFrame!.repainted, {box.region.rect, text.region.rect});
    });

    test(
      'a box and a text marked apart in one frame paint once each',
      () async {
        final records = <FrameRecord>[];
        final log = <String>[];
        final inner = _Slot(_LoggedText(log, 't0'));
        // The same component both times, so the box does not rebuild the text.
        final content = _Swap(inner);
        Component scene(int n) =>
            _LoggedBox(log, title: 'b$n', children: [content]);
        final outer = _Slot(scene(0));
        final binding = _binding()
          ..attachRoot(
            Stage(
              width: 12,
              height: 3,
              sink: RecordingSink(),
              onFrame: records.add,
              children: [_Swap(outer)],
            ),
          );
        final stage = binding.rootElement! as StageElement;
        log.clear();

        inner.show(_LoggedText(log, 't1'));
        outer.show(scene(1));
        await pumpEventQueue();

        expect(log, ['box b1', 'text t1']);
        expect(records, hasLength(2));
        expect(stage.lastFrame!.rebuilt, hasLength(2));
      },
    );

    test('a repaint asked for during paint gets one follow-up frame', () async {
      final records = <FrameRecord>[];
      final log = <String>[];
      late TreeBinding binding;
      var asked = false;
      binding = _binding()
        ..attachRoot(
          Stage(
            width: 12,
            height: 2,
            sink: RecordingSink(),
            onFrame: records.add,
            children: [
              _LoggedText(log, 'first'),
              _LoggedText(
                log,
                'second',
                onPaint: (region) {
                  if (asked) return;
                  asked = true;
                  // The region above it, which has painted in this frame.
                  (region.parent! as RenderStage).regions.first
                      .markNeedsPaint();
                },
              ),
            ],
          ),
        );
      final stage = binding.rootElement! as StageElement;
      expect(asked, isTrue);
      expect(log, ['text first', 'text second']);
      expect(records, hasLength(1));

      await pumpEventQueue();

      expect(log, ['text first', 'text second', 'text first']);
      expect(records, hasLength(2));
      expect(stage.flushCount, 1);
      expect(stage.lastFrame!.repainted, {const Rect.fromLTWH(0, 0, 12, 1)});
      expect(stage.lastFrame!.bytes, isEmpty);
    });
  });

  group('text by cluster', () {
    const accented = 'e\u0301';
    const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';
    const face = '\u{1F600}';

    /// Mounts [child] on a stage of its own and gives that stage.
    StageElement show(
      Component child, {
      required int width,
      int height = 1,
      RecordingSink? sink,
    }) {
      final binding = _binding()
        ..attachRoot(
          Stage(
            width: width,
            height: height,
            sink: sink ?? RecordingSink(),
            children: [child],
          ),
        );
      return binding.rootElement! as StageElement;
    }

    /// The text of each cell of the first row of [stage].
    List<String> firstRow(StageElement stage) => [
      for (var x = 0; x < stage.grid.width; x++) stage.grid.frontAt(x, 0).text,
    ];

    test('a text that fits by clusters is shown whole', () {
      const text = Text('ab$face');

      expect(firstRow(show(text, width: 3)), ['a', 'b', face]);
      expect(show(text, width: 2).grid.frontToString(), 'ab');
    });

    test('no cell holds half a surrogate pair at any width', () {
      const clusters = ['a', face, 'b', family, 'c'];
      final content = clusters.join();

      for (var width = 1; width <= content.length; width++) {
        final cells = firstRow(show(Text(content), width: width));
        expect(
          cells.expand((cell) => cell.runes),
          everyElement(isNot(inInclusiveRange(0xD800, 0xDFFF))),
          reason: 'width $width',
        );
        expect(cells, [
          for (var x = 0; x < width; x++)
            x < clusters.length ? clusters[x] : ' ',
        ], reason: 'width $width');
      }
    });

    test('the sink receives every code point of a cluster', () {
      final sink = RecordingSink();
      final stage = show(const Text('$accented$family'), width: 4, sink: sink);

      expect(firstRow(stage), [accented, family, ' ', ' ']);
      expect(utf8.decode(sink.payloads.single), contains('$accented$family'));
    });

    test('a box on a stage cuts its title between clusters', () {
      final stage = show(const Box(title: 'ab${face}cd'), width: 8, height: 2);

      expect(firstRow(stage), ['┌', '─', ' ', 'a', 'b', face, ' ', '┐']);
    });
  });

  group('dispose', () {
    test('unmounts the stage, and its regions ask for no frame', () async {
      final records = <FrameRecord>[];
      final sink = RecordingSink();
      final binding = TreeBinding()
        ..attachRoot(
          Stage(
            width: 12,
            height: 3,
            sink: sink,
            onFrame: records.add,
            children: const [
              Box(title: 'b', children: [Text('hi')]),
            ],
          ),
        );
      final stage = binding.rootElement! as StageElement;
      final box = _all<BoxElement>(binding).single;
      final text = _all<TextElement>(binding).single;
      final regions = <RenderRegion>[stage.region, box.region, text.region];

      // Counts what is scheduled, so a frame that would do nothing shows too.
      var scheduled = 0;
      runZoned(
        () {
          regions.last.markNeedsPaint();
          expect(scheduled, 1, reason: 'a mounted region asks for a frame');
          binding.dispose();
          scheduled = 0;
          for (final region in regions) {
            region
              ..markNeedsPaint()
              ..markNeedsLayout();
          }
        },
        zoneSpecification: ZoneSpecification(
          scheduleMicrotask: (self, parent, zone, task) {
            scheduled++;
            parent.scheduleMicrotask(zone, task);
          },
        ),
      );
      await pumpEventQueue();

      expect(scheduled, 0);
      expect(binding.rootElement, isNull);
      expect(stage.mounted, isFalse);
      expect(box.mounted, isFalse);
      expect(text.mounted, isFalse);
      expect(regions.map((region) => region.owner), everyElement(isNull));
      expect(records, hasLength(1));
      expect(sink.payloads, hasLength(1));
    });
  });
}
