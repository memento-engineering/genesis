import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Lets a test rebuild the [Host] that holds it.
class Signal {
  void Function()? _rebuild;

  void rebuild() => _rebuild!();
}

class Host extends StatefulComponent {
  const Host(this.signal, this.builder, {super.key});

  final Signal signal;
  final Component Function() builder;

  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  @override
  void initState() {
    component.signal._rebuild = () => setState(() {});
  }

  @override
  Component build(BuildContext context) => component.builder();
}

class Wrap extends StatelessComponent {
  const Wrap(this.child, {super.key});

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

class Group extends MultiChildComponent {
  const Group(List<Component> children) : super(children: children);
}

/// Keeps what a document handed its [painter] in every paint.
class Paints {
  final List<DataPaintingContext> contexts = [];

  late final DataPainter painter = RecordingPainter(contexts.add);

  /// The root of each paint, none of which was of a document that shows
  /// nothing.
  List<RenderData> get roots => [for (final context in contexts) context.root!];

  int get count => contexts.length;

  String get last => describe(roots.last);
}

enum Colour { red, green }

String describe(RenderData data) => switch (data) {
  RenderNode() => '${data.name}{${data.children.map(describe).join(',')}}',
  RenderSequence() => '${data.name}[${data.children.map(describe).join(',')}]',
  RenderField() => '${data.name}=${data.value}',
};

/// Mounts [component] on a binding that is disposed when the test ends.
TreeBinding mount(Component component) {
  final binding = TreeBinding();
  addTearDown(binding.dispose);
  binding.attachRoot(component);
  return binding;
}

void main() {
  group('when a document paints', () {
    test('it paints once for the first frame', () {
      final paints = Paints();
      final binding = mount(
        Document(painter: paints.painter, child: const Field('a', 1)),
      );

      expect(paints.count, 1);
      expect(paints.last, 'a=1');

      binding.pump();

      expect(paints.count, 1);
    });

    test('it paints once for a changed field value', () {
      final paints = Paints();
      final signal = Signal();
      var value = 1;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(signal, () => Node('n', children: [Field('a', value)])),
        ),
      );

      value = 2;
      signal.rebuild();
      binding.pump();
      binding.pump();

      expect(paints.count, 2);
      expect(paints.last, 'n{a=2}');
    });

    test('it paints once for a changed name of a field, node or sequence', () {
      final paints = Paints();
      final signal = Signal();
      var field = 'a';
      var node = 'n';
      var sequence = 's';
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            () => Node(
              node,
              children: [
                Sequence(sequence, children: [Field(field, 1)]),
              ],
            ),
          ),
        ),
      );

      field = 'b';
      signal.rebuild();
      binding.pump();
      expect(paints.count, 2);
      expect(paints.last, 'n{s[b=1]}');

      sequence = 't';
      signal.rebuild();
      binding.pump();
      expect(paints.count, 3);
      expect(paints.last, 'n{t[b=1]}');

      node = 'm';
      signal.rebuild();
      binding.pump();
      expect(paints.count, 4);
      expect(paints.last, 'm{t[b=1]}');
    });

    test('it paints once for a child added, removed or reordered', () {
      final paints = Paints();
      final signal = Signal();
      var names = ['a'];
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Node(
            'n',
            children: [
              Host(
                signal,
                () => Group([
                  for (final name in names) Field(name, 0, key: ValueKey(name)),
                ]),
              ),
            ],
          ),
        ),
      );

      names = ['a', 'b'];
      signal.rebuild();
      binding.pump();
      expect(paints.count, 2);
      expect(paints.last, 'n{a=0,b=0}');

      names = ['b', 'a'];
      signal.rebuild();
      binding.pump();
      expect(paints.count, 3);
      expect(paints.last, 'n{b=0,a=0}');

      names = ['b'];
      signal.rebuild();
      binding.pump();
      expect(paints.count, 4);
      expect(paints.last, 'n{b=0}');
    });

    test('it does not paint for a frame with nothing dirty', () {
      final paints = Paints();
      final binding = mount(
        Document(
          painter: paints.painter,
          child: const Node('n', children: [Field('a', 1)]),
        ),
      );

      binding.pump();
      binding.pump();

      expect(paints.count, 1);
    });

    test('it does not paint for a rebuild that gives equal data', () {
      final paints = Paints();
      final signal = Signal();
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            // Not const, so that every build updates every object.
            () => Node(
              'n',
              children: [
                Wrap(Field('null', null)),
                Field('text', 'x'),
                Field('colour', Colour.red),
                Sequence('s', children: [Field('d', 1.5)]),
              ],
            ),
          ),
        ),
      );

      signal.rebuild();
      binding.pump();
      signal.rebuild();
      binding.pump();

      expect(paints.count, 1);
    });

    test('it does not paint for a rebuild of a field that still holds NaN', () {
      final paints = Paints();
      final signal = Signal();
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(signal, () => Field('ratio', double.nan)),
        ),
      );

      signal.rebuild();
      binding.pump();

      expect(paints.count, 1);
    });
  });

  group('the order of children', () {
    Component stepsOf(Signal signal, List<String> Function() names) => Host(
      signal,
      () => Group([
        for (final name in names()) Wrap(Field(name, 0), key: ValueKey(name)),
      ]),
    );

    test('is component order through stateless and stateful components', () {
      final paints = Paints();
      mount(
        Document(
          painter: paints.painter,
          child: Node(
            'n',
            children: [
              const Field('a', 0),
              Wrap(Host(Signal(), () => const Field('b', 0))),
              Group([
                const Field('c', 0),
                Wrap(
                  Sequence(
                    's',
                    children: [
                      Host(Signal(), () => const Field('d', 0)),
                      const Wrap(Field('e', 0)),
                      const Field('f', 0),
                    ],
                  ),
                ),
              ]),
              const Field('g', 0),
            ],
          ),
        ),
      );

      expect(paints.last, 'n{a=0,b=0,c=0,s[d=0,e=0,f=0],g=0}');
    });

    test('follows a keyed reorder beneath a node and a sequence', () {
      final paints = Paints();
      final node = Signal();
      final sequence = Signal();
      var names = ['a', 'b', 'c'];
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Node(
            'n',
            children: [
              stepsOf(node, () => names),
              Sequence('s', children: [stepsOf(sequence, () => names)]),
              const Field('z', 0),
            ],
          ),
        ),
      );
      final before = (paints.roots.last as RenderNode).children.toList();

      names = ['c', 'a', 'b'];
      node.rebuild();
      sequence.rebuild();
      binding.pump();

      expect(paints.last, 'n{c=0,a=0,b=0,s[c=0,a=0,b=0],z=0}');
      final after = (paints.roots.last as RenderNode).children;
      expect(after[0], same(before[2]));
      expect(after[1], same(before[0]));
      expect(after[2], same(before[1]));
    });

    test('follows a reorder of the keyed components a node declares', () {
      final paints = Paints();
      final signal = Signal();
      var names = ['a', 'b'];
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            () => Node(
              'n',
              children: [
                for (final name in names) Field(name, 0, key: ValueKey(name)),
              ],
            ),
          ),
        ),
      );

      final before = (paints.roots.last as RenderNode).children.toList();

      names = ['b', 'a'];
      signal.rebuild();
      binding.pump();

      expect(paints.last, 'n{b=0,a=0}');
      final after = (paints.roots.last as RenderNode).children;
      expect(after[0], same(before[1]));
      expect(after[1], same(before[0]));
    });
  });

  group('what a field shows', () {
    final shown = <String, (Object?, Object?)>{
      'null': (null, null),
      'a bool': (true, true),
      'an int': (7, 7),
      'a double': (2.5, 2.5),
      'a string': ('text', 'text'),
      'an enum by its name': (Colour.green, 'green'),
    };
    for (final MapEntry(key: what, value: (given, expected)) in shown.entries) {
      test('is $what', () {
        final paints = Paints();
        mount(Document(painter: paints.painter, child: Field('a', given)));

        final field = paints.roots.single as RenderField;
        expect(field.value, expected);
        expect(field.value.runtimeType, expected.runtimeType);
        expect(field.children, isEmpty);
      });
    }

    final refused = <String, Object>{
      'a list': <int>[1],
      'a date': DateTime.utc(2000),
    };
    for (final MapEntry(key: what, value: bad) in refused.entries) {
      test('refuses $what when it mounts', () {
        final paints = Paints();
        final binding = TreeBinding();
        addTearDown(binding.dispose);

        expect(
          () => binding.attachRoot(
            Document(painter: paints.painter, child: Field('a', bad)),
          ),
          throwsArgumentError,
        );
        expect(paints.count, 0);
      });

      test('refuses $what when it is updated to one', () {
        final paints = Paints();
        final signal = Signal();
        Object value = 1;
        final binding = TreeBinding(owner: RecordingBuildOwner());
        addTearDown(binding.dispose);
        binding.attachRoot(
          Document(
            painter: paints.painter,
            child: Host(signal, () => Node('n', children: [Field('a', value)])),
          ),
        );
        expect(paints.last, 'n{a=1}');

        // The host holds the refusal, so a stand-in is in place of its child.
        value = bad;
        signal.rebuild();
        expect(reportedBy(binding, binding.pump), [isArgumentError]);
        expect(paints.count, 2);
        expect(
          describe(paints.contexts.last.root!),
          allOf(
            startsWith('error-1{message=Invalid argument'),
            matches(r'context=building Host#\d+\}$'),
          ),
        );

        value = 2;
        signal.rebuild();
        binding.pump();
        expect(paints.count, 3);
        expect(describe(paints.contexts.last.root!), 'n{a=2}');
      });
    }

    test('is a double after an int of the same amount is replaced by one', () {
      final paints = Paints();
      final signal = Signal();
      num value = 1;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(signal, () => Field('a', value)),
        ),
      );

      value = 1.0;
      signal.rebuild();
      binding.pump();

      expect((paints.roots.last as RenderField).value, isA<double>());
      expect(paints.count, 2);
    });

    test('is updated on the same object when its value or name changes', () {
      final paints = Paints();
      final signal = Signal();
      var name = 'a';
      Object? value = 1;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(signal, () => Field(name, value)),
        ),
      );
      final first = paints.roots.single as RenderField;

      value = 'two';
      signal.rebuild();
      binding.pump();
      expect(paints.roots.last, same(first));
      expect(first.value, 'two');

      name = 'b';
      signal.rebuild();
      binding.pump();
      expect(paints.roots.last, same(first));
      expect(first.name, 'b');

      value = null;
      signal.rebuild();
      binding.pump();
      expect(paints.roots.last, same(first));
      expect(first.value, isNull);
      expect(paints.count, 4);
    });

    test('is updated on the same object when the node above it is given '
        'another value for a keyed field', () {
      final paints = Paints();
      final signal = Signal();
      var value = 1;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            () => Node(
              'reading',
              children: [Field('a', value, key: const ValueKey('ka'))],
            ),
          ),
        ),
      );
      RenderField field() =>
          (paints.roots.last as RenderNode).children.single as RenderField;
      final before = field();
      expect(before.value, 1);

      value = 99;
      signal.rebuild();
      binding.pump();

      expect(paints.count, 2);
      expect(field(), same(before));
      expect(before.value, 99);
    });
  });

  group('the top of a document', () {
    test('with two data reports a StateError from the first frame', () {
      final paints = Paints();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);

      void attach() => binding.attachRoot(
        Document(
          painter: paints.painter,
          child: const Group([Field('a', 0), Field('b', 0)]),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);
      expect(paints.count, 0);
    });

    test('that grows to two data is reported, and paints again at one', () {
      final paints = Paints();
      final signal = Signal();
      var names = ['a'];
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      binding.attachRoot(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            () => Group([for (final name in names) Field(name, 0)]),
          ),
        ),
      );

      names = ['a', 'b'];
      signal.rebuild();
      expect(reportedBy(binding, binding.pump), [isStateError]);
      expect(paints.count, 1);

      names = ['b'];
      signal.rebuild();
      binding.pump();
      expect(paints.count, 2);
      expect(paints.last, 'b=0');
    });

    test('with no datum yet does not call the painter, and one that comes to '
        'show none is painted once more', () {
      final paints = Paints();
      final signal = Signal();
      var shown = false;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(
            signal,
            () => shown ? const Field('a', 0) : const Group([]),
          ),
        ),
      );
      expect(paints.count, 0);

      shown = true;
      signal.rebuild();
      binding.pump();
      expect(paints.count, 1);

      shown = false;
      signal.rebuild();
      binding.pump();
      expect(paints.count, 2);
      expect(paints.contexts.last.root, isNull);

      signal.rebuild();
      binding.pump();
      expect(paints.count, 2);
    });
  });

  group('several documents', () {
    test('each paint their own tree and only for their own changes', () {
      final first = Paints();
      final second = Paints();
      final left = Signal();
      final right = Signal();
      var a = 0;
      var b = 0;
      final binding = mount(
        Group([
          Document(
            painter: first.painter,
            child: Host(left, () => Node('left', children: [Field('a', a)])),
          ),
          Document(
            painter: second.painter,
            child: Host(right, () => Node('right', children: [Field('b', b)])),
          ),
        ]),
      );
      expect(first.last, 'left{a=0}');
      expect(second.last, 'right{b=0}');

      a = 1;
      left.rebuild();
      binding.pump();
      expect(first.count, 2);
      expect(second.count, 1);

      b = 1;
      right.rebuild();
      binding.pump();
      expect(first.count, 2);
      expect(second.count, 2);
      expect(second.last, 'right{b=1}');
    });

    test('keep a document beneath a node out of the outer tree', () {
      final outer = Paints();
      final inner = Paints();
      final signal = Signal();
      var value = 0;
      final binding = mount(
        Document(
          painter: outer.painter,
          child: Node(
            'outer',
            children: [
              const Field('a', 0),
              Document(
                painter: inner.painter,
                child: Host(signal, () => Field('b', value)),
              ),
            ],
          ),
        ),
      );
      expect(outer.last, 'outer{a=0}');
      expect(inner.last, 'b=0');

      value = 1;
      signal.rebuild();
      binding.pump();

      expect(outer.count, 1);
      expect(inner.count, 2);
    });
  });

  group('without a binding', () {
    test('a document throws a StateError', () {
      final paints = Paints();
      final owner = BuildOwner();
      addTearDown(owner.dispose);

      expect(
        () => owner.mountRoot(
          Document(painter: paints.painter, child: const Field('a', 0)),
        ),
        throwsStateError,
      );
      expect(paints.count, 0);
    });
  });

  group('a node moved by its global key', () {
    test('keeps its object and appears under the new parent', () {
      final paints = Paints();
      final signal = Signal();
      final key = GlobalKey();
      var onRight = false;
      final binding = mount(
        Document(
          painter: paints.painter,
          child: Host(signal, () {
            final moved = Node(
              'moved',
              key: key,
              children: const [Field('a', 0)],
            );
            return Node(
              'root',
              children: [
                Node('left', children: [if (!onRight) moved]),
                Node('right', children: [if (onRight) moved]),
              ],
            );
          }),
        ),
      );
      RenderNode side(int index) =>
          (paints.roots.last as RenderNode).children[index] as RenderNode;
      final object = side(0).children.single;

      onRight = true;
      signal.rebuild();
      binding.pump();

      expect(paints.count, 2);
      expect(paints.last, 'root{left{},right{moved{a=0}}}');
      expect(side(1).children.single, same(object));
      expect(object.parent, same(side(1)));
    });

    // The two parents reconcile in tree order, so a move to the right drops the
    // old place first and a move to the left builds the new place first.
    for (final (from, to, order) in [
      ('left', 'right', 'old place dropped first'),
      ('right', 'left', 'new place built first'),
    ]) {
      test('keeps every object beneath it, moved $from to $to ($order)', () {
        final paints = Paints();
        final signal = Signal();
        final key = GlobalKey();
        var under = from;
        var reading = 1;
        final binding = mount(
          Document(
            painter: paints.painter,
            child: Host(signal, () {
              final moved = Node(
                'moved',
                key: key,
                children: [
                  Node('inner', children: [Field('reading', reading)]),
                ],
              );
              return Node(
                'root',
                children: [
                  for (final side in ['left', 'right'])
                    Node(side, children: [if (under == side) moved]),
                ],
              );
            }),
          ),
        );
        RenderNode parent(String name) => (paints.roots.last as RenderNode)
            .children
            .cast<RenderNode>()
            .singleWhere((node) => node.name == name);
        List<RenderData> subtree(RenderData datum) => [
          datum,
          for (final child in datum.children.cast<RenderData>())
            ...subtree(child),
        ];
        final before = subtree(parent(from).children.single);
        expect(before.map((datum) => datum.name), [
          'moved',
          'inner',
          'reading',
        ]);

        under = to;
        reading = 2;
        signal.rebuild();
        binding.pump();
        binding.pump();

        expect(paints.count, 2);
        final after = subtree(parent(to).children.single);
        expect(after, hasLength(before.length));
        for (var i = 0; i < before.length; i++) {
          expect(after[i], same(before[i]));
        }
        expect(after.first.parent, same(parent(to)));
        expect(parent(from).children, isEmpty);
        const shown = 'moved{inner{reading=2}}';
        expect(
          paints.last,
          to == 'right'
              ? 'root{left{},right{$shown}}'
              : 'root{left{$shown},right{}}',
        );
      });
    }

    test('keeps its object when it moves to another document', () {
      final first = Paints();
      final second = Paints();
      final signal = Signal();
      final value = Signal();
      final key = GlobalKey();
      var moved = false;
      var held = 0;
      final node = Node(
        'moved',
        key: key,
        children: [Host(value, () => Field('a', held))],
      );
      final binding = mount(
        Host(
          signal,
          () => Group([
            Document(
              painter: first.painter,
              child: Node('first', children: [if (!moved) node]),
            ),
            Document(
              painter: second.painter,
              child: Node('second', children: [if (moved) node]),
            ),
          ]),
        ),
      );
      final object = (first.roots.last as RenderNode).children.single;

      moved = true;
      signal.rebuild();
      binding.pump();
      expect(first.last, 'first{}');
      expect(second.last, 'second{moved{a=0}}');
      expect((second.roots.last as RenderNode).children.single, same(object));

      held = 1;
      value.rebuild();
      binding.pump();
      expect(first.count, 2);
      expect(second.last, 'second{moved{a=1}}');
    });

    test(
      'shows no removed child after it was emptied outside every document',
      () {
        final paints = Paints();
        final signal = Signal();
        final key = GlobalKey();
        final full = Node('moved', key: key, children: const [Field('a', 0)]);
        final empty = Node('moved', key: key);
        var inside = true;
        var node = full;
        final binding = mount(
          Host(
            signal,
            () => Group([
              Document(
                painter: paints.painter,
                child: Node('root', children: [if (inside) node]),
              ),
              Group([if (!inside) node]),
            ]),
          ),
        );
        expect(paints.last, 'root{moved{a=0}}');

        inside = false;
        signal.rebuild();
        binding.pump();
        expect(paints.last, 'root{}');

        node = empty;
        signal.rebuild();
        binding.pump();

        inside = true;
        signal.rebuild();
        binding.pump();

        expect(paints.last, 'root{moved{}}');
      },
    );
  });

  group('a node with no document above it', () {
    test('builds and reconciles without error', () {
      final signal = Signal();
      var names = ['a', 'b'];
      var value = 0;
      final binding = mount(
        Host(
          signal,
          () => Node(
            'n',
            children: [
              for (final name in names) Field(name, value, key: ValueKey(name)),
              Sequence('s', children: [Field('x', value)]),
            ],
          ),
        ),
      );

      names = ['b', 'a', 'c'];
      value = 1;
      signal.rebuild();
      binding.pump();
      names = [];
      signal.rebuild();

      expect(binding.pump, returnsNormally);
    });

    test('builds on a bare owner too', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final signal = Signal();
      var value = 0;
      owner.mountRoot(
        Host(signal, () => Node('n', children: [Field('a', value)])),
      );

      value = 1;
      signal.rebuild();

      expect(owner.flush, returnsNormally);
    });
  });
}
