// Guards the layering of the render tree: the spine knows nothing of it, the
// main library does not export it, and no build can reach a render object.
import 'dart:io';

import 'package:genesis_tree/src/element.dart' show SettlesAfterMove;
import 'package:test/test.dart';

import 'src/fixtures.dart';

String _source(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('$path not found: run dart test from packages/tree/');
  }
  return file.readAsStringSync();
}

/// The paths a file imports or exports, as written.
List<String> _directives(String path, {String keyword = 'import'}) => [
  for (final match in RegExp(
    '^$keyword\\s+[\'"]([^\'"]+)[\'"]',
    multiLine: true,
  ).allMatches(_source(path)))
    match[1]!,
];

const _renderFiles = {
  'render_tree.dart',
  'data_renderer.dart',
  'data_painters.dart',
  'change_painter.dart',
  'json_data.dart',
  'json_patch_formatter.dart',
};

bool _isRender(String directive) =>
    _renderFiles.contains(directive.split('/').last) ||
    directive.endsWith('rendering.dart') ||
    directive.endsWith('data.dart');

void main() {
  test('element.dart and build_owner.dart import neither the render tree, '
      'the data renderer nor the binding', () {
    for (final file in ['lib/src/element.dart', 'lib/src/build_owner.dart']) {
      final imports = _directives(file);
      expect(imports, isNotEmpty, reason: file);
      expect(imports.where(_isRender), isEmpty, reason: file);
      expect(
        imports.where((path) => path.endsWith('binding.dart')),
        isEmpty,
        reason: file,
      );
    }
  });

  test('Element has no step of its own for what a move unsettles', () {
    expect(const Leaf('x').createElement(), isNot(isA<SettlesAfterMove>()));
    expect(const Bomb().createElement(), isA<SettlesAfterMove>());
    final hidden = RegExp(
      r"export 'src/element\.dart'\s+hide\s+([^;]+);",
    ).firstMatch(_source('lib/genesis_tree.dart'));
    expect(hidden, isNotNull);
    expect(
      hidden![1]!.split(',').map((name) => name.trim()),
      contains('SettlesAfterMove'),
    );
  });

  test('only the binding, the holding element and the renderers import the '
      'render tree', () {
    const allowed = {'binding.dart', 'holding_element.dart', ..._renderFiles};
    final importers = <String>[];
    for (final file in Directory('lib/src').listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final name = file.uri.pathSegments.last;
      if (allowed.contains(name)) continue;
      if (_directives(file.path).any(_isRender)) importers.add(name);
    }
    expect(importers, isEmpty);
  });

  test('the main library exports the binding and neither render library', () {
    final exports = _directives('lib/genesis_tree.dart', keyword: 'export');
    expect(exports, contains('src/binding.dart'));
    expect(exports.where(_isRender), isEmpty);
  });

  test('rendering.dart exports the four base types and nothing else', () {
    final source = _source('lib/rendering.dart');
    final shown = RegExp(
      r"export 'src/render_tree\.dart'\s+show\s+([^;]+);",
    ).firstMatch(source);
    expect(shown, isNotNull);
    final names = shown![1]!.split(',').map((name) => name.trim()).toSet();
    expect(names, {
      'RenderComponent',
      'RenderElement',
      'RenderObject',
      'RenderOwner',
    });
    expect(_directives('lib/rendering.dart', keyword: 'export'), hasLength(1));
  });

  test('data.dart does not export the owner of a document', () {
    expect(
      _source('lib/data.dart'),
      contains("export 'src/data_renderer.dart' hide DocumentOwner;"),
    );
    final exporters = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (_directives(
            file.path,
            keyword: 'export',
          ).any((path) => path.endsWith('data_renderer.dart')))
            file.uri.pathSegments.last,
    ];
    expect(exporters, ['data.dart']);
  });

  test('iterable_changes.dart imports no file of the package', () {
    final imports = _directives('lib/src/iterable_changes.dart');
    expect(imports, everyElement(startsWith('dart:')));
  });

  test('json_patch_formatter.dart reads the changes and never the tree', () {
    expect(_directives('lib/src/json_patch_formatter.dart'), [
      'dart:convert',
      'change_painter.dart',
      'json_pointer.dart',
    ]);
  });

  test('data.dart exports neither the pointer nor the value rule', () {
    final exports = _directives('lib/data.dart', keyword: 'export');
    expect(exports, contains('src/change_painter.dart'));
    expect(exports, contains('src/iterable_changes.dart'));
    expect(exports, isNot(contains('src/json_pointer.dart')));
    expect(exports, isNot(contains('src/written_alike.dart')));
  });

  test('only data.dart exports json_data.dart', () {
    final exporters = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (_directives(
            file.path,
            keyword: 'export',
          ).any((path) => path.endsWith('json_data.dart')))
            file.uri.pathSegments.last,
    ];
    expect(exporters, ['data.dart']);
  });

  test('the README and the comment of data.dart name JsonData', () {
    expect(_source('README.md'), contains('| `JsonData(name, value)` |'));
    final comment = _source('lib/data.dart').split('\nlibrary;').first;
    expect(comment, contains('[JsonData]'));
  });

  test('no library file declares a Report or a Formatter', () {
    final declaration = RegExp(
      r'\b(class|mixin|enum|typedef|extension type)\s+(Report|Formatter)\b',
    );
    final sources = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart')) file.path,
    ];
    expect(sources, contains(endsWith('data_painters.dart')));
    for (final path in sources) {
      expect(_source(path), isNot(contains(declaration)), reason: path);
    }
  });

  test('BuildContext names no render object', () {
    expect(_source('lib/src/build_context.dart'), isNot(contains('Render')));
  });

  test('RenderElement.renderObject is protected', () {
    expect(
      _source('lib/src/render_tree.dart'),
      matches(RegExp(r'@protected\s+RenderObject get renderObject\b')),
    );
  });
}
