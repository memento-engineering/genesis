// Guards what a stage shows when a build throws part way through a frame or a
// direct update: what was reconciled beside the failed build is shown in the
// same frame.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A component driven from outside through its state.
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

/// Shows `ok`, or throws from its build when [fail] is set.
class _Bomb extends StatelessComponent {
  const _Bomb(this.fail);

  final bool fail;

  @override
  Component build(BuildContext context) =>
      fail ? throw StateError('build') : const Text('ok');
}

/// A list of children with no render object of its own.
class _Group extends MultiChildComponent {
  const _Group(List<Component> children) : super(children: children);
}

/// A stage holding two keyed Texts in a [_Group], then [liveBox], then a
/// [_Bomb]. [flip] swaps the two Texts. With [boxed], all of it is inside a
/// [Box].
Stage _reorderScene({
  required Component liveBox,
  required bool flip,
  required bool fail,
  required bool boxed,
  required void Function(FrameRecord frame) onFrame,
}) {
  const a = Text('a', key: ValueKey('a'));
  const b = Text('b', key: ValueKey('b'));
  final children = [
    _Group(flip ? const [b, a] : const [a, b]),
    liveBox,
    _Bomb(fail),
  ];
  return Stage(
    width: 12,
    height: 8,
    sink: RecordingSink(),
    onFrame: onFrame,
    children: boxed ? [Box(title: '', children: children)] : children,
  );
}

/// The text of each row that [stage] shows, without the borders of its boxes
/// and without the empty rows. The line of a stand-in is given as far as it
/// fits inside a box.
List<String> _rows(StageElement stage) => [
  for (final row in stage.grid.frontToString().split('\n'))
    if (row.replaceAll(RegExp('[│┌┐└┘─]'), '').trim() case final text
        when text.isNotEmpty)
      text.startsWith('building') ? 'building' : text,
];

void main() {
  group('a direct update of a stage in which a build throws after a '
      'reorder', () {
    for (final (where, boxed) in [
      ('directly in the stage', false),
      ('inside a Box', true),
    ]) {
      test('shows the new order in the next frame, for children '
          '$where', () async {
        late _LiveState live;
        final records = <FrameRecord>[];
        // The same instance in both scenes, so the update leaves it alone.
        final liveBox = Box(
          title: '',
          children: [_Live((s) => live = s, (n) => Text('n$n'))],
        );
        final owner = RecordingBuildOwner();
        final binding = TreeBinding(owner: owner)
          ..attachRoot(
            _reorderScene(
              liveBox: liveBox,
              flip: false,
              fail: false,
              boxed: boxed,
              onFrame: records.add,
            ),
          );
        addTearDown(binding.dispose);
        final stage = binding.rootElement! as StageElement;
        String order() => _rows(stage).join(' ');
        expect(order(), 'a b n0 ok');

        stage.update(
          _reorderScene(
            liveBox: liveBox,
            flip: true,
            fail: true,
            boxed: boxed,
            onFrame: records.add,
          ),
        );
        expect(records, hasLength(1));
        await pumpEventQueue();
        expect(owner.errors.single.exception, isA<StateError>());
        // The stand-in is one line, in the place of the failed child.
        expect(order(), 'b a n0 building');
        expect(records, hasLength(2));

        live.set(1);
        await pumpEventQueue();

        expect(order(), 'b a n1 building');
        expect(records, hasLength(3));
        expect(stage.lastFrame!.repainted, hasLength(1));
      });
    }
  });

  group('a frame in which a build throws', () {
    test('shows a Box above the failed build with its new title', () async {
      late _LiveState box;
      late _LiveState other;
      final owner = RecordingBuildOwner();
      final binding = TreeBinding(owner: owner)
        ..attachRoot(
          Stage(
            width: 20,
            height: 5,
            sink: RecordingSink(),
            children: [
              _Live(
                (s) => box = s,
                (n) => Box(title: 'title$n', children: [_Bomb(n == 1)]),
              ),
              _Live((s) => other = s, (n) => Text('other$n', key: ValueKey(n))),
            ],
          ),
        );
      addTearDown(binding.dispose);
      final stage = binding.rootElement! as StageElement;
      await pumpEventQueue();

      // The box gets 'title1' and the build beneath it throws.
      box.set(1);
      await pumpEventQueue();
      expect(owner.errors.map((e) => '${e.exception}'), ['Bad state: build']);
      expect(stage.grid.frontToString(), contains('title1'));
      expect(stage.grid.frontToString(), isNot(contains('ok')));

      // The next frame replaces a region of the stage, so the whole stage is
      // painted again.
      other.set(1);
      await pumpEventQueue();

      final shown = stage.grid.frontToString();
      expect(owner.errors, hasLength(1));
      expect(shown, contains('other1'));
      expect(shown, contains('title1'));
    });
  });
}
