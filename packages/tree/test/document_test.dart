// Pins the contract between a document and its painter: when it paints, and
// what each paint is told.
import 'dart:math';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/data_renderer.dart' show DocumentOwner;
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Rebuilds the [Host] that holds it.
class Handle {
  void Function() rebuild = () {};
}

/// Shows what [builder] returns, and builds again when [Handle.rebuild] runs.
class Host extends StatefulComponent {
  const Host(this.handle, this.builder);

  final Handle handle;
  final Component Function() builder;

  @override
  State<Host> createState() => HostState();
}

class HostState extends State<Host> {
  bool _disposed = false;

  @override
  void initState() => component.handle.rebuild = () {
    if (!_disposed) setState(() {});
  };

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  Component build(BuildContext context) => component.builder();
}

class Group extends MultiChildComponent {
  const Group(List<Component> children, {super.key})
    : super(children: children);
}

class Bomb extends StatelessComponent {
  const Bomb();

  @override
  Component build(BuildContext context) => throw StateError('bomb');
}

/// A painter of another type than [RecordingPainter].
class OtherPainter extends RecordingPainter {
  OtherPainter(super.onPaint, {super.onShouldRepaint});
}

/// What one paint was told, with the names of the dirty objects as they were
/// then.
class Paint {
  Paint(this.context)
    : names = [for (final datum in context.dirty) datum.name],
      shown = context.root == null ? null : describe(context.root!);

  final DataPaintingContext context;
  final List<String> names;
  final String? shown;
}

String describe(RenderData data) => switch (data) {
  RenderNode() => '${data.name}{${data.children.map(describe).join(',')}}',
  RenderSequence() => '${data.name}[${data.children.map(describe).join(',')}]',
  RenderField() => '${data.name}=${data.value}',
};

/// A mounted tree built by [builder], which reads what the test changed, and
/// one painter that keeps every [Paint].
class Scene {
  Scene(this.builder) {
    addTearDown(binding.dispose);
    binding.attachRoot(Host(_handle, () => builder(painter)));
  }

  /// A scene of one document that shows [child].
  Scene.of(Component Function() child)
    : this((painter) => Document(painter: painter, child: child()));

  final Component Function(DataPainter painter) builder;
  final TreeBinding binding = TreeBinding(owner: RecordingBuildOwner());
  final Handle _handle = Handle();
  final List<Paint> paints = [];

  late final DataPainter painter = RecordingPainter(
    (context) => paints.add(Paint(context)),
  );

  /// Builds again and runs one frame.
  void pump() {
    _handle.rebuild();
    binding.pump();
  }

  /// Builds again, runs one frame and returns the one paint it made.
  Paint paint() {
    final before = paints.length;
    pump();
    expect(paints, hasLength(before + 1));
    return paints.last;
  }
}

/// The element of the [Node] called [name] in the tree of [binding].
Element elementOf(TreeBinding binding, String name) => elementWhere(
  binding,
  (component) => component is Node && component.name == name,
);

/// The last element in the tree of [binding] whose component passes [test].
Element elementWhere(TreeBinding binding, bool Function(Component) test) {
  Element? found;
  void visit(Element element) {
    if (test(element.component)) found = element;
    element.visitChildren(visit);
  }

  visit(binding.rootElement!);
  return found!;
}

Matcher isPaint({
  required Object? shown,
  required bool isWhole,
  required List<String> names,
}) => isA<Paint>()
    .having((paint) => paint.shown, 'shown', shown)
    .having((paint) => paint.context.isWhole, 'isWhole', isWhole)
    .having((paint) => paint.names, 'dirty', names);

void main() {
  test('a data tree mounts one element for each datum', () {
    final binding = TreeBinding();
    addTearDown(binding.dispose);
    binding.attachRoot(
      Document(
        painter: RecordingPainter((_) {}),
        child: const Node(
          'n',
          children: [
            Field('a', 1),
            Field('b', 2),
            Node('c', children: [Field('d', 3)]),
          ],
        ),
      ),
    );

    var count = 0;
    void visit(Element element) {
      count++;
      element.visitChildren(visit);
    }

    visit(binding.rootElement!);
    expect(count, 6, reason: 'the document and its five data');
  });

  test('a keyed datum directly beneath a document moves to another', () {
    final key = GlobalKey();
    var moved = false;
    final scene = Scene(
      (painter) => Group([
        Document(
          painter: painter,
          child: moved ? Field('a', 1, key: key) : const Group([]),
        ),
        Document(
          painter: painter,
          child: moved ? const Group([]) : Field('a', 1, key: key),
        ),
      ]),
    );
    Element keyed() =>
        elementWhere(scene.binding, (component) => component.key == key);
    final before = keyed();
    scene.paints.clear();

    moved = true;
    scene.pump();

    expect(keyed(), same(before));
    expect([for (final paint in scene.paints) paint.shown], ['a=1', null]);
  });

  group('when a document paints', () {
    test('the first paint is whole, and the next one is not', () {
      var value = 1;
      final scene = Scene.of(() => Field('a', value));
      expect(
        scene.paints.single,
        isPaint(shown: 'a=1', isWhole: true, names: []),
      );

      scene.pump();
      scene.binding.pump();
      expect(scene.paints, hasLength(1));

      value = 2;
      expect(
        scene.paint(),
        isPaint(shown: 'a=2', isWhole: false, names: ['a']),
      );
    });

    test('unmounting it calls no painter', () {
      var shown = true;
      final scene = Scene(
        (painter) => Group([
          if (shown) Document(painter: painter, child: const Field('a', 1)),
        ]),
      );
      shown = false;
      scene.pump();
      scene.binding.pump();
      expect(scene.paints, hasLength(1));

      final other = Scene.of(() => const Field('a', 1));
      other.binding.detachRoot();
      expect(other.paints, hasLength(1));
    });
  });

  group('dirty holds', () {
    test('exactly the field whose value changed', () {
      var value = 1;
      final scene = Scene.of(
        () => Node(
          'n',
          children: [
            Sequence('s', children: [Field('a', value), const Field('b', 1)]),
            const Field('c', 1),
          ],
        ),
      );
      value = 2;
      final paint = scene.paint();
      expect(paint.names, ['a']);
      final node = paint.context.root! as RenderNode;
      final sequence = node.children.first as RenderSequence;
      expect(paint.context.dirty.single, same(sequence.children.first));
    });

    test('exactly the node, sequence or field whose name changed', () {
      var node = 'n';
      var sequence = 's';
      var field = 'f';
      final scene = Scene.of(
        () => Node(
          node,
          children: [
            Sequence(sequence, children: [Field(field, 1)]),
          ],
        ),
      );
      node = 'n2';
      expect(scene.paint().names, ['n2']);
      sequence = 's2';
      expect(scene.paint().names, ['s2']);
      field = 'f2';
      expect(scene.paint().names, ['f2']);
    });

    for (final (kind, make) in <(String, Component Function(List<Component>))>[
      ('node', (children) => Node('list', children: children)),
      ('sequence', (children) => Sequence('list', children: children)),
    ]) {
      test('exactly the $kind whose list was reordered or lost a child', () {
        var names = ['a', 'b', 'c'];
        final scene = Scene.of(
          () => Node(
            'root',
            children: [
              make([
                for (final name in names) Field(name, 0, key: ValueKey(name)),
              ]),
            ],
          ),
        );
        names = ['c', 'a', 'b'];
        expect(scene.paint().names, ['list']);
        names = ['c', 'b'];
        expect(scene.paint().names, ['list']);
      });
    }

    test('the parent, an inserted node and everything beneath it', () {
      var grown = false;
      final scene = Scene.of(
        () => Node(
          'root',
          children: [
            const Field('before', 0),
            if (grown)
              const Node(
                'new',
                children: [
                  Sequence('s', children: [Field('deep', 0)]),
                  Field('b', 0),
                ],
              ),
          ],
        ),
      );
      grown = true;
      expect(scene.paint().names, ['root', 'new', 's', 'b', 'deep']);
    });

    test('changes at several depths ordered by depth and then by the order in '
        'the tree, each once, also when a joined subtree holds a changed '
        'field', () {
      final key = GlobalKey();
      var value = 0;
      var moved = false;
      final scene = Scene.of(() {
        final group = Node('group', key: key, children: [Field('g', value)]);
        return Node(
          'root',
          children: [
            Node(
              'left',
              children: [
                Node('inner', children: [Field('x', value)]),
                if (!moved) group,
              ],
            ),
            Field('y', value),
            Node('right', children: [Field('z', value), if (moved) group]),
          ],
        );
      });
      value = 1;
      expect(scene.paint().names, ['y', 'z', 'x', 'g']);

      value = 2;
      moved = true;
      final paint = scene.paint();
      expect(paint.names, ['left', 'y', 'right', 'z', 'group', 'x', 'g']);
      expect(Set.of(paint.context.dirty), hasLength(7));
    });

    test('both parents and the whole of a subtree that a GlobalKey moves', () {
      final key = GlobalKey();
      var onRight = false;
      final scene = Scene.of(() {
        final moved = Node(
          'moved',
          key: key,
          children: const [
            Node('inner', children: [Field('a', 0)]),
          ],
        );
        return Node(
          'root',
          children: [
            Node('left', children: [if (!onRight) moved]),
            const Field('still', 0),
            Node('right', children: [if (onRight) moved]),
          ],
        );
      });
      onRight = true;
      expect(scene.paint().names, ['left', 'right', 'moved', 'inner', 'a']);
    });

    test('the whole of a subtree that stood outside the document for one '
        'paint and came back unchanged to the same parent', () {
      final key = GlobalKey();
      final node = Node('moved', key: key, children: const [Field('a', 0)]);
      var inside = true;
      final scene = Scene(
        (painter) => Group([
          Document(
            painter: painter,
            child: Node('root', children: [if (inside) node]),
          ),
          Group([if (!inside) node]),
        ]),
      );
      inside = false;
      expect(scene.paint().names, ['root']);
      inside = true;
      expect(scene.paint().names, ['root', 'moved', 'a']);
    });

    test('a datum that is wrapped at the top, and moved back to the top, with '
        'everything beneath it', () {
      final key = GlobalKey();
      final datum = Node('datum', key: key, children: const [Field('a', 0)]);
      var wrapped = false;
      final scene = Scene.of(
        () => wrapped ? Node('wrapper', children: [datum]) : datum,
      );
      wrapped = true;
      expect(scene.paint().names, ['wrapper', 'datum', 'a']);
      wrapped = false;
      expect(scene.paint().names, ['datum', 'a']);
    });

    test('in the next frame, a field that joined between the render step and '
        'the paint, with the parent that lists it', () {
      var value = 0;
      void Function()? between;
      final first = RecordingPainter((_) => between?.call());
      final scene = Scene(
        (painter) => Group([
          Document(painter: first, child: Field('first', value)),
          Document(
            painter: painter,
            child: const Node('n', children: [Field('a', 0)]),
          ),
        ]),
      );
      final element = elementOf(scene.binding, 'n');
      between = () {
        between = null;
        element.update(
          const Node('n', children: [Field('a', 0), Field('b', 0)]),
        );
      };

      value = 1;
      expect(
        scene.paint(),
        isPaint(shown: 'n{a=0}', isWhole: false, names: []),
      );
      final owner = scene.paints.last.context.root!.owner! as DocumentOwner;
      expect(owner.debugRecordedCount, 1);

      scene.binding.pump();
      expect(scene.paints, hasLength(3));
      expect(
        scene.paints.last,
        isPaint(shown: 'n{a=0,b=0}', isWhole: false, names: ['n', 'b']),
      );
      expect(owner.debugRecordedCount, 0);
    });

    test('in the next frame, a changed field that was moved between the render '
        'step and the paint, also when that frame moves it back', () {
      const key = GlobalObjectKey('moved');
      var value = 0;
      var isMoved = false;
      void Function()? between;
      Component top() {
        final field = Field('f', value, key: key);
        return Node(
          'n',
          children: [
            Node('from', children: [if (!isMoved) field]),
            Node('to', children: [if (isMoved) field]),
          ],
        );
      }

      final first = RecordingPainter((_) => between?.call());
      final scene = Scene(
        (painter) => Group([
          Document(painter: first, child: Field('first', value)),
          Document(painter: painter, child: top()),
        ]),
      );
      final element = elementOf(scene.binding, 'n');
      between = () {
        between = null;
        isMoved = true;
        element.update(top());
      };
      value = 1;
      expect(scene.paint().names, isEmpty);

      isMoved = false;
      expect(
        scene.paint(),
        isPaint(shown: 'n{from{f=1},to{}}', isWhole: false, names: ['f']),
      );
      final owner = scene.paints.last.context.root!.owner! as DocumentOwner;
      expect(owner.debugRecordedCount, 0);
      expect(owner.needsPaint, isFalse);
    });

    test('nothing that left before the paint, and it is not kept', () {
      var full = true;
      final scene = Scene.of(
        () => Node('n', children: [if (full) const Field('a', 0)]),
      );
      final node = scene.paints.single.context.root! as RenderNode;
      (node.children.single as RenderField).value = 1;
      full = false;
      expect(scene.paint().names, ['n']);
      expect((node.owner! as DocumentOwner).debugRecordedCount, 0);
    });

    test('a field the painter changed while it painted, in the next paint, '
        'also after a whole one', () {
      var changes = 0;
      final names = <List<String>>[];
      final binding = TreeBinding();
      addTearDown(binding.dispose);
      binding.attachRoot(
        Document(
          painter: RecordingPainter((context) {
            names.add([for (final datum in context.dirty) datum.name]);
            if (changes == 2) return;
            changes++;
            final node = context.root! as RenderNode;
            (node.children.last as RenderField).value = -changes;
          }),
          child: const Node('n', children: [Field('a', 0), Field('b', 0)]),
        ),
      );
      expect(names, [isEmpty]);
      binding.pump();
      binding.pump();
      binding.pump();
      expect(names, [
        isEmpty,
        ['b'],
        ['b'],
      ]);
    });

    test('what cannot be modified', () {
      var value = 0;
      final scene = Scene.of(() => Field('a', value));
      value = 1;
      scene.pump();
      for (final paint in scene.paints) {
        expect(
          () => paint.context.dirty.add(RenderField('x', 0)),
          throwsUnsupportedError,
        );
        expect(paint.context.dirty.clear, throwsUnsupportedError);
      }
    });
  });

  group('a paint that throws', () {
    test('leaves the frame unchanged, is not tried again, and makes the next '
        'one whole', () {
      Object? error;
      var paints = 0;
      final contexts = <DataPaintingContext>[];
      final painter = RecordingPainter((context) {
        paints++;
        final thrown = error;
        if (thrown != null) throw thrown;
        contexts.add(context);
      });
      final handle = Handle();
      var value = 0;
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      binding.attachRoot(
        Document(
          painter: painter,
          child: Host(
            handle,
            () => Node('n', children: [Field('a', value), Field('b', 0)]),
          ),
        ),
      );
      void change() {
        value++;
        handle.rebuild();
        binding.pump();
      }

      change();
      expect(contexts.last.isWhole, isFalse);

      final bomb = StateError('bomb');
      error = bomb;
      expect(reportedBy(binding, change), [same(bomb)]);
      expect(paints, 3);

      error = null;
      binding.pump();
      expect(paints, 3);

      change();
      expect(contexts.last.isWhole, isTrue);
      expect(contexts.last.dirty, isEmpty);

      change();
      expect(contexts.last.isWhole, isFalse);
      expect(contexts.last.dirty.single.name, 'a');
    });

    test('is what two data at the top make', () {
      var names = ['a'];
      final scene = Scene.of(
        () => Group([
          for (final name in names) Field(name, 0, key: ValueKey(name)),
        ]),
      );
      final owner = scene.paints.single.context.root!.owner! as DocumentOwner;
      names = ['a', 'b'];
      expect(reportedBy(scene.binding, scene.pump), [
        isA<StateError>().having(
          (error) => error.message,
          'message',
          startsWith('A Document shows one data tree, and its child shows 2'),
        ),
      ]);
      expect(owner.debugRecordedCount, 0);
      names = ['b'];
      expect(scene.paint(), isPaint(shown: 'b=0', isWhole: true, names: []));
    });

    test('keeps nothing of what the painter changed before it threw', () {
      var fail = false;
      late RenderField field;
      var value = 0;
      final painter = RecordingPainter((context) {
        field = context.root! as RenderField;
        if (!fail) return;
        field.value = -1;
        throw StateError('bomb');
      });
      final scene = Scene(
        (_) => Document(painter: painter, child: Field('a', value)),
      );
      value = 1;
      fail = true;
      expect(reportedBy(scene.binding, scene.pump), [isStateError]);
      expect(field.value, -1);
      expect((field.owner! as DocumentOwner).debugRecordedCount, 0);
    });

    for (final throws in [true, false]) {
      test('${throws ? 'keeps' : 'and one that returns keep'} nothing: 1,000 '
          'frames that each replace 20 fields', () {
        final contexts = <DataPaintingContext>[];
        final painter = RecordingPainter((context) {
          contexts.add(context);
          if (throws) throw StateError('bomb');
        });
        final handle = Handle();
        var frame = 0;
        final binding = TreeBinding(owner: RecordingBuildOwner());
        addTearDown(binding.dispose);
        void attach() => binding.attachRoot(
          Document(
            painter: painter,
            child: Host(
              handle,
              () => Node(
                'n',
                children: [
                  for (var i = 0; i < 20; i++)
                    Field('f$i', frame, key: ValueKey((frame, i))),
                ],
              ),
            ),
          ),
        );
        final reported = [if (throws) isStateError];
        expect(reportedBy(binding, attach), reported);
        final owner = contexts.single.root!.owner! as DocumentOwner;

        for (frame = 1; frame <= 1000; frame++) {
          contexts.clear();
          handle.rebuild();
          expect(reportedBy(binding, binding.pump), reported);
          expect(contexts.single.isWhole, throws);
          expect(contexts.single.dirty, hasLength(throws ? 0 : 21));
          expect(owner.debugRecordedCount, 0);
        }
      });
    }
  });

  test('a document beside a build that fails is painted in each frame, and '
      'keeps nothing', () {
    var frame = 0;
    var fails = false;
    final scene = Scene(
      (painter) => Group([
        Document(
          painter: painter,
          child: Node('n', children: [Field('a', frame, key: ValueKey(frame))]),
        ),
        // Another instance each time: the identical one is not built again.
        // ignore: prefer_const_constructors
        if (fails) Bomb(),
      ]),
    );
    final owner = scene.paints.single.context.root!.owner! as DocumentOwner;
    fails = true;
    for (frame = 1; frame <= 4; frame++) {
      fails = frame < 4;
      late final Paint paint;
      expect(reportedBy(scene.binding, () => paint = scene.paint()), [
        if (fails) isStateError,
      ]);
      expect(
        paint,
        isPaint(shown: 'n{a=$frame}', isWhole: false, names: ['n', 'a']),
      );
      expect(owner.debugRecordedCount, 0);
    }
  });

  group('a document that shows nothing', () {
    test('calls no painter when it has shown no datum yet', () {
      final scene = Scene.of(() => const Group([]));
      scene.pump();
      expect(scene.paints, isEmpty);
    });

    test('is painted once when it empties, and has the whole datum in dirty '
        'when it shows one again', () {
      var shown = true;
      final scene = Scene.of(
        () => Group([
          if (shown)
            const Node(
              'n',
              children: [
                Sequence('s', children: [Field('a', 0)]),
              ],
            ),
        ]),
      );
      shown = false;
      expect(scene.paint(), isPaint(shown: null, isWhole: false, names: []));

      scene.pump();
      scene.binding.pump();
      expect(scene.paints, hasLength(2));

      shown = true;
      expect(
        scene.paint(),
        isPaint(shown: 'n{s[a=0]}', isWhole: false, names: ['n', 's', 'a']),
      );
    });

    test('is not painted a second time while it is empty, when a datum joins '
        'between the render step and the paint', () {
      var value = 0;
      var shown = true;
      void Function()? between;
      final first = RecordingPainter((_) => between?.call());
      const key = ValueKey('emptied');
      final scene = Scene(
        (painter) => Group([
          Document(painter: first, child: Field('first', value)),
          Document(
            painter: painter,
            child: Group([if (shown) const Field('a', 0)], key: key),
          ),
        ]),
      );
      shown = false;
      expect(scene.paint().shown, isNull);

      final element = elementWhere(
        scene.binding,
        (component) => component.key == key,
      );
      between = () {
        between = null;
        element.update(const Group([Field('b', 0)], key: key));
      };
      value = 1;
      scene.pump();
      expect(between, isNull);
      expect(scene.paints, hasLength(2));

      scene.binding.pump();
      expect(scene.paints, hasLength(3));
      expect(
        scene.paints.last,
        isPaint(shown: 'b=0', isWhole: false, names: ['b']),
      );
    });

    test('is painted whole with no root when the only paint that offered a '
        'datum threw', () {
      var shown = true;
      var fail = true;
      final paints = <Paint>[];
      final painter = RecordingPainter((context) {
        paints.add(Paint(context));
        if (fail) throw StateError('bomb');
      });
      final handle = Handle();
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      void attach() => binding.attachRoot(
        Document(
          painter: painter,
          child: Host(handle, () => Group([if (shown) const Field('a', 0)])),
        ),
      );
      expect(reportedBy(binding, attach), [isStateError]);
      fail = false;
      shown = false;
      handle.rebuild();
      binding.pump();
      expect(paints, [
        isPaint(shown: 'a=0', isWhole: true, names: []),
        isPaint(shown: null, isWhole: true, names: []),
      ]);
    });

    test('paints whole with no root for a painter of another type once it has '
        'emptied, and not at all when it never showed a datum', () {
      for (final everShown in [true, false]) {
        var shown = everShown;
        final paints = <Paint>[];
        final other = OtherPainter((context) => paints.add(Paint(context)));
        var replaced = false;
        final scene = Scene(
          (painter) => Document(
            painter: replaced ? other : painter,
            child: Group([if (shown) const Field('a', 0)]),
          ),
        );
        shown = false;
        scene.pump();
        expect(scene.paints, hasLength(everShown ? 2 : 0));

        replaced = true;
        scene.pump();
        scene.pump();
        expect(paints, [
          if (everShown) isPaint(shown: null, isWhole: true, names: []),
        ]);
      }
    });

    test('is painted whole after the paint of its emptying threw, at its next '
        'change', () {
      var shown = true;
      var other = 0;
      var fail = false;
      final contexts = <DataPaintingContext>[];
      final painter = RecordingPainter((context) {
        if (fail) throw StateError('bomb');
        contexts.add(context);
      });
      final scene = Scene(
        (_) => Document(
          painter: painter,
          child: Group([if (shown) Field('a', other)]),
        ),
      );
      shown = false;
      fail = true;
      expect(reportedBy(scene.binding, scene.pump), [isStateError]);
      fail = false;
      scene.pump();
      expect(contexts, hasLength(1));

      shown = true;
      other = 1;
      scene.pump();
      expect(contexts, hasLength(2));
      expect(contexts.last.isWhole, isTrue);
    });
  });

  group('another painter', () {
    late List<String> log;
    late DataPainter painter;
    late int value;
    late Scene scene;

    RecordingPainter named(String name, {bool Function()? answer}) =>
        RecordingPainter(
          (context) => log.add(
            '$name ${context.isWhole ? 'whole' : Paint(context).names}',
          ),
          onShouldRepaint: (previous) {
            log.add('$name asked');
            expect(previous, same(painter), reason: 'the painter before');
            return answer?.call() ?? false;
          },
        );

    // Replaces the painter. [painter] stays the previous one while the frame
    // runs, for the check above.
    late DataPainter shown;
    void replace(DataPainter next) {
      shown = next;
      scene.pump();
      painter = next;
    }

    setUp(() {
      log = [];
      value = 0;
      painter = shown = named('first');
      scene = Scene(
        (_) => Document(
          painter: shown,
          child: Node('n', children: [Field('a', value)]),
        ),
      );
      expect(log, ['first whole']);
      log.clear();
    });

    test('that is the same object is neither asked nor painted', () {
      replace(painter);
      expect(log, isEmpty);
    });

    test('of another type is painted whole in that frame and not asked', () {
      replace(
        OtherPainter(
          (context) => log.add('other ${context.isWhole} ${context.dirty}'),
          onShouldRepaint: (_) => fail('asked'),
        ),
      );
      expect(log, ['other true []']);
    });

    test('of the same type that says true is painted whole in that frame', () {
      replace(named('second', answer: () => true));
      expect(log, ['second asked', 'second whole']);

      value = 1;
      scene.pump();
      expect(log.last, 'second [a]');
    });

    test('of the same type that says false gets the next change as dirty', () {
      replace(named('second', answer: () => false));
      expect(log, ['second asked']);

      value = 1;
      scene.pump();
      expect(log, ['second asked', 'second [a]']);
    });

    test('that says false in a frame that changes the tree is painted with '
        'that change', () {
      value = 1;
      replace(named('second', answer: () => false));
      expect(log, ['second asked', 'second [a]']);
    });

    test('whose shouldRepaint throws beneath a holder goes with its '
        'document', () {
      final first = painter;
      final bomb = StateError('bomb');
      shown = named('second', answer: () => throw bomb);
      value = 1;
      expect(reportedBy(scene.binding, scene.pump), [same(bomb)]);
      expect(log, ['second asked']);
      final host = scene.binding.rootElement! as BuildableElement;
      expect(host.child!.component, isA<ErrorComponent>());

      shown = first;
      scene.pump();
      expect(log, ['second asked', 'first whole']);
      value = 2;
      scene.pump();
      expect(log.last, 'first [a]');
    });

    test('whose shouldRepaint throws in a direct update leaves the first one '
        'painting', () {
      final bomb = StateError('bomb');
      final handle = Handle();
      var held = 0;
      late RenderData root;
      final keeping = RecordingPainter((context) {
        root = context.root!;
        log.add(context.isWhole ? 'whole' : '${Paint(context).names}');
      });
      final binding = TreeBinding(owner: RecordingBuildOwner());
      addTearDown(binding.dispose);
      // One instance, so the update below would not rebuild it.
      final child = Host(handle, () => Node('n', children: [Field('a', held)]));
      binding.attachRoot(Document(painter: keeping, child: child));
      expect(log, ['whole']);

      expect(
        reportedBy(
          binding,
          () => expect(
            () => binding.rootElement!.update(
              Document(
                painter: RecordingPainter(
                  (_) => fail('painted'),
                  onShouldRepaint: (_) => throw bomb,
                ),
                child: const Field('other', 1),
              ),
            ),
            throwsA(same(bomb)),
          ),
        ),
        isEmpty,
      );
      binding.pump();
      expect(describe(root), 'n{a=0}');
      expect(elementOf(binding, 'n').active, isTrue);

      held = 1;
      handle.rebuild();
      binding.pump();
      expect(log, ['whole', '[a]']);
      expect(describe(root), 'n{a=1}');
      expect((binding.owner as RecordingBuildOwner).errors, isEmpty);
    });
  });

  group('a stock painter', () {
    final stock =
        <
          (
            String,
            DataPainter Function(StringSink sink),
            String Function(int a),
            String,
          )
        >[
          ('JsonPainter', JsonPainter.new, (a) => '{"n":{"a":$a,"b":0}}', '{}'),
          (
            'MarkdownPainter',
            MarkdownPainter.new,
            (a) => '# n\n- a: $a\n- b: 0\n',
            '',
          ),
          ('XmlPainter', XmlPainter.new, (a) => '<n><a>$a</a><b>0</b></n>', ''),
        ];
    for (final (name, painterOn, document, empty) in stock) {
      test('$name writes its whole document again after one field changed, and '
          '"$empty" for a document that empties', () {
        final sink = StringBuffer();
        final painter = painterOn(sink);
        var value = 1;
        var shown = true;
        final scene = Scene(
          (_) => Document(
            painter: painter,
            child: Group([
              if (shown)
                Node('n', children: [Field('a', value), const Field('b', 0)]),
            ]),
          ),
        );
        expect('$sink', document(1));

        value = 2;
        scene.pump();
        expect('$sink', document(1) + document(2));

        sink.clear();
        shown = false;
        scene.pump();
        expect('$sink', empty);
      });

      test('$name made again on the same sink writes nothing, and on another '
          'sink the whole document on that one', () {
        final first = StringBuffer();
        final second = StringBuffer();
        var sink = first;
        final scene = Scene(
          (_) => Document(
            painter: painterOn(sink),
            child: const Node('n', children: [Field('a', 1), Field('b', 0)]),
          ),
        );
        scene.pump();
        expect('$first', document(1));

        sink = second;
        scene.pump();
        expect('$first', document(1));
        expect('$second', document(1));
      });
    }
  });

  test('a copy that is kept from dirty alone is the document, in random '
      'histories of moves, changes and paints that throw', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final keys = [for (var i = 0; i < 6; i++) GlobalKey()];
      final copies = [CopyPainter(), CopyPainter()];
      final hosts = [for (var i = 0; i < 6; i++) Handle()];
      final values = List.filled(6, 0);
      late List<Component> places;

      // Deals the keyed groups out to two documents and a place outside both.
      void deal() {
        final left = [for (var i = 0; i < 6; i++) i]..shuffle(random);
        List<Component> take(int depth) => [
          for (; left.isNotEmpty && random.nextInt(3) > 0;)
            () {
              final i = left.removeLast();
              final children = [
                Host(hosts[i], () => Field('v$i', values[i])),
                if (depth < 3) ...take(depth + 1),
              ];
              return i.isEven
                  ? Node('$i', key: keys[i], children: children)
                  : Sequence('$i', key: keys[i], children: children);
            }(),
        ];
        places = [
          Document(
            painter: copies[0],
            child: random.nextInt(4) == 0
                ? Group(take(0).take(1).toList())
                : Node('first', children: take(0)),
          ),
          Group(take(0)),
          Document(
            painter: copies[1],
            child: Node('second', children: take(0)),
          ),
        ];
      }

      deal();
      final root = Handle();
      final binding = TreeBinding(owner: RecordingBuildOwner())
        ..attachRoot(Host(root, () => Group(places)));
      for (var step = 0; step < 25; step++) {
        if (random.nextInt(3) == 0) {
          deal();
          root.rebuild();
        }
        for (var i = 0; i < 6; i++) {
          if (random.nextInt(4) > 0) continue;
          values[i]++;
          hosts[i].rebuild();
        }
        final fails = random.nextInt(8) == 0;
        copies[random.nextInt(2)].fail = fails;
        for (final error in reportedBy(binding, binding.pump)) {
          expect((error as StateError).message, 'bomb');
        }
        for (final copy in copies) {
          final failed = copy.failed;
          copy
            ..fail = false
            ..failed = false;
          if (failed) continue;
          final shown = copy.root;
          if (shown == null || copy.isBehind) continue;
          expect(
            copy.describe(),
            describe(shown),
            reason: 'seed $seed, step $step',
          );
        }
      }
      binding.dispose();
    }
  });
}

/// Keeps a copy of the document that it brings up to date from what is dirty
/// and nothing else.
class CopyPainter extends DataPainter {
  final Map<RenderData, (String, List<RenderData>)> _copy = Map.identity();
  RenderData? root;
  bool fail = false;

  /// Whether the paint of the last frame threw, and whether no paint has
  /// returned since.
  bool failed = false;
  bool isBehind = false;

  @override
  void paint(DataPaintingContext context) {
    if (fail) {
      failed = isBehind = true;
      throw StateError('bomb');
    }
    isBehind = false;
    root = context.root;
    if (context.isWhole) {
      _copy.clear();
      void visit(RenderData datum) {
        _keep(datum);
        datum.children.cast<RenderData>().forEach(visit);
      }

      if (context.root case final root?) visit(root);
    } else {
      context.dirty.forEach(_keep);
    }
  }

  void _keep(RenderData datum) => _copy[datum] = (
    datum is RenderField ? '${datum.name}=${datum.value}' : datum.name,
    datum.children.cast<RenderData>().toList(),
  );

  String describe() {
    String of(RenderData datum) {
      final (text, children) = _copy[datum]!;
      return switch (datum) {
        RenderField() => text,
        RenderNode() => '$text{${children.map(of).join(',')}}',
        RenderSequence() => '$text[${children.map(of).join(',')}]',
      };
    }

    return of(root!);
  }

  @override
  bool shouldRepaint(CopyPainter previous) => true;
}
