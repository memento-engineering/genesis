// What stands in place of a subtree whose build threw: what the renderer
// above it says, or an ErrorComponent.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart' show Leaf, elementsWhere;
import 'src/painting_render_owner.dart';
import 'src/recording_build_owner.dart';

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe);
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
  const _Life(this.log, {this.onInit, this.describe});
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
  Component build(BuildContext context) =>
      component.describe?.call() ?? const Leaf('alive');
  @override
  void dispose() => component.log.events.add('dispose $_number');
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
      'of its type', () {
    var fails = true;
    final log = _LifeLog();
    binding.attachRoot(
      _Surface(
        owner: _AnsweringOwner((_) => _Life(log)),
        child: _Part(() => fails ? _throw('build') : _Life(log)),
      ),
    );
    expect(takeExceptions(), [_stateError('build')]);
    expect(log.events, ['init 1']);

    fails = false;
    elementOf<_Part>().markNeedsRebuild();
    owner.flush();
    expect(log.events, ['init 1', 'init 2', 'dispose 1']);
    expect(log.states, hasLength(2));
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
      expect(reports.first.exception, _stateError('build'));
      expect(
        _childOf(elementOf<_StandInPart>()).component,
        isA<ErrorComponent>(),
      );
    });
  });
}
