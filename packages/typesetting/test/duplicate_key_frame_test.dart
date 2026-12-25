import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

class _Live extends StatefulComponent {
  const _Live(this.onState, this.builder);

  final void Function(_LiveState state) onState;
  final Component Function(int n) builder;

  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  int n = 0;

  void set(int value) => setState(() => n = value);

  @override
  void initState() {
    super.initState();
    component.onState(this);
  }

  @override
  Component build(BuildContext context) => component.builder(n);
}

void main() {
  test('two keys that one frame leaves at two places are both named without '
      'waiting for an unrelated setState', () async {
    const k = GlobalValueKey<Object>('first');
    const k2 = GlobalValueKey<Object>('second');
    late _LiveState a;
    late _LiveState c;
    late StageElement stage;
    final errors = <Object>[];
    await runZonedGuarded(() async {
      stage =
          BuildOwner().mountRoot(
                Stage(
                  width: 20,
                  height: 10,
                  sink: RecordingSink(),
                  children: [
                    const Box(
                      title: 'A',
                      children: [
                        Text('x', key: k),
                        Text('y', key: k2),
                      ],
                    ),
                    _Live(
                      (s) => a = s,
                      (n) => n == 0
                          ? const Text('a')
                          : const Box(
                              title: 'B',
                              children: [
                                Text('x', key: k),
                                Text('y', key: k2),
                              ],
                            ),
                    ),
                    _Live((s) => c = s, (n) => Text('c$n')),
                  ],
                ),
              )
              as StageElement;
      await pumpEventQueue();
      a.set(1);
      await pumpEventQueue();
    }, (error, _) => errors.add(error));

    final named = errors.join('\n');
    expect(named, contains('first'));
    expect(named, contains('second'));

    // The unrelated frame is drawn, not spent on the report.
    errors.clear();
    c.set(51);
    await pumpEventQueue();
    expect(errors, isEmpty);
    expect(stage.grid.frontToString(), contains('c51'));
  });
}
