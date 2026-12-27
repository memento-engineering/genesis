// Fragment, the multi-child component with no meaning of its own: what its
// children show stands where the fragment stands, and an empty one shows
// nothing. It is imported through the public library, so these tests also
// prove that it is exported.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/document_scene.dart';

/// Builds to [shown].
class _Shows extends StatelessComponent {
  const _Shows(this.shown);

  final Component shown;

  @override
  Component build(BuildContext context) => shown;
}

/// Shows a field called [name], and adds it to [created] for each state made.
class _Counted extends StatefulComponent {
  const _Counted(this.name, this.created, {super.key});

  final String name;
  final List<String> created;

  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() => component.created.add(component.name);

  @override
  Component build(BuildContext context) => Field(component.name, 0);
}

void main() {
  late ChangePainter painter;

  setUp(() => painter = ChangePainter());

  List<String> shownNames() => [
    for (final datum in childrenOf(painter.current!)) datum.name,
  ];

  test('an empty fragment shows nothing, and nothing is reported', () {
    final scene = Scene(
      () => Document(painter: painter, child: const _Shows(Fragment())),
    );
    expect(painter.current, isNull);
    expect(scene.owner.errors, isEmpty);

    scene.pump();
    expect(painter.current, isNull);
    expect(scene.owner.errors, isEmpty);
  });

  test('several children show in order between the siblings', () {
    Scene(
      () => Document(
        painter: painter,
        child: const Node(
          'top',
          children: [
            Field('first', 0),
            _Shows(Fragment(children: [Field('a', 1), Field('b', 2)])),
            Field('last', 3),
          ],
        ),
      ),
    );
    expect(shownNames(), ['first', 'a', 'b', 'last']);
  });

  test('a child that comes is one insert, and one that goes one removal', () {
    var isShown = false;
    final scene = Scene(
      () => Document(
        painter: painter,
        child: Node(
          'top',
          children: [
            const Field('first', 0),
            _Shows(Fragment(children: [if (isShown) const Field('a', 1)])),
            const Field('last', 3),
          ],
        ),
      ),
    );
    painter.take();

    isShown = true;
    scene.pump();
    expect(painter.take().entries, [
      isA<DataInserted>()
          .having((change) => change.index, 'index', 1)
          .having((change) => change.datum.name, 'name', 'a'),
    ]);

    isShown = false;
    scene.pump();
    expect(painter.take().entries, [
      isA<DataRemoved>()
          .having((change) => change.index, 'index', 1)
          .having((change) => change.datum.name, 'name', 'a'),
    ]);
  });

  test('keyed children that change order keep their elements and states', () {
    var names = ['a', 'b', 'c'];
    final created = <String>[];
    final scene = Scene(
      () => Document(
        painter: painter,
        child: Node(
          'top',
          children: [
            Fragment(
              children: [
                for (final name in names)
                  _Counted(name, created, key: ValueKey(name)),
              ],
            ),
          ],
        ),
      ),
    );
    Element elementOf(String name) =>
        scene.elementWhere((component) => component.key == ValueKey(name));
    final before = {for (final name in names) name: elementOf(name)};
    expect(shownNames(), ['a', 'b', 'c']);

    names = ['c', 'a', 'b'];
    scene.pump();
    expect(shownNames(), ['c', 'a', 'b']);
    for (final MapEntry(key: name, value: element) in before.entries) {
      expect(elementOf(name), same(element), reason: name);
    }
    expect(created, ['a', 'b', 'c']);
  });

  test('a fragment and another container kind replace one another', () {
    var isFragment = true;
    final scene = Scene(
      () => Document(
        painter: painter,
        child: Node(
          'top',
          children: [
            if (isFragment)
              const Fragment(children: [Field('a', 1)])
            else
              const Group([Field('a', 1)]),
          ],
        ),
      ),
    );
    final fragment = scene.elementWhere((component) => component is Fragment);

    isFragment = false;
    scene.pump();
    final group = scene.elementWhere((component) => component is Group);
    expect(group, isNot(same(fragment)));
    expect(fragment.mounted, isFalse);

    isFragment = true;
    scene.pump();
    expect(
      scene.elementWhere((component) => component is Fragment),
      isNot(same(group)),
    );
    expect(group.mounted, isFalse);
  });

  test('a document refuses a fragment that shows two data at its top', () {
    var children = const <Component>[];
    final scene = Scene(
      () => Document(
        painter: painter,
        child: Fragment(children: children),
      ),
    );

    children = const [Field('a', 1), Field('b', 2)];
    scene.pump();
    final report = scene.owner.takeErrors().single;
    expect(
      report.exception,
      isA<StateError>().having(
        (error) => error.message,
        'message',
        startsWith('A Document shows one data tree, and its child shows 2'),
      ),
    );
    expect(report.context, startsWith('running the paint step of'));
    expect(painter.current, isNull);
  });
}
