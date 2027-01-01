// What stands in place of a subtree whose build threw: what the renderer
// above it says, or an ErrorComponent.
import 'dart:convert';
import 'dart:io';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:genesis_tree/src/data_renderer.dart' show DocumentOwner;
import 'package:test/test.dart';

import 'src/document_scene.dart' show Group;
import 'src/fixtures.dart' show Host, HostState, Leaf, elementsWhere;
import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe, {super.key});
  final Component Function() describe;
  @override
  Component build(BuildContext context) => describe();
}

/// A part of an override, told by its type from the part that failed.
class _StandInPart extends _Part {
  const _StandInPart(super.describe);
}

/// Logs the life of each of its states, whose number is its place in the
/// order they were made.
class _Life extends StatefulComponent {
  const _Life(this.log, {this.onInit, this.describe, super.key});
  final _LifeLog log;
  final void Function()? onInit;
  final Component Function()? describe;
  @override
  State<_Life> createState() => _LifeState();
}

class _LifeLog {
  final states = <_LifeState>[];
  final events = <String>[];
}

class _LifeState extends State<_Life> {
  late final int _number;
  void mark() => setState(() {});
  @override
  void initState() {
    component.log.states.add(this);
    _number = component.log.states.length;
    component.log.events.add('init $_number');
    component.onInit?.call();
  }

  @override
  void activate() => component.log.events.add('activate $_number');

  @override
  Component build(BuildContext context) =>
      component.describe?.call() ?? const Leaf('alive');
  @override
  void dispose() => component.log.events.add('dispose $_number');
}

/// Looks up an inherited value, and then builds what [describe] returns.
class _Reads extends StatelessComponent {
  const _Reads(this.describe, {super.key});
  final Component Function() describe;
  @override
  Component build(BuildContext context) {
    context.watch<int?>();
    return describe();
  }
}

class _Shape extends RenderObject {}

/// The root of a render tree that [owner] holds.
class _Surface extends RenderComponent {
  const _Surface({required this.owner, required this.child});
  final RenderOwner owner;
  final Component child;
  @override
  RenderElement createElement() => _SurfaceElement(this);
  @override
  RenderObject createRenderObject(BuildContext context) => _Shape();
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);
  Element? _child;
  _Surface get _surface => component as _Surface;
  @override
  RenderOwner createRenderOwner() => _surface.owner;
  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _child = updateChild(_child, _surface.child, 0);
  }

  @override
  void performRebuild() {
    super.performRebuild();
    _child = updateChild(_child, _surface.child, 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }

  @override
  void forgetChild(Element child) {
    if (identical(_child, child)) _child = null;
    super.forgetChild(child);
  }
}

/// Answers with [answer], and keeps what it was handed.
class _AnsweringOwner extends PaintingRenderOwner {
  _AnsweringOwner(this.answer) : super((_) {});
  final Component Function(TreeErrorDetails details) answer;
  final asked = <TreeErrorDetails>[];
  @override
  Component buildErrorComponent(TreeErrorDetails details) {
    asked.add(details);
    return answer(details);
  }
}

List<Element> _childrenOf(Element element) {
  final children = <Element>[];
  element.visitChildren(children.add);
  return children;
}

Element _childOf(Element element) => _childrenOf(element).single;

Matcher _stateError(String message) =>
    isA<StateError>().having((e) => e.message, 'message', message);

Matcher _errorComponentOf(TreeErrorDetails report) => isA<ErrorComponent>()
    .having((component) => component.details, 'details', same(report));

/// Thrown for its text.
class _Says implements Exception {
  const _Says(this.text);
  final String text;
  @override
  String toString() => text;
}

/// Thrown with no text: asking for it throws.
class _CannotSay implements Exception {
  const _CannotSay();
  @override
  String toString() => throw StateError('no text');
}

String _source(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('$path not found: run dart test from packages/tree/');
  }
  return file.readAsStringSync();
}

/// The doc comment directly above the line of [path] that starts with
/// [declaration], as one line without its markers.
String _docAbove(String path, String declaration) {
  final lines = const LineSplitter().convert(_source(path));
  final at = lines.indexWhere((line) => line.startsWith(declaration));
  expect(at, isNonNegative, reason: '$declaration in $path');
  var first = at;
  while (first > 0 && lines[first - 1].startsWith('///')) {
    first--;
  }
  return _folded([
    for (final line in lines.sublist(first, at)) line.substring(3),
  ]);
}

String _folded(Iterable<String> lines) =>
    lines.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

Never _throw(String message) => throw StateError(message);

void main() {
  late RecordingBuildOwner owner;
  late TreeBinding binding;

  setUp(() {
    owner = RecordingBuildOwner();
    binding = TreeBinding(owner: owner);
  });
  tearDown(() {
    binding.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });

  /// The one element whose component is exactly of type [T].
  Element elementOf<T extends Component>() => elementsWhere(
    binding.rootElement!,
    (e) => e.component.runtimeType == T,
  ).single;

  List<Object> takeExceptions() => [
    for (final report in owner.takeErrors()) report.exception,
  ];

  group('an ErrorComponent with the reported details stands', () {
    test('where no render element is above', () {
      binding.attachRoot(_Part(() => _throw('build')));
      expect(
        _childOf(elementOf<_Part>()).component,
        _errorComponentOf(owner.takeErrors().single),
      );
    });

    test('beneath a render element that is in no render tree', () {
      binding.attachRoot(Node('loose', children: [_Part(() => _throw('b'))]));
      expect(
        _childOf(elementOf<_Part>()).component,
        _errorComponentOf(owner.takeErrors().single),
      );
    });

    test('under a renderer that does not override the method', () {
      binding.attachRoot(
        _Surface(
          owner: PaintingRenderOwner((_) {}),
          child: _Part(() => _throw('build')),
        ),
      );
      expect(
        _childOf(elementOf<_Part>()).component,
        _errorComponentOf(owner.takeErrors().single),
      );
    });
  });

  test('what an override returns is mounted, and it is handed the reported '
      'details', () {
    const answer = Leaf('answer');
    final surface = _AnsweringOwner((_) => answer);
    binding.attachRoot(
      _Surface(owner: surface, child: _Part(() => _throw('build'))),
    );
    expect(_childOf(elementOf<_Part>()).component, same(answer));
    expect(surface.asked.single, same(owner.takeErrors().single));
  });

  group('an override that always throws', () {
    test('has its error held by an element above the render root, where no '
        'renderer is asked', () {
      final surface = _AnsweringOwner((_) => _throw('override'));
      binding.attachRoot(
        _StandInPart(
          () => _Surface(owner: surface, child: _Part(() => _throw('build'))),
        ),
      );
      final reports = owner.takeErrors();
      expect(reports.map((report) => report.exception), [
        _stateError('build'),
        _stateError('override'),
      ]);
      expect(surface.asked, [same(reports.first)]);
      expect(
        _childOf(elementOf<_StandInPart>()).component,
        _errorComponentOf(reports.last),
      );
    });

    test('is asked again by each element on the way up that holds errors', () {
      final surface = _AnsweringOwner((_) => _throw('override'));
      binding.attachRoot(
        _StandInPart(
          () => _Surface(
            owner: surface,
            child: _Life(
              _LifeLog(),
              describe: () => _Part(() => _throw('build')),
            ),
          ),
        ),
      );
      final reports = owner.takeErrors();
      expect(reports.map((report) => report.exception), [
        _stateError('build'),
        _stateError('override'),
        _stateError('override'),
      ]);
      expect(surface.asked, [same(reports[0]), same(reports[1])]);
      expect(
        _childOf(elementOf<_StandInPart>()).component,
        _errorComponentOf(reports.last),
      );
    });

    test('has its error reported by a flush that rebuilds the failed part, '
        'which has no child until it builds', () {
      var fails = false;
      final surface = _AnsweringOwner((_) => _throw('override'));
      binding.attachRoot(
        _Surface(
          owner: surface,
          child: _Part(() => fails ? _throw('build') : const Leaf('good')),
        ),
      );
      final part = elementOf<_Part>();
      fails = true;
      part.markNeedsRebuild();
      owner.flush();
      expect(takeExceptions(), [_stateError('build'), _stateError('override')]);
      expect(part.active, isTrue);
      expect(_childrenOf(part), isEmpty);

      fails = false;
      part.markNeedsRebuild();
      owner.flush();
      expect(_childOf(part).component, isA<Leaf>());
    });
  });

  test('a stand-in is dropped and not updated when the part builds a component '
      'of its type, which is then a child like any other', () {
    var fails = true;
    var failsBeneath = false;
    final log = _LifeLog();
    final surface = _AnsweringOwner((_) => _Life(log));
    binding.attachRoot(
      _Surface(
        owner: surface,
        child: _Part(
          () => fails
              ? _throw('build')
              : _Life(
                  log,
                  describe: () =>
                      failsBeneath ? _throw('beneath') : const Leaf('good'),
                ),
        ),
      ),
    );
    expect(takeExceptions(), [_stateError('build')]);
    expect(log.events, ['init 1']);

    final part = elementOf<_Part>();
    fails = false;
    part.markNeedsRebuild();
    owner.flush();
    expect(log.events, ['init 1', 'init 2', 'dispose 1']);
    expect(log.states, hasLength(2));

    // The part no longer holds a stand-in: it keeps the child it has.
    part.markNeedsRebuild();
    owner.flush();
    expect(log.events, ['init 1', 'init 2', 'dispose 1']);

    // Nor is what fails beneath it a part of one: the renderer is asked.
    surface.asked.clear();
    failsBeneath = true;
    log.states.last.mark();
    owner.flush();
    final report = owner.takeErrors().single;
    expect(report.exception, _stateError('beneath'));
    expect(surface.asked.single, same(report));
    expect(log.events.skip(3), ['init 3']);
  });

  group('a stand-in that fails itself', () {
    test('at a mount and in a flush is answered with an ErrorComponent '
        'beneath it, and the override is asked once', () {
      var fails = true;
      final surface = _AnsweringOwner(
        (_) => _StandInPart(() => _throw('stand-in')),
      );
      void expectHeld() {
        final reports = owner.takeErrors();
        expect(reports.map((report) => report.exception), [
          _stateError('build'),
          _stateError('stand-in'),
        ]);
        expect(surface.asked, [same(reports.first)]);
        expect(
          _childOf(elementOf<_StandInPart>()).component,
          _errorComponentOf(reports.last),
        );
      }

      binding.attachRoot(
        _Surface(
          owner: surface,
          child: _Part(() => fails ? _throw('build') : const Leaf('good')),
        ),
      );
      expectHeld();

      final part = elementOf<_Part>();
      fails = false;
      part.markNeedsRebuild();
      owner.flush();
      expect(_childOf(part).component, isA<Leaf>());

      fails = true;
      surface.asked.clear();
      part.markNeedsRebuild();
      owner.flush();
      expectHeld();
    });

    test('deep beneath its top is answered in the same way', () {
      late final _AnsweringOwner surface;
      // Asked a second time it answers well, so that a wrong ask ends.
      surface = _AnsweringOwner(
        (_) => surface.asked.length > 1
            ? const Leaf('asked again')
            : _StandInPart(
                () => Group([
                  const Leaf('fine'),
                  _Life(_LifeLog(), describe: () => _throw('deep')),
                ]),
              ),
      );
      binding.attachRoot(
        _Surface(owner: surface, child: _Part(() => _throw('build'))),
      );
      final reports = owner.takeErrors();
      expect(reports.map((report) => report.exception), [
        _stateError('build'),
        _stateError('deep'),
      ]);
      expect(surface.asked, [same(reports.first)]);
      expect(
        _childOf(elementOf<_Life>()).component,
        _errorComponentOf(reports.last),
      );
    });

    test('only when it builds again is answered in the same way', () {
      var fails = false;
      final log = _LifeLog();
      final surface = _AnsweringOwner(
        (_) => _Life(
          log,
          describe: () => fails ? _throw('stand-in') : const Leaf('fine'),
        ),
      );
      binding.attachRoot(
        _Surface(owner: surface, child: _Part(() => _throw('build'))),
      );
      expect(takeExceptions(), [_stateError('build')]);
      final standIn = elementOf<_Life>();
      expect(_childOf(standIn).component, isA<Leaf>());

      fails = true;
      log.states.single.mark();
      owner.flush();
      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('stand-in'));
      expect(surface.asked, hasLength(1));
      expect(elementOf<_Life>(), same(standIn));
      expect(_childOf(standIn).component, _errorComponentOf(report));
    });

    test('in its initState has the error held above the render root', () {
      final surface = _AnsweringOwner(
        (_) => _Life(_LifeLog(), onInit: () => _throw('init')),
      );
      binding.attachRoot(
        _StandInPart(
          () => _Surface(owner: surface, child: _Part(() => _throw('build'))),
        ),
      );
      final reports = owner.takeErrors();
      // The part asks for one more stand-in, which fails too and is held above.
      expect(reports.map((report) => report.exception), [
        _stateError('build'),
        _stateError('init'),
        _stateError('init'),
      ]);
      expect(surface.asked, reports.take(2));
      expect(
        _childOf(elementOf<_StandInPart>()).component,
        _errorComponentOf(reports.last),
      );
    });
  });

  group('a document', () {
    test('shows a failed part as an error node between its siblings', () {
      final out = StringBuffer();
      binding.attachRoot(
        Document(
          painter: JsonPainter(out),
          child: Node(
            'root',
            children: [
              const Field('before', 1),
              _Part(() => _throw('first line\nsecond line')),
              const Field('after', 2),
            ],
          ),
        ),
      );
      final report = owner.takeErrors().single;
      expect(jsonDecode('$out'), {
        'root': {
          'before': 1,
          'error-1': {
            'message': 'Bad state: first line',
            'context': report.context,
          },
          'after': 2,
        },
      });
      expect(report.context, startsWith('building _Part#'));
    });

    group('with two failed parts under one node is painted without another '
        'report by', () {
      void show(DataPainter painter) {
        binding.attachRoot(
          Document(
            painter: painter,
            child: Node(
              'root',
              children: [
                _Part(() => _throw('one')),
                const Field('good', 1),
                _Part(() => _throw('two')),
              ],
            ),
          ),
        );
        expect(takeExceptions(), [_stateError('one'), _stateError('two')]);
      }

      final inOrder = stringContainsInOrder([
        'error-1',
        'Bad state: one',
        'good',
        'error-2',
        'Bad state: two',
      ]);

      test('JsonPainter', () {
        final out = StringBuffer();
        show(JsonPainter(out));
        expect('$out', inOrder);
        final root = (jsonDecode('$out') as Map)['root'] as Map;
        expect(root.keys, ['error-1', 'good', 'error-2']);
      });

      test('XmlPainter', () {
        final out = StringBuffer();
        show(XmlPainter(out));
        expect('$out', inOrder);
      });

      test('MarkdownPainter', () {
        final out = StringBuffer();
        show(MarkdownPainter(out));
        // It writes the fields of a node before its groups.
        expect(
          '$out',
          stringContainsInOrder([
            '- good: 1',
            '## error-1',
            '- message: Bad state: one',
            '## error-2',
            '- message: Bad state: two',
          ]),
        );
      });

      test('ChangePainter', () {
        final painter = ChangePainter();
        show(painter);
        final root = painter.current! as NodeSnapshot;
        expect(root.children.map((child) => child.name), [
          'error-1',
          'good',
          'error-2',
        ]);
      });
    });

    test('shows an ANSI escape in a message as U+FFFD, which XmlPainter '
        'writes', () {
      final out = StringBuffer();
      binding.attachRoot(
        Document(
          painter: XmlPainter(out),
          child: Node(
            'root',
            children: [
              _Part(() => throw const FormatException('\u001B[31mred')),
            ],
          ),
        ),
      );
      expect(takeExceptions(), [isFormatException]);
      expect('$out', contains('\uFFFD[31mred'));
      expect('$out', isNot(contains('\u001B')));
    });

    test('names the type of an exception that cannot say its text', () {
      final out = StringBuffer();
      binding.attachRoot(
        Document(
          painter: JsonPainter(out),
          child: _Part(() => throw const _CannotSay()),
        ),
      );
      final report = owner.takeErrors().single;
      expect(identical(report.exception, const _CannotSay()), isTrue);
      expect(jsonDecode('$out'), {
        'error-1': {'message': '_CannotSay', 'context': report.context},
      });
    });

    group('when a failed part builds again removes the error node and inserts '
        'the data of the part', () {
      void repairTo(Component repaired, Matcher inserted) {
        var fails = true;
        final painter = ChangePainter();
        binding.attachRoot(
          Document(
            painter: painter,
            child: Node(
              'root',
              children: [
                const Field('good', 1),
                _Part(() => fails ? _throw('build') : repaired),
              ],
            ),
          ),
        );
        expect(takeExceptions(), [_stateError('build')]);
        painter.take();

        fails = false;
        elementOf<_Part>().markNeedsRebuild();
        binding.pump();
        expect(
          painter.take().entries,
          unorderedEquals([
            isA<DataRemoved>().having(
              (entry) => entry.datum.name,
              'name',
              'error-1',
            ),
            isA<DataInserted>().having(
              (entry) => entry.datum,
              'datum',
              inserted,
            ),
          ]),
        );
        final root = painter.current! as NodeSnapshot;
        expect(root.children.map((child) => child.name), ['good', 'part']);
      }

      test('when that is a field', () {
        repairTo(
          const Field('part', 2),
          isA<FieldSnapshot>().having((datum) => datum.value, 'value', 2),
        );
      });

      test('when that is an unkeyed node, as the stand-in is', () {
        repairTo(
          const Node('part', children: [Field('x', 2)]),
          isA<NodeSnapshot>().having(
            (datum) => datum.children.single.name,
            'child',
            'x',
          ),
        );
      });
    });

    group('that is dropped by an error above it is replaced by', () {
      /// A document of its own whose child fails in `initState` once [fails].
      Component inner(DataPainter painter, bool Function() fails) => _Part(
        () => Document(
          painter: painter,
          child: fails()
              ? _Life(_LifeLog(), onInit: () => _throw('init'))
              : const Field('value', 1),
        ),
      );

      test('the error node of the document above, and its painter is not '
          'told', () {
        var fails = false;
        var paints = 0;
        final out = StringBuffer();
        binding.attachRoot(
          Document(
            painter: JsonPainter(out),
            child: Node(
              'root',
              children: [inner(RecordingPainter((_) => paints++), () => fails)],
            ),
          ),
        );
        expect(paints, 1);
        out.clear();

        fails = true;
        elementOf<_Part>().markNeedsRebuild();
        binding.pump();
        final report = owner.takeErrors().single;
        expect(report.exception, _stateError('init'));
        expect(paints, 1);
        expect(jsonDecode('$out'), {
          'root': {
            'error-1': {
              'message': 'Bad state: init',
              'context': report.context,
            },
          },
        });
      });

      test('an ErrorComponent with no renderer above', () {
        var fails = false;
        var paints = 0;
        binding.attachRoot(
          inner(RecordingPainter((_) => paints++), () => fails),
        );
        final part = elementOf<_Part>();
        fails = true;
        part.markNeedsRebuild();
        binding.pump();
        final report = owner.takeErrors().single;
        expect(report.exception, _stateError('init'));
        expect(_childOf(part).component, _errorComponentOf(report));
        expect(paints, 1);
      });
    });

    test('with a failed part beside its top datum is not painted until that '
        'part builds and shows no data', () {
      var fails = true;
      final roots = <String?>[];
      final painter = RecordingPainter(
        (context) => roots.add(context.root?.name),
      );
      binding.attachRoot(
        Document(
          painter: painter,
          child: Group([
            const Field('top', 1),
            _Part(() => fails ? _throw('build') : const Group([])),
          ]),
        ),
      );
      expect(takeExceptions(), [
        _stateError('build'),
        isStateError.having(
          (error) => error.message,
          'message',
          contains('[top, error-1]'),
        ),
      ]);
      expect(roots, isEmpty);

      fails = false;
      elementOf<_Part>().markNeedsRebuild();
      binding.pump();
      expect(roots, ['top']);
    });
  });

  late HostState host;

  void attach(Component scene) =>
      binding.attachRoot(Host(scene, (state) => host = state));

  void show(Component scene) {
    host.show(scene);
    binding.pump();
  }

  /// The one element whose component is [component] itself.
  Element elementWith(Component component) => elementsWhere(
    binding.rootElement!,
    (e) => identical(e.component, component),
  ).single;

  List<String> namesIn(ChangePainter painter) => [
    for (final child in (painter.current! as NodeSnapshot).children) child.name,
  ];

  /// The message and the context of the error node [name] of [painter].
  (Object?, Object?) errorIn(ChangePainter painter, String name) {
    final node =
        (painter.current! as NodeSnapshot).children.singleWhere(
              (child) => child.name == name,
            )
            as NodeSnapshot;
    final [message, context] = node.children.cast<FieldSnapshot>();
    return (message.value, context.value);
  }

  group('a failed part that a GlobalKey moves', () {
    var builds = 0;
    setUp(() => builds = 0);

    Component failing(String message, {Key? key}) => _Part(() {
      builds++;
      throw StateError(message);
    }, key: key);

    for (final sourceFirst in [true, false]) {
      test('to another document is shown there beside the failure it already '
          'shows, with the source ${sourceFirst ? 'before' : 'after'} it', () {
        final moved = failing('moved', key: GlobalKey());
        final other = failing('other');
        final source = ChangePainter();
        final destination = ChangePainter();
        Component scene({required bool hasMoved}) {
          final from = Document(
            painter: source,
            child: Node(
              'source',
              children: [const Field('good', 1), if (!hasMoved) moved],
            ),
          );
          final to = Document(
            painter: destination,
            child: Node('destination', children: [other, if (hasMoved) moved]),
          );
          return Group(sourceFirst ? [from, to] : [to, from]);
        }

        attach(scene(hasMoved: false));
        binding.pump();
        final reports = owner.takeErrors();
        expect(reports, hasLength(2));
        expect(builds, 2);
        final report = reports.singleWhere(
          (report) => '${report.exception}' == 'Bad state: moved',
        );
        expect(namesIn(source), ['good', 'error-1']);
        expect(namesIn(destination), ['error-1']);

        show(scene(hasMoved: true));
        expect(namesIn(source), ['good']);
        expect(namesIn(destination), ['error-1', 'error-2']);
        expect(errorIn(destination, 'error-1').$1, 'Bad state: other');
        expect(errorIn(destination, 'error-2'), (
          'Bad state: moved',
          report.context,
        ));
        expect(owner.errors, isEmpty);
        expect(builds, 2);
      });
    }

    test('from outside every renderer into a document is shown there, from '
        'the first report', () {
      final moved = failing('moved', key: GlobalKey());
      final painter = ChangePainter();
      Component scene({required bool hasMoved}) => Group([
        Group([if (!hasMoved) moved]),
        Document(
          painter: painter,
          child: Node(
            'root',
            children: [const Field('good', 1), if (hasMoved) moved],
          ),
        ),
      ]);

      attach(scene(hasMoved: false));
      binding.pump();
      final report = owner.takeErrors().single;
      expect(builds, 1);

      show(scene(hasMoved: true));
      expect(namesIn(painter), ['good', 'error-1']);
      expect(errorIn(painter, 'error-1'), ('Bad state: moved', report.context));
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });

    test('out of every renderer has an ErrorComponent of the first report', () {
      final moved = failing('moved', key: GlobalKey());
      final painter = ChangePainter();
      Component scene({required bool hasMoved}) => Group([
        Group([if (hasMoved) moved]),
        Document(
          painter: painter,
          child: Node('root', children: [if (!hasMoved) moved]),
        ),
      ]);

      attach(scene(hasMoved: false));
      binding.pump();
      final report = owner.takeErrors().single;
      expect(builds, 1);

      show(scene(hasMoved: true));
      expect(_childOf(elementWith(moved)).component, _errorComponentOf(report));
      expect(namesIn(painter), isEmpty);
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });

    test('inside a node that moves with it is asked for again once, for the '
        'outermost stand-in', () {
      final moved = failing('moved', key: GlobalKey());
      final first = _AnsweringOwner(
        (_) => _StandInPart(() => _throw('stand-in')),
      );
      final second = _AnsweringOwner((_) => const Leaf('second'));
      final carried = Group([moved], key: GlobalKey());
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) carried])),
        _Surface(owner: second, child: Group([if (hasMoved) carried])),
      ]);

      attach(scene(hasMoved: false));
      final reports = owner.takeErrors();
      expect(reports, hasLength(2));
      expect(builds, 1);
      expect(second.asked, isEmpty);

      show(scene(hasMoved: true));
      expect(second.asked, [same(reports.first)]);
      expect(first.asked, [same(reports.first)]);
      expect(_childOf(elementWith(moved)).component, isA<Leaf>());
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });

    test(
      'inside a node with another one has each of the two asked for again',
      () {
        final one = failing('one', key: GlobalKey());
        final two = failing('two', key: GlobalKey());
        final first = _AnsweringOwner((_) => const Leaf('first'));
        final second = _AnsweringOwner((_) => const Leaf('second'));
        final carried = Group([one, two], key: GlobalKey());
        Component scene({required bool hasMoved}) => Group([
          _Surface(owner: first, child: Group([if (!hasMoved) carried])),
          _Surface(owner: second, child: Group([if (hasMoved) carried])),
        ]);

        attach(scene(hasMoved: false));
        final reports = owner.takeErrors();
        expect(reports, hasLength(2));

        show(scene(hasMoved: true));
        expect(second.asked, reports);
        for (final part in [one, two]) {
          expect(
            _childOf(elementWith(part)).component,
            isA<Leaf>().having((leaf) => leaf.tag, 'tag', 'second'),
          );
        }
        expect(owner.errors, isEmpty);
        expect(builds, 2);
      },
    );

    test('drops a stand-in that is never activated at the new place and is '
        'disposed when the flush ends', () {
      final moved = failing('moved', key: GlobalKey());
      final log = _LifeLog();
      final first = _AnsweringOwner((_) => _Life(log));
      final second = _AnsweringOwner((_) => const Leaf('second'));
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) moved])),
        _Surface(owner: second, child: Group([if (hasMoved) moved])),
      ]);

      attach(scene(hasMoved: false));
      expect(owner.takeErrors(), hasLength(1));
      expect(builds, 1);
      expect(log.events, ['init 1']);

      show(scene(hasMoved: true));
      expect(log.events, ['init 1', 'dispose 1']);
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });

    test('with another component is built again, and the renderer is asked '
        'for that failure alone', () {
      final key = GlobalKey();
      final before = failing('before', key: key);
      final after = failing('after', key: key);
      final first = _AnsweringOwner((_) => const Leaf('first'));
      final second = _AnsweringOwner((_) => const Leaf('second'));
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) before])),
        _Surface(owner: second, child: Group([if (hasMoved) after])),
      ]);

      attach(scene(hasMoved: false));
      expect(takeExceptions(), [_stateError('before')]);
      expect(builds, 1);

      show(scene(hasMoved: true));
      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('after'));
      expect(second.asked, [same(report)]);
      expect(builds, 2);
    });

    test('beneath a stand-in has an ErrorComponent of the first report, and '
        'the renderer is not asked for it', () {
      final moved = failing('moved', key: GlobalKey());
      final other = failing('other');
      final first = _AnsweringOwner((_) => const Leaf('first'));
      final second = _AnsweringOwner((_) => Group([moved]));
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) moved])),
        _Surface(owner: second, child: Group([if (hasMoved) other])),
      ]);

      attach(scene(hasMoved: false));
      final report = owner.takeErrors().single;
      expect(builds, 1);

      show(scene(hasMoved: true));
      final otherReport = owner.takeErrors().single;
      expect(otherReport.exception, _stateError('other'));
      expect(second.asked, [same(otherReport)]);
      expect(_childOf(elementWith(moved)).component, _errorComponentOf(report));
      expect(builds, 2);
    });

    test('beneath a stand-in keeps the ErrorComponent it had with no renderer '
        'above', () {
      final moved = failing('moved', key: GlobalKey());
      final other = failing('other');
      final second = _AnsweringOwner((_) => Group([moved]));
      Component scene({required bool hasMoved}) => Group([
        Group([if (!hasMoved) moved]),
        _Surface(owner: second, child: Group([if (hasMoved) other])),
      ]);

      attach(scene(hasMoved: false));
      final report = owner.takeErrors().single;
      final standIn = _childOf(elementWith(moved));
      expect(standIn.component, _errorComponentOf(report));

      show(scene(hasMoved: true));
      expect(owner.takeErrors().single.exception, _stateError('other'));
      expect(_childOf(elementWith(moved)), same(standIn));
      expect(builds, 2);
    });

    test('with its whole document, beneath a stand-in of another renderer, '
        'keeps what its own renderer answered', () {
      final key = GlobalKey();
      final part = failing('moved');
      final document = Document(
        painter: ChangePainter(),
        key: key,
        child: Node('root', children: [part]),
      );
      final other = _Part(() => _throw('other'));
      final surface = _AnsweringOwner((_) => Group([document]));
      Component scene({required bool hasMoved}) => Group([
        Group([if (!hasMoved) document]),
        _Surface(owner: surface, child: Group([if (hasMoved) other])),
      ]);

      attach(scene(hasMoved: false));
      binding.pump();
      expect(owner.takeErrors(), hasLength(1));
      final standIn = _childOf(elementWith(part));

      show(scene(hasMoved: true));
      expect(takeExceptions(), [_stateError('other')]);
      expect(_childOf(elementWith(part)), same(standIn));
      expect((standIn.component as Node).name, 'error-1');
      expect(builds, 1);
    });

    test('under a renderer whose answer throws has that error held above, and '
        'its first renderer answers when it goes back', () {
      final moved = failing('moved', key: GlobalKey());
      final painter = ChangePainter();
      final from = _Part(
        () => Document(
          painter: painter,
          child: Node('source', children: [const Field('good', 1), moved]),
        ),
      );
      final second = _AnsweringOwner((_) => _throw('answer'));
      Component scene({required bool hasMoved}) => Group([
        from,
        _StandInPart(
          () => _Surface(owner: second, child: Group([if (hasMoved) moved])),
        ),
      ]);

      attach(scene(hasMoved: false));
      binding.pump();
      final report = owner.takeErrors().single;
      expect(builds, 1);

      show(scene(hasMoved: true));
      final answerReport = owner.takeErrors().single;
      expect(answerReport.exception, _stateError('answer'));
      expect(second.asked, [same(report)]);
      expect(
        _childOf(elementOf<_StandInPart>()).component,
        _errorComponentOf(answerReport),
      );
      expect(namesIn(painter), ['good', 'error-2']);
      expect(errorIn(painter, 'error-2'), ('Bad state: moved', report.context));
      expect(builds, 1);
    });

    test('under a renderer whose stand-in cannot mount is answered once more, '
        'as at a mount', () {
      final moved = failing('moved', key: GlobalKey());
      final first = _AnsweringOwner((_) => const Leaf('first'));
      late final _AnsweringOwner second;
      second = _AnsweringOwner(
        (_) => second.asked.length > 1
            ? const Leaf('second')
            : _Life(_LifeLog(), onInit: () => _throw('init')),
      );
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) moved])),
        _Surface(owner: second, child: Group([if (hasMoved) moved])),
      ]);

      attach(scene(hasMoved: false));
      final report = owner.takeErrors().single;
      expect(builds, 1);

      show(scene(hasMoved: true));
      final initReport = owner.takeErrors().single;
      expect(initReport.exception, _stateError('init'));
      expect(second.asked, [same(report), same(initReport)]);
      expect(_childOf(elementWith(moved)).component, isA<Leaf>());
      expect(builds, 1);
    });

    test('beneath a state that its move builds again is shown there from the '
        'first report when it is given the identical component', () {
      final part = failing('moved');
      var stateBuilds = 0;
      final state = _Life(
        _LifeLog(),
        describe: () {
          stateBuilds++;
          return part;
        },
        key: GlobalKey(),
      );
      final first = _AnsweringOwner((_) => const Leaf('first'));
      final second = _AnsweringOwner((_) => const Leaf('second'));
      Component scene({required bool hasMoved}) => Group([
        _Surface(owner: first, child: Group([if (!hasMoved) state])),
        _Surface(owner: second, child: Group([if (hasMoved) state])),
      ]);

      attach(scene(hasMoved: false));
      final report = owner.takeErrors().single;
      expect((stateBuilds, builds), (1, 1));

      show(scene(hasMoved: true));
      expect((stateBuilds, builds), (2, 1));
      expect(second.asked, [same(report)]);
      expect(_childOf(elementWith(part)).component, isA<Leaf>());
      expect(owner.errors, isEmpty);
    });

    group(
      'and that its move has built again is shown from that build alone:',
      () {
        Never fail() {
          builds++;
          throw StateError('build $builds');
        }

        final parts = <String, Component Function()>{
          'a stateful one': () =>
              _Life(_LifeLog(), describe: fail, key: GlobalKey()),
          'a provider': () => Provider<String>.value(
            value: 'value',
            key: GlobalKey(),
            child: _Life(_LifeLog(), onInit: fail),
          ),
          'one that read an inherited value': () =>
              _Reads(fail, key: GlobalKey()),
        };
        for (final MapEntry(key: what, value: make) in parts.entries) {
          test(what, () {
            final moved = make();
            final other = _Part(() => _throw('other'));
            final source = ChangePainter();
            final destination = ChangePainter();
            Component scene({required bool hasMoved}) => Group([
              Document(
                painter: source,
                child: Node(
                  'source',
                  children: [const Field('good', 1), if (!hasMoved) moved],
                ),
              ),
              Document(
                painter: destination,
                child: Node(
                  'destination',
                  children: [other, if (hasMoved) moved],
                ),
              ),
            ]);

            attach(scene(hasMoved: false));
            binding.pump();
            expect(owner.takeErrors(), hasLength(2));
            expect(builds, 1);
            expect(namesIn(destination), ['error-1']);

            show(scene(hasMoved: true));
            final report = owner.takeErrors().single;
            expect(report.exception, _stateError('build 2'));
            expect(builds, 2);
            expect(namesIn(source), ['good']);
            expect(namesIn(destination), ['error-1', 'error-2']);
            expect(errorIn(destination, 'error-2'), (
              'Bad state: build 2',
              report.context,
            ));
          });
        }

        test('one that builds well there, and no renderer is asked', () {
          final moved = _Life(
            _LifeLog(),
            describe: () =>
                ++builds == 1 ? _throw('build') : const Leaf('good'),
            key: GlobalKey(),
          );
          final first = _AnsweringOwner((_) => const Leaf('first'));
          final second = _AnsweringOwner((_) => const Leaf('second'));
          Component scene({required bool hasMoved}) => Group([
            _Surface(owner: first, child: Group([if (!hasMoved) moved])),
            _Surface(owner: second, child: Group([if (hasMoved) moved])),
          ]);

          attach(scene(hasMoved: false));
          expect(takeExceptions(), [_stateError('build')]);
          expect(builds, 1);

          show(scene(hasMoved: true));
          expect(builds, 2);
          expect(second.asked, isEmpty);
          expect(
            _childOf(elementWith(moved)).component,
            isA<Leaf>().having((leaf) => leaf.tag, 'tag', 'good'),
          );
          expect(owner.errors, isEmpty);
        });
      },
    );
  });

  group('a failed part keeps its stand-in when a GlobalKey moves it', () {
    var builds = 0;
    setUp(() => builds = 0);

    Component failing({Key? key}) => _Part(() {
      builds++;
      throw StateError('moved');
    }, key: key);

    test('inside one document', () {
      final moved = failing(key: GlobalKey());
      final painter = ChangePainter();
      Component scene({required bool hasMoved}) => Document(
        painter: painter,
        child: Node(
          'root',
          children: [
            Node('a', children: [if (!hasMoved) moved]),
            Node('b', children: [if (hasMoved) moved]),
          ],
        ),
      );

      attach(scene(hasMoved: false));
      binding.pump();
      expect(owner.takeErrors(), hasLength(1));
      final standIn = _childOf(elementWith(moved));

      show(scene(hasMoved: true));
      expect(_childOf(elementWith(moved)), same(standIn));
      expect((standIn.component as Node).name, 'error-1');
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });

    test('with its whole document', () {
      final document = Document(
        painter: ChangePainter(),
        key: GlobalKey(),
        child: Node('root', children: [failing()]),
      );
      Component scene({required bool hasMoved}) => Group([
        Group([if (!hasMoved) document]),
        Group([if (hasMoved) document]),
      ]);

      attach(scene(hasMoved: false));
      binding.pump();
      expect(owner.takeErrors(), hasLength(1));
      final standIn = _childOf(elementOf<_Part>());

      show(scene(hasMoved: true));
      expect(_childOf(elementOf<_Part>()), same(standIn));
      expect(standIn.active, isTrue);
      expect(owner.errors, isEmpty);
      expect(builds, 1);
    });
  });

  group('the shipped prose says what stands in place of a failed part:', () {
    Matcher says(List<String> phrases, {List<String> not = const []}) => allOf([
      for (final phrase in phrases) contains(phrase),
      for (final phrase in not) isNot(contains(phrase)),
    ]);

    test('the doc of DataPainter', () {
      expect(
        _docAbove('lib/src/data_renderer.dart', 'abstract class DataPainter'),
        says(
          [
            'error-<n>',
            'message',
            'context',
            'a second datum at the top',
            'its painter is not told',
          ],
          not: ['which has no data', 'costs no document its paint'],
        ),
      );
    });

    test('the doc of ErrorComponent', () {
      expect(
        _docAbove('lib/src/error_component.dart', 'class ErrorComponent'),
        says(
          ['buildErrorComponent', 'moves that element under another renderer'],
          not: ['under every renderer'],
        ),
      );
    });

    test('the README', () {
      const heading = '## When a build throws';
      final lines = const LineSplitter().convert(_source('README.md'));
      final section = lines
          .skipWhile((line) => line != heading)
          .skip(1)
          .takeWhile((line) => !line.startsWith('## '));
      expect(
        _folded(section),
        says(
          [
            'error-<n>',
            'line of text',
            'ErrorComponent',
            'failed part under another renderer',
          ],
          not: ['under every renderer'],
        ),
      );
    });
  });

  group('the text of an error node', () {
    (Object?, Object?) textOf(TreeErrorDetails details) {
      final document = DocumentOwner(RecordingPainter((_) {}));
      // The holding element is its only caller.
      // ignore: invalid_use_of_protected_member
      final node = document.buildErrorComponent(details) as Node;
      expect(node.key, isNull);
      expect(node.name, 'error-1');
      final [message, context] = node.children.cast<Field>();
      expect((message.name, context.name), ('message', 'context'));
      return (message.value, context.value);
    }

    final cases = <String, (String, String)>{
      'U+0000': ('a\u0000b', 'a\uFFFDb'),
      'a tab': ('a\tb', 'a\uFFFDb'),
      'U+001F': ('a\u001Fb', 'a\uFFFDb'),
      'a space, which stays': ('a b', 'a b'),
      'U+007E, which stays': ('a~b', 'a~b'),
      'U+007F': ('a\u007Fb', 'a\uFFFDb'),
      'U+009F': ('a\u009Fb', 'a\uFFFDb'),
      'U+00A0, which stays': ('a\u00A0b', 'a\u00A0b'),
      'a high surrogate alone': ('a\uD83Db', 'a\uFFFDb'),
      'a low surrogate alone': ('a\uDE00b', 'a\uFFFDb'),
      'a surrogate pair, which stays': ('a\u{1F600}b', 'a\u{1F600}b'),
      'U+FFFD, which stays': ('a\uFFFDb', 'a\uFFFDb'),
      'U+FFFE': ('a\uFFFEb', 'a\uFFFDb'),
      'U+FFFF': ('a\uFFFFb', 'a\uFFFDb'),
      'two in a row, one for each': ('\u0001\u0002', '\uFFFD\uFFFD'),
    };
    for (final MapEntry(key: what, value: (given, shown)) in cases.entries) {
      test('is written for $what', () {
        expect(textOf(TreeErrorDetails(exception: _Says(given))), (shown, ''));
        expect(
          textOf(TreeErrorDetails(exception: const _Says(''), context: given)),
          ('', shown),
        );
      });
    }

    test('is the first line of the message only', () {
      for (final end in ['\n', '\r\n', '\r']) {
        expect(textOf(TreeErrorDetails(exception: _Says('one${end}two$end'))), (
          'one',
          '',
        ));
      }
    });

    test('is not how a field of the author is written', () {
      const value = 'a\u001B\uFFFFb';
      RenderData? root;
      binding.attachRoot(
        Document(
          painter: RecordingPainter((context) => root = context.root),
          child: const Field('own', value),
        ),
      );
      expect((root! as RenderField).value, value);
    });
  });
}
