// What a stage shows in place of a part whose build threw.
import 'dart:io';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe, {super.key});
  final Component Function(BuildContext context) describe;
  @override
  Component build(BuildContext context) => describe(context);
}

/// Thrown for its text.
class _Says implements Exception {
  const _Says(this.text);
  final String Function() text;
  @override
  String toString() => text();
}

/// The rows that [stage] shows, without the empty ones.
List<String> _rows(StageElement stage) => [
  for (final row in stage.grid.frontToString().split('\n'))
    if (row.trim() case final text when text.isNotEmpty) text,
];

void main() {
  late RecordingBuildOwner owner;
  late TreeBinding binding;

  setUp(() {
    owner = RecordingBuildOwner();
    binding = TreeBinding(owner: owner);
  });
  tearDown(() => binding.dispose());

  StageElement show(List<Component> children) {
    binding.attachRoot(
      Stage(width: 60, height: 4, sink: RecordingSink(), children: children),
    );
    return binding.rootElement! as StageElement;
  }

  test('a failed part is one line with the context, a colon and the message, '
      'until it builds again', () {
    var fails = true;
    late BuildContext part;
    final stage = show([
      const Text('before'),
      _Part((context) {
        part = context;
        return fails ? throw StateError('no value') : const Text('repaired');
      }),
      const Text('after'),
    ]);
    final report = owner.errors.single;
    expect(report.context, startsWith('building _Part#'));
    expect(_rows(stage), [
      'before',
      '${report.context}: Bad state: no value',
      'after',
    ]);

    fails = false;
    part.markNeedsRebuild();
    binding.pump();
    expect(_rows(stage), ['before', 'repaired', 'after']);
    expect(owner.errors, hasLength(1));
  });

  test('a failed part that a GlobalKey moves from a document to a stage is a '
      'line of text there, beside healthy text', () {
    var moved = false;
    var builds = 0;
    late BuildContext root;
    final painter = ChangePainter();
    final part = _Part((_) {
      builds++;
      throw StateError('no value');
    }, key: GlobalKey());
    binding.attachRoot(
      _Part((context) {
        root = context;
        return Group(
          children: [
            Document(
              painter: painter,
              child: Node(
                'root',
                children: [const Field('good', 1), if (!moved) part],
              ),
            ),
            Stage(
              width: 60,
              height: 4,
              sink: RecordingSink(),
              children: [const Text('healthy'), if (moved) part],
            ),
          ],
        );
      }),
    );
    binding.pump();
    final report = owner.errors.single;
    // The one element of the tree that satisfies [test].
    Element elementWhere(bool Function(Element element) test) {
      final found = <Element>[];
      void walk(Element element) {
        if (test(element)) found.add(element);
        element.visitChildren(walk);
      }

      walk(binding.rootElement!);
      return found.single;
    }

    Element documentElement() =>
        elementWhere((element) => element.component is Document);
    StageElement stageElement() =>
        elementWhere((element) => element is StageElement) as StageElement;
    final document = documentElement();
    final stage = stageElement();

    moved = true;
    root.markNeedsRebuild();
    binding.pump();
    expect(owner.errors, [same(report)]);
    expect(builds, 1);
    expect(documentElement(), same(document));
    expect(stageElement(), same(stage));
    final data = painter.current! as NodeSnapshot;
    expect(data.children.map((child) => child.name), ['good']);
    expect(_rows(stage), ['healthy', '${report.context}: Bad state: no value']);
  });

  test('only the first line of an exception is shown', () {
    final stage = show([_Part((_) => throw StateError('one\ntwo'))]);
    expect(_rows(stage), ['${owner.errors.single.context}: Bad state: one']);
  });

  test('an exception with an empty text shows the context and the colon', () {
    final stage = show([_Part((_) => throw _Says(() => ''))]);
    expect(_rows(stage), ['${owner.errors.single.context}:']);
  });

  test('an exception that cannot say its text is named by its type', () {
    final stage = show([
      const Text('before'),
      _Part((_) => throw _Says(() => throw StateError('no text'))),
    ]);
    expect(_rows(stage), ['before', '${owner.errors.single.context}: _Says']);
  });

  test('the README says so', () {
    final file = File('README.md');
    if (!file.existsSync()) {
      fail('README.md not found: run dart test from packages/typesetting/');
    }
    String folded(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final readme = file.readAsStringSync();
    final paragraph = readme
        .split(RegExp(r'\n\s*\n'))
        .map(folded)
        .singleWhere(
          (text) => text.startsWith('A component whose build throws'),
        );
    expect(
      paragraph,
      allOf(
        contains('one line of text'),
        contains('context'),
        contains('message'),
      ),
    );
    expect(folded(readme), isNot(contains('which draws nothing')));
  });

  test('a report without a context is the message alone', () {
    final stageOwner = StageRenderOwner(
      width: 1,
      height: 1,
      sink: RecordingSink(),
    );
    // The holding element is its only caller.
    // ignore: invalid_use_of_protected_member
    final standIn = stageOwner.buildErrorComponent(
      const TreeErrorDetails(exception: 'message'),
    );
    expect((standIn as Text).content, 'message');
  });
}
