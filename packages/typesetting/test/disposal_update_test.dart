import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// Shows [initial] until its state is told to show something else.
class _Host extends StatefulComponent {
  const _Host(this.initial, this.onCreate, {this.onDispose});
  final Component initial;
  final void Function(_HostState state) onCreate;
  final void Function()? onDispose;
  @override
  State<_Host> createState() {
    final state = _HostState();
    onCreate(state);
    return state;
  }
}

class _HostState extends State<_Host> {
  Component? _shown;
  void show(Component next) => setState(() => _shown = next);
  @override
  Component build(BuildContext context) => _shown ?? component.initial;
  @override
  void dispose() => component.onDispose?.call();
}

/// Provides [value] to a child that is the same instance in every build.
class _Provide extends StatefulComponent {
  const _Provide(this.value);
  final String value;
  @override
  State<_Provide> createState() => _ProvideState();
}

class _ProvideState extends State<_Provide> {
  @override
  Component build(BuildContext context) =>
      InheritedComponent<String>(value: component.value, child: const _Read());
}

class _Read extends StatelessComponent {
  const _Read();
  @override
  Component build(BuildContext context) =>
      Text(context.dependOnInheritedValueOfExactType<String>()!);
}

Element _provider(Element root) {
  late Element found;
  void walk(Element e) {
    if (e.component is _Provide) found = e;
    e.visitChildren(walk);
  }

  walk(root);
  return found;
}

void main() {
  test('what a direct update made in a disposal leaves dirty is drawn, and so '
      'are later state changes', () async {
    late _HostState h;
    late _HostState other;
    late final StageElement stage;
    stage =
        BuildOwner().mountRoot(
              Stage(
                width: 20,
                height: 4,
                sink: RecordingSink(),
                children: [
                  const _Provide('one'),
                  _Host(
                    _Host(
                      const Text('child'),
                      (_) {},
                      onDispose: () =>
                          _provider(stage).update(const _Provide('two')),
                    ),
                    (s) => h = s,
                  ),
                  _Host(const Text('other'), (s) => other = s),
                ],
              ),
            )
            as StageElement;
    await pumpEventQueue();
    h.show(const Text('gone'));
    await pumpEventQueue();
    final afterDisposal = stage.grid.frontToString();
    other.show(const Text('later'));
    await pumpEventQueue();
    expect(afterDisposal, contains('two'));
    expect(stage.grid.frontToString(), contains('later'));
  });
}
