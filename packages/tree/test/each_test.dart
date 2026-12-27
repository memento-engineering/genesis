// Each, which builds one child for each item of a list and gives the same
// component again for an item that is equal. It is imported through the public
// library, so these tests also prove that it is exported.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/document_scene.dart';

/// Two of them with equal fields are equal.
typedef _Item = ({String id, int value});

/// What the components of one test did, by the id of their item.
class _Log {
  final builds = <String, int>{};
  final created = <String>[];
  final disposed = <String>[];
}

/// Shows [item] as a field named by its id, and logs what its state does.
class _Row extends StatefulComponent {
  const _Row(this.item, this.log, {super.key});

  final _Item item;
  final _Log log;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  late final String _id = component.item.id;
  late final _Log _log = component.log;

  @override
  void initState() => _log.created.add(_id);

  @override
  Component build(BuildContext context) {
    _log.builds.update(_id, (count) => count + 1, ifAbsent: () => 1);
    return Field(_id, component.item.value);
  }

  @override
  void dispose() => _log.disposed.add(_id);
}

/// Shows the number provided above it, and counts its builds in [log].
class _Watching extends StatelessComponent {
  const _Watching(this.id, this.log, {super.key});

  final String id;
  final _Log log;

  @override
  Component build(BuildContext context) {
    log.builds.update(id, (count) => count + 1, ifAbsent: () => 1);
    return Field(id, context.watch<int>());
  }
}

/// Shows [item], unless [isBroken] says that its build throws.
class _Breakable extends StatelessComponent {
  const _Breakable(this.item, this.isBroken, {super.key});

  final _Item item;
  final bool Function(String id) isBroken;

  @override
  Component build(BuildContext context) => isBroken(item.id)
      ? throw StateError('broken ${item.id}')
      : Field(item.id, item.value);
}

/// New records in a new list, so that nothing in it is identical to what an
/// earlier call returned.
List<_Item> _itemsOf(Map<String, int> values) => [
  for (final MapEntry(key: id, :value) in values.entries)
    (id: id, value: value),
];

void main() {
  late ChangePainter painter;
  late _Log log;

  // The ids that `builder` was called for, in order.
  late List<String> called;

  // What the next build of the scene hands to Each.
  late List<_Item> items;
  late Object Function(_Item item) keyOf;
  late Component Function(_Item item, Key key) builder;
  Key? key;

  setUp(() {
    painter = ChangePainter();
    log = _Log();
    called = [];
    items = [];
    key = null;
    keyOf = (item) => item.id;
    builder = (item, key) {
      called.add(item.id);
      return _Row(item, log, key: key);
    };
  });

  Component list() => Sequence(
    'list',
    children: [Each<_Item>(items, key: key, keyOf: keyOf, builder: builder)],
  );

  Scene mount() => Scene(() => Document(painter: painter, child: list()));

  Element elementOf(Scene scene, String id) =>
      scene.elementWhere((component) => component.key == ValueKey<Object>(id));

  // The list shows one stand-in and nothing else.
  void expectStandIn() =>
      expect(childrenOf(painter.current!).single.name, startsWith('error-'));

  test('equal items call the builder for none and build no child', () {
    items = _itemsOf({'a': 1, 'b': 2, 'c': 3});
    final scene = mount();
    expect(describe(painter.current), '"list"["a"=1,"b"=2,"c"=3]');
    expect(called, ['a', 'b', 'c']);
    expect(log.builds, {'a': 1, 'b': 1, 'c': 1});

    items = _itemsOf({'a': 1, 'b': 2, 'c': 3});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=1,"b"=2,"c"=3]');
    expect(called, ['a', 'b', 'c']);
    expect(log.builds, {'a': 1, 'b': 1, 'c': 1});
  });

  test('one changed item of 100 builds its own child and no other', () {
    final values = {for (var i = 0; i < 100; i++) 'item $i': i};
    items = _itemsOf(values);
    final scene = mount();
    expect(called, hasLength(100));
    painter.take();
    called.clear();

    items = _itemsOf({...values, 'item 42': -1});
    scene.pump();
    expect(called, ['item 42']);
    expect(log.builds, {for (final id in values.keys) id: 1, 'item 42': 2});
    expect(painter.take().entries, [
      isA<DataValueChanged>()
          .having((change) => change.previousValue, 'previousValue', 42)
          .having((change) => change.value, 'value', -1),
    ]);
  });

  test('an item put at the front mounts one child and keeps the others', () {
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    final a = elementOf(scene, 'a');
    final b = elementOf(scene, 'b');
    painter.take();

    items = _itemsOf({'new': 0, 'a': 1, 'b': 2});
    scene.pump();
    expect(painter.take().entries, [
      isA<DataInserted>()
          .having((change) => change.index, 'index', 0)
          .having((change) => change.datum.name, 'name', 'new'),
    ]);
    expect(elementOf(scene, 'a'), same(a));
    expect(elementOf(scene, 'b'), same(b));
    expect(log.created, ['a', 'b', 'new']);
    expect(log.disposed, isEmpty);
    expect(log.builds, {'a': 1, 'b': 1, 'new': 1});
  });

  test('equal items in a new order show in that order and are kept', () {
    items = _itemsOf({'a': 1, 'b': 2, 'c': 3});
    final scene = mount();
    final before = {
      for (final id in ['a', 'b', 'c']) id: elementOf(scene, id),
    };
    called.clear();

    items = _itemsOf({'c': 3, 'a': 1, 'b': 2});
    scene.pump();
    expect(describe(painter.current), '"list"["c"=3,"a"=1,"b"=2]');
    expect(called, isEmpty);
    expect(log.builds, {'a': 1, 'b': 1, 'c': 1});
    expect(log.disposed, isEmpty);
    for (final MapEntry(key: id, value: element) in before.entries) {
      expect(elementOf(scene, id), same(element));
    }
  });

  test('an item that leaves is unmounted, and built again when it is back', () {
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    final left = elementOf(scene, 'b');
    called.clear();

    items = _itemsOf({'a': 1});
    scene.pump();
    expect(left.mounted, isFalse);
    expect(log.disposed, ['b']);
    expect(describe(painter.current), '"list"["a"=1]');
    expect(called, isEmpty);

    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(called, ['b']);
    expect(elementOf(scene, 'b'), isNot(same(left)));
    expect(log.created, ['a', 'b', 'b']);
    expect(describe(painter.current), '"list"["a"=1,"b"=2]');
  });

  test('two items with one identity throw, and what was kept stays kept', () {
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    called.clear();

    items = [(id: 'a', value: 9), (id: 'b', value: 2), (id: 'b', value: 3)];
    scene.pump();
    expect(
      scene.owner.takeErrors().single.exception,
      isA<ArgumentError>()
          .having((error) => error.invalidValue, 'invalidValue', 'b')
          .having((error) => '$error', 'text', contains(': "b"')),
    );
    expect(called, ['a'], reason: 'the changed item was built by then');
    expectStandIn();

    scene.binding.pump();
    expect(scene.owner.errors, isEmpty);
    expectStandIn();
    called.clear();

    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=1,"b"=2]');
    expect(called, isEmpty);
    expect(scene.owner.errors, isEmpty);

    items = _itemsOf({'a': 1, 'b': 2, 'c': 3});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=1,"b"=2,"c"=3]');
    expect(called, ['c']);
    expect(scene.owner.errors, isEmpty);
  });

  test('a builder that throws leaves what was kept as it was', () {
    final build = builder;
    builder = (item, key) =>
        item.id == 'bad' ? throw StateError('no child') : build(item, key);
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    called.clear();

    items = _itemsOf({'a': 9, 'b': 2, 'bad': 0});
    scene.pump();
    expect(
      scene.owner.takeErrors().single.exception,
      isA<StateError>().having((error) => error.message, 'message', 'no child'),
    );
    expect(called, ['a']);
    expectStandIn();
    called.clear();

    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=1,"b"=2]');
    expect(called, isEmpty);
    expect(scene.owner.errors, isEmpty);
  });

  test('a new builder drops nothing, and a new key on Each does', () {
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    final a = elementOf(scene, 'a');
    final b = elementOf(scene, 'b');
    called.clear();

    builder = (item, key) {
      called.add(item.id);
      return _Row((id: item.id, value: item.value * 10), log, key: key);
    };
    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(called, isEmpty);
    expect(describe(painter.current), '"list"["a"=1,"b"=2]');

    key = const Key('times ten');
    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(called, ['a', 'b']);
    expect(describe(painter.current), '"list"["a"=10,"b"=20]');
    expect(elementOf(scene, 'a'), isNot(same(a)));
    expect(elementOf(scene, 'b'), isNot(same(b)));
  });

  test('a new keyOf that gives the same identities drops nothing', () {
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    final a = elementOf(scene, 'a');
    final b = elementOf(scene, 'b');
    called.clear();

    final asked = <String>[];
    keyOf = (item) {
      asked.add(item.id);
      return item.id;
    };
    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(asked, ['a', 'b'], reason: 'the new function is the one in use');
    expect(called, isEmpty);
    expect(log.builds, {'a': 1, 'b': 1});
    expect(elementOf(scene, 'a'), same(a));
    expect(elementOf(scene, 'b'), same(b));
  });

  test('an empty list shows nothing, before and after it held items', () {
    final scene = mount();
    expect(describe(painter.current), '"list"[]');

    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=1,"b"=2]');
    called.clear();

    items = [];
    scene.pump();
    expect(describe(painter.current), '"list"[]');
    expect(log.disposed, unorderedEquals(['a', 'b']));

    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(called, ['a', 'b'], reason: 'an empty build keeps nothing');
  });

  test('a kept child is built when a value it watches changes', () {
    var provided = 1;
    builder = (item, key) {
      called.add(item.id);
      return _Watching(item.id, log, key: key);
    };
    items = _itemsOf({'a': 0});
    final scene = Scene(
      () => Provider<int>.value(
        value: provided,
        child: Document(painter: painter, child: list()),
      ),
    );
    expect(describe(painter.current), '"list"["a"=1]');

    provided = 2;
    items = _itemsOf({'a': 0});
    scene.pump();
    expect(describe(painter.current), '"list"["a"=2]');
    expect(log.builds, {'a': 2});
    expect(called, ['a']);
  });

  test('a child that threw keeps its stand-in until its item changes', () {
    String? broken = 'a';
    builder = (item, key) => _Breakable(item, (id) => id == broken, key: key);
    items = _itemsOf({'a': 1, 'b': 2});
    final scene = mount();
    final sibling = elementOf(scene, 'b');
    void expectStandInBesideB() {
      final shown = childrenOf(painter.current!);
      expect(shown, hasLength(2));
      expect(shown.first.name, startsWith('error-'));
      expect(describe(shown.last), '"b"=2');
      expect(elementOf(scene, 'b'), same(sibling));
    }

    expect(
      scene.owner.takeErrors().single.exception,
      isA<StateError>().having((error) => error.message, 'message', 'broken a'),
    );
    expectStandInBesideB();

    broken = null;
    items = _itemsOf({'a': 1, 'b': 2});
    scene.pump();
    expect(scene.owner.errors, isEmpty);
    expectStandInBesideB();

    items = _itemsOf({'a': 3, 'b': 2});
    scene.pump();
    expect(scene.owner.errors, isEmpty);
    expect(describe(painter.current), '"list"["a"=3,"b"=2]');
    expect(elementOf(scene, 'b'), same(sibling));
  });
}
