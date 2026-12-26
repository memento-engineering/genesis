import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

final class _DiagnosticLeaf extends Component {
  const _DiagnosticLeaf(this.label, {super.key});
  final String label;

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty.string(
        name: 'label',
        level: DiagnosticsLevel.info,
        value: label,
      ),
    );
  }

  @override
  Element createElement() => _DiagnosticLeafElement(this);
}

final class _DiagnosticLeafElement extends Element {
  _DiagnosticLeafElement(super.component);
}

final class _DiagnosticNode extends MultiChildComponent {
  const _DiagnosticNode(this.name, {super.children});
  final String name;

  @override
  void debugFillProperties(DiagnosticsBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty.string(
        name: 'name',
        level: DiagnosticsLevel.info,
        value: name,
      ),
    );
  }
}

enum _Mode { idle }

void main() {
  test(
    'Component describes its concrete type, optional key, and subclass fields',
    () {
      expect(
        const _DiagnosticLeaf('plain').toStringDeep(),
        '_DiagnosticLeaf\n'
        '  componentType: _DiagnosticLeaf (info)\n'
        '  label: plain (info)\n',
      );
      expect(
        const _DiagnosticLeaf(
          'keyed',
          key: ValueKey<String>('leaf-key'),
        ).toStringDeep(),
        '_DiagnosticLeaf\n'
        '  componentType: _DiagnosticLeaf (info)\n'
        "  key: [ValueKey<String> <'leaf-key'>] (info)\n"
        '  label: keyed (info)\n',
      );
    },
  );

  test('Node and Sequence describe their name', () {
    expect(
      const Node('station').toStringDeep(),
      'Node\n'
      '  componentType: Node (info)\n'
      '  name: station (info)\n',
    );
    expect(
      const Sequence('steps').toStringDeep(),
      'Sequence\n'
      '  componentType: Sequence (info)\n'
      '  name: steps (info)\n',
    );
  });

  test('Field describes its name and any value, also one it refuses', () {
    DiagnosticsProperty valueOf(Object? value) {
      final properties = DiagnosticsBuilder();
      Field('f', value).debugFillProperties(properties);
      return properties.properties.last;
    }

    const level = DiagnosticsLevel.info;
    final described = <(Object?, DiagnosticsProperty, String)>[
      (
        'text',
        const DiagnosticsProperty.string(
          name: 'value',
          level: level,
          value: 'text',
        ),
        'text',
      ),
      (
        7,
        const DiagnosticsProperty.int(name: 'value', level: level, value: 7),
        '7',
      ),
      (
        2.5,
        const DiagnosticsProperty.double(
          name: 'value',
          level: level,
          value: 2.5,
        ),
        '2.5',
      ),
      (
        true,
        const DiagnosticsProperty.flag(
          name: 'value',
          level: level,
          value: true,
        ),
        'true',
      ),
      (
        null,
        const DiagnosticsProperty.string(
          name: 'value',
          level: level,
          value: 'null',
        ),
        'null',
      ),
      (
        _Mode.idle,
        const DiagnosticsProperty.enumValue(
          name: 'value',
          level: level,
          value: 'idle',
          enumType: '_Mode',
        ),
        'idle',
      ),
      (
        [1, 2],
        const DiagnosticsProperty.string(
          name: 'value',
          level: level,
          value: '[1, 2]',
        ),
        '[1, 2]',
      ),
    ];
    for (final (value, property, written) in described) {
      expect(valueOf(value), property, reason: '$value');
      expect(
        Field('f', value).toStringDeep(),
        allOf(
          contains('  name: f (info)\n'),
          matches(
            RegExp('  value: .*${RegExp.escape(written)}.* \\(info\\)\n'),
          ),
        ),
      );
    }
  });

  test('unmounted Element diagnostics do not read elementId', () {
    final element = const _DiagnosticLeaf('detached').createElement();
    expect(
      element.toStringDeep(),
      '_DiagnosticLeafElement\n'
      '  componentType: _DiagnosticLeaf (info)\n'
      '  label: detached (info)\n'
      '  mounted: false (info)\n'
      '  dirty: false (info)\n',
    );
  });

  test('mounted Element renders its ordered diagnostic subtree', () {
    final owner = BuildOwner();
    addTearDown(owner.dispose);
    final root = owner.mountRoot(
      const _DiagnosticNode(
        'root',
        children: [
          _DiagnosticLeaf('first'),
          _DiagnosticNode('nested', children: [_DiagnosticLeaf('deep')]),
        ],
      ),
    );
    expect(
      root.toStringDeep(),
      'MultiChildElement\n'
      '  componentType: _DiagnosticNode (info)\n'
      '  name: root (info)\n'
      '  mounted: true (info)\n'
      '  dirty: false (info)\n'
      '  elementId: 0 (info)\n'
      '  _DiagnosticLeafElement\n'
      '    componentType: _DiagnosticLeaf (info)\n'
      '    label: first (info)\n'
      '    mounted: true (info)\n'
      '    dirty: false (info)\n'
      '    elementId: 1 (info)\n'
      '  MultiChildElement\n'
      '    componentType: _DiagnosticNode (info)\n'
      '    name: nested (info)\n'
      '    mounted: true (info)\n'
      '    dirty: false (info)\n'
      '    elementId: 2 (info)\n'
      '    _DiagnosticLeafElement\n'
      '      componentType: _DiagnosticLeaf (info)\n'
      '      label: deep (info)\n'
      '      mounted: true (info)\n'
      '      dirty: false (info)\n'
      '      elementId: 3 (info)\n',
    );
  });
}
