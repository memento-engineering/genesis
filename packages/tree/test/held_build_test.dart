// Where the error of a build or of a hook is held, and what stands in its
// place. Also run with `dart run`, where assertions are off.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Builds what [describe] returns.
class _Part extends StatelessComponent {
  const _Part(this.describe);
  final Component Function(BuildContext context) describe;
  @override
  Component build(BuildContext context) => describe(context);
}

/// Logs its life, and runs a hook at each point of it.
class _Life extends StatefulComponent {
  const _Life(
    this.label,
    this.log, {
    this.onInit,
    this.onDependencies,
    this.onBuild,
    this.onCreate,
    super.key,
  });
  final String label;
  final List<String> log;
  final void Function()? onInit;
  final void Function(BuildContext context)? onDependencies;
  final Component Function(_LifeState state)? onBuild;
  final void Function(_LifeState state)? onCreate;
  @override
  State<_Life> createState() {
    final state = _LifeState();
    onCreate?.call(state);
    return state;
  }
}

class _LifeState extends State<_Life> {
  void mark() => setState(() {});
  @override
  void initState() {
    component.log.add('init ${component.label}');
    component.onInit?.call();
  }

  @override
  void didChangeDependencies() => component.onDependencies?.call(context);
  @override
  Component build(BuildContext context) =>
      component.onBuild?.call(this) ?? Leaf(component.label);
  @override
  void dispose() => component.log.add('dispose ${component.label}');
}

class _HookPart extends HookComponent {
  const _HookPart(this.describe);
  final Component Function() describe;
  @override
  Component build(HookBuildContext context) => describe();
}

class _Base extends InheritedProvider<String> {
  const _Base(this.describe, {super.child});
  final Component Function(Component child) describe;
  @override
  InheritedProviderState<String, _Base> createState() => _BaseState();
}

class _BaseState extends InheritedProviderState<String, _Base> {
  @override
  void initState() => setValue('provided');
  @override
  Component buildWithChild(BuildContext context, Component child) =>
      component.describe(child);
}

class _Link extends SingleChildStatelessComponent {
  const _Link();
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
}

/// A link of a chain whose element cannot be made.
class _BrokenLink extends SingleChildStatelessComponent {
  const _BrokenLink();
  @override
  SingleChildStatelessElement createElement() => throw StateError('link');
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
}

/// A link whose own rebuild throws outside its build while [fails].
class _FailingLink extends SingleChildStatelessComponent {
  const _FailingLink(this.fails);
  final bool Function() fails;
  @override
  SingleChildStatelessElement createElement() => _FailingLinkElement(this);
  @override
  Component buildWithChild(BuildContext context, Component child) => child;
}

class _FailingLinkElement extends SingleChildStatelessElement {
  _FailingLinkElement(super.component);
  @override
  void performRebuild() {
    if ((component as _FailingLink).fails()) throw StateError('link update');
    super.performRebuild();
  }
}

List<Element> _childrenOf(Element element) {
  final children = <Element>[];
  element.visitChildren(children.add);
  return children;
}

Element _childOf(Element element) => _childrenOf(element).single;

String _describe(Element element) =>
    '${element.component.runtimeType}#${element.elementId}';

Matcher _stateError(String message) =>
    isA<StateError>().having((e) => e.message, 'message', message);

Matcher _standInFor(TreeErrorDetails report) => isA<ErrorComponent>().having(
  (component) => component.details,
  'details',
  same(report),
);

void main() {
  late RecordingBuildOwner owner;
  late List<String> log;

  setUp(() {
    owner = RecordingBuildOwner();
    log = [];
  });
  tearDown(() {
    owner.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });

  group('a build that throws on a rebuild', () {
    late bool fails;
    late Element root;
    late Element part;

    setUp(() {
      fails = false;
      root = owner.mountRoot(
        Node(
          'root',
          children: [
            _Part(
              (_) => fails
                  ? throw StateError('build')
                  : _Life('outer', log, onBuild: (_) => _Life('inner', log)),
            ),
            const Leaf('sibling'),
          ],
        ),
      );
      part = _childrenOf(root).first;
      log.clear();
    });

    test('is held outside a flush when the callback that is told of the drop '
        'throws too, and both errors are reported', () {
      final old = _childOf(part);
      fails = true;
      var announced = 0;
      owner.onNeedsFlush = () {
        announced++;
        throw StateError('driver');
      };
      part.update(part.component);
      expect(announced, 1);
      final standIn = _childOf(part).component;
      expect(old.active, isFalse);

      owner.onNeedsFlush = null;
      owner.flush();
      final reports = owner.takeErrors();
      expect(reports.map((report) => report.exception), [
        _stateError('build'),
        _stateError('driver'),
      ]);
      for (final report in reports) {
        expect(report.context, 'building ${_describe(part)}');
        expect(report.elements.first, _describe(part));
      }
      expect(standIn, _standInFor(reports.first));
      expect(_childOf(part).component, same(standIn));
      expect(log, ['dispose inner', 'dispose outer']);
    });

    test('is held at that element, and its old child is disposed in that '
        'flush', () {
      final old = _childOf(part);
      fails = true;
      part.markNeedsRebuild();
      final rebuilt = owner.flush();

      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('build'));
      expect(report.context, 'building ${_describe(part)}');
      expect(report.elements, [_describe(part), _describe(root)]);
      expect(rebuilt, [part]);
      expect(part.active, isTrue);
      expect(_childOf(part).component, _standInFor(report));
      expect(old.mounted, isFalse);
      expect(log, ['dispose inner', 'dispose outer']);
      expect(owner.needsFlush, isFalse);
    });

    test('is not built again before its next ordinary rebuild, which mounts '
        'the subtree fresh', () {
      fails = true;
      part.markNeedsRebuild();
      owner.flush();
      final standIn = _childOf(part);
      owner.takeErrors();
      log.clear();

      fails = false;
      expect(owner.flush(), isEmpty);
      // The parent hands it the identical component, which skips it.
      root.markNeedsRebuild();
      expect(owner.flush(), [root]);
      expect(_childOf(part), same(standIn));
      expect(log, isEmpty);

      part.markNeedsRebuild();
      owner.flush();
      expect(log, ['init outer', 'init inner']);
      expect(standIn.mounted, isFalse);
      expect(_childOf(part).component, isA<_Life>());
    });

    test('gets another stand-in when it throws again', () {
      fails = true;
      part.markNeedsRebuild();
      owner.flush();
      final first = _childOf(part);
      part.markNeedsRebuild();
      owner.flush();

      final reports = owner.takeErrors();
      expect(reports, hasLength(2));
      expect(_childOf(part), isNot(same(first)));
      expect(_childOf(part).component, _standInFor(reports.last));
    });
  });

  group('an initState that throws at a mount', () {
    test('costs the parent its whole child, and the element is not found by '
        'its key', () {
      final key = GlobalKey();
      late HostState host;
      var fails = true;
      Component keyed() => _Life(
        'keyed',
        log,
        key: key,
        onInit: () => fails ? throw StateError('init') : null,
      );
      final root = owner.mountRoot(
        Node(
          'root',
          children: [
            _Part((_) => Node('between', children: [keyed()])),
            Host(const Leaf('host'), (state) => host = state),
          ],
        ),
      );
      final report = owner.takeErrors().single;
      final part = _childrenOf(root).first;
      expect(report.exception, _stateError('init'));
      expect(report.context, 'building ${_describe(part)}');
      expect(_childOf(part).component, _standInFor(report));

      // Shown elsewhere, the key makes a new element.
      fails = false;
      log.clear();
      host.show(keyed());
      owner.flush();
      expect(log, ['init keyed']);
    });

    test('costs its sibling its place too, and a build that throws does '
        'not', () {
      late HostState host;
      final root = owner.mountRoot(
        Host(
          Node(
            'node',
            children: [
              _Life('first', log),
              _Life('second', log, onInit: () => throw StateError('init')),
            ],
          ),
          (state) => host = state,
        ),
      );
      var report = owner.takeErrors().single;
      expect(_childOf(root).component, _standInFor(report));
      expect(log, containsAll(<String>['dispose first', 'dispose second']));

      host.show(
        Node(
          'node',
          children: [
            _Life('first', log),
            _Life('second', log, onBuild: (_) => throw StateError('build')),
          ],
        ),
      );
      owner.flush();
      report = owner.takeErrors().single;
      final children = _childrenOf(_childOf(root));
      expect(_childOf(children.first).component, isA<Leaf>());
      expect(_childOf(children.last).component, _standInFor(report));
    });
  });

  group('a didChangeDependencies that throws from the dirty queue', () {
    test('is reported, nothing is put in place, the next element is built, '
        'and the hook is owed', () {
      late HostState host;
      var fails = false;
      final seen = <String>[];
      late _LifeState failing;
      late _LifeState next;
      final watchers = Node(
        'watchers',
        children: [
          _Life(
            'failing',
            log,
            onCreate: (state) => failing = state,
            onDependencies: (context) {
              seen.add('failing ${context.watch<int>()}');
              if (fails) throw StateError('dependencies');
            },
          ),
          _Life(
            'next',
            log,
            onCreate: (state) => next = state,
            onDependencies: (context) =>
                seen.add('next ${context.watch<int>()}'),
          ),
        ],
      );
      final root = owner.mountRoot(
        Host(
          Provider<int>.value(value: 1, child: watchers),
          (state) => host = state,
        ),
      );
      final failingElement = elementsWhere(
        root,
        (e) => e.component is _Life,
      ).first;
      final child = _childOf(failingElement);
      seen.clear();
      fails = true;
      host.show(Provider<int>.value(value: 2, child: watchers));
      final rebuilt = owner.flush();

      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('dependencies'));
      expect(report.context, 'while rebuilding dirty elements');
      expect(report.elements.first, _describe(failingElement));
      expect(report.elements.last, _describe(root));
      expect(_childOf(failingElement), same(child));
      expect(seen, ['failing 2', 'next 2']);
      expect(rebuilt, contains(failingElement));
      expect(owner.needsFlush, isFalse);

      // Nothing of what it watched changed since.
      fails = false;
      seen.clear();
      failing.mark();
      next.mark();
      owner.flush();
      expect(seen, ['failing 2']);
    });
  });

  test('setState called during a build is held at the element that was '
      'building', () {
    late _LifeState state;
    var marks = false;
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          _Life(
            'self',
            log,
            onCreate: (s) => state = s,
            onBuild: (self) {
              if (marks) self.mark();
              return const Leaf('built');
            },
          ),
          const Leaf('sibling'),
        ],
      ),
    );
    marks = true;
    state.mark();
    owner.flush();

    final report = owner.takeErrors().single;
    final self = _childrenOf(root).first;
    expect(
      report.exception,
      isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('setState during build'),
      ),
    );
    expect(report.context, 'building ${_describe(self)}');
    expect(_childOf(self).component, _standInFor(report));
    expect(owner.needsFlush, isFalse);
  });

  group('a root', () {
    final roots = <String, Component Function(List<String> log)>{
      'whose initState throws': (log) =>
          _Life('root', log, onInit: () => throw StateError('mount')),
      'with many children, one of whose initState throws': (log) => Node(
        'root',
        children: [_Life('root', log, onInit: () => throw StateError('mount'))],
      ),
    };
    for (final MapEntry(key: name, value: make) in roots.entries) {
      test('$name does not mount', () {
        expect(() => owner.mountRoot(make(log)), throwsA(_stateError('mount')));
        expect(owner.hasRoot, isFalse);
        expect(log, ['init root', 'dispose root']);

        log.clear();
        final binding = TreeBinding(owner: owner);
        addTearDown(binding.dispose);
        expect(
          () => binding.attachRoot(make(log)),
          throwsA(_stateError('mount')),
        );
        expect(binding.rootElement, isNull);
        expect(log, ['init root', 'dispose root']);
      });
    }

    test('that is stateless and whose build throws is mounted with a '
        'stand-in', () {
      final root = owner.mountRoot(const Bomb());
      expect(_childOf(root).component, _standInFor(owner.takeErrors().single));
      owner.unmountRoot();

      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      binding.attachRoot(const Bomb());
      expect(
        _childOf(binding.rootElement!).component,
        _standInFor(owner.takeErrors().single),
      );
    });
  });

  group('every kind of element with one child holds', () {
    Component leafless() => const Nest(children: []);
    Component broken() =>
        _Life('broken', [], onInit: () => throw StateError('beneath'));
    Never fail() => throw StateError('own');

    // The component under test, once for each of the two tries.
    final own = <String, Component Function()>{
      'stateless': () => _Part((_) => fail()),
      'stateful': () => _Life('own', [], onBuild: (_) => fail()),
      'hook': () => _HookPart(fail),
      'provider': () => _Base((_) => fail(), child: const Leaf('child')),
      'provider without a child': () => _Base((child) => child),
      'Nest': leafless,
    };
    final beneath = <String, Component Function()>{
      'stateless': () => _Part((_) => broken()),
      'stateful': () => _Life('own', [], onBuild: (_) => broken()),
      'hook': () => _HookPart(broken),
      'inherited': () => InheritedComponent<int>(value: 1, child: broken()),
      'provider': () => _Base((child) => child, child: broken()),
      'Nest': () => Nest(children: const [], child: broken()),
    };

    for (final (label, cases) in [
      ('an error of its own', own),
      ('one that rises from beneath', beneath),
    ]) {
      for (final MapEntry(key: name, value: make) in cases.entries) {
        test('$label: $name', () {
          final root = owner.mountRoot(make());
          final report = owner.takeErrors().single;
          expect(report.context, 'building ${_describe(root)}');
          expect(_childOf(root).component, _standInFor(report));
        });
      }
    }

    test('a link of a Nest', () {
      final root = owner.mountRoot(
        const Nest(children: [_Link(), _BrokenLink()], child: Leaf('leaf')),
      );
      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('link'));
      // The outer link stands, and the inner one shows the stand-in.
      expect(elementsWhere(root, (e) => e.component is _Link), hasLength(1));
      final standIn = elementsWhere(root, (e) => e.component is ErrorComponent);
      expect(standIn.single.component, _standInFor(report));
    });

    test('a link of a Nest whose downstream alone changed', () {
      late HostState host;
      var fails = false;
      final failing = _FailingLink(() => fails);
      Component chain(String leaf) =>
          Nest(children: [failing], child: Leaf(leaf));
      final root = owner.mountRoot(
        Host(chain('first'), (state) => host = state),
      );
      fails = true;
      host.show(chain('second'));
      owner.flush();
      final report = owner.takeErrors().single;
      expect(report.exception, _stateError('link update'));
      final standIn = elementsWhere(root, (e) => e.component is ErrorComponent);
      expect(standIn.single.component, _standInFor(report));

      fails = false;
      host.show(chain('third'));
      owner.flush();
      expect(
        elementsWhere(
          root,
          (e) => e.component is Leaf,
        ).map((e) => (e.component as Leaf).tag),
        ['third'],
      );
    });

    test('and the wrapper of a binding holds nothing', () {
      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      expect(
        () => binding.attachRoot(broken()),
        throwsA(_stateError('beneath')),
      );
      expect(owner.hasRoot, isFalse);
    });
  });
}
