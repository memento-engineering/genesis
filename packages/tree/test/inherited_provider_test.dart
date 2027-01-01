// The public base of a provider: the order of its hooks, when a change of its
// value takes effect, who is told, and when a value is disposed. Everything is
// asserted on one provider that records its hooks and runs what a test gives
// it in them.
import 'dart:io';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/inherited_provider.dart'
    show runInInitStatePhase;
import 'package:test/test.dart';

import 'src/fixtures.dart';

/// A value that is equal to another of the same [name] and not identical.
final class _Foo {
  _Foo(this.name);
  final String name;

  @override
  bool operator ==(Object other) => other is _Foo && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

final class _Boom implements Exception {
  const _Boom(this.where);
  final String where;
}

typedef _Hook = void Function(_RecordingState state);

/// What a [_Recording] records, and what a test runs in its hooks.
final class _Script {
  final List<String> log = [];

  /// The pairs `updateShouldNotify` was asked about.
  final List<String> asked = [];
  late _RecordingState state;

  _Hook? onInit;
  _Hook? onDependencies;
  void Function(_RecordingState state, _Recording old)? onUpdate;
  _Hook? onBuild;

  /// What `buildWithChild` returns for the child it is given.
  Component Function(Component child)? wrap;
  _Hook? onDispose;
  void Function(_RecordingState state, _Foo? value)? onDisposeValue;
  bool Function(_Foo? previous, _Foo? current)? notify;

  Iterable<String> get disposals =>
      log.where((entry) => entry.startsWith('disposeValue'));
}

final class _Recording extends InheritedProvider<_Foo?> {
  const _Recording(this.script, {this.config = 'a', super.child, super.key});

  final _Script script;
  final String config;

  @override
  InheritedProviderState<_Foo?, _Recording> createState() => _RecordingState();
}

final class _RecordingState extends InheritedProviderState<_Foo?, _Recording> {
  _RecordingState();

  _Script get _script => component.script;
  List<String> get _log => _script.log;

  void set(_Foo? value) => setValue(value);
  void clear() => clearValue();

  @override
  void initState() {
    _script.state = this;
    _log.add('initState');
    _script.onInit?.call(this);
  }

  @override
  void didChangeDependencies() {
    _log.add('didChangeDependencies');
    _script.onDependencies?.call(this);
  }

  @override
  void didUpdateComponent(_Recording oldComponent) {
    _log.add('didUpdateComponent ${oldComponent.config}>${component.config}');
    _script.onUpdate?.call(this, oldComponent);
  }

  @override
  bool updateShouldNotify(_Foo? previous, _Foo? current) {
    _script.asked.add('$previous>$current');
    return _script.notify?.call(previous, current) ?? previous != current;
  }

  @override
  Component buildWithChild(BuildContext context, Component child) {
    _log.add('buildWithChild');
    _script.onBuild?.call(this);
    return _script.wrap?.call(child) ?? child;
  }

  @override
  void disposeValue(_Foo? value) {
    _log.add('disposeValue $value');
    _script.onDisposeValue?.call(this, value);
  }

  @override
  void dispose() {
    _log.add('dispose');
    _script.onDispose?.call(this);
  }
}

/// Provides [value], and keeps the default of `updateShouldNotify`.
final class _Plain extends InheritedProvider<_Foo> {
  const _Plain(this.value, {super.child});

  final _Foo value;

  @override
  InheritedProviderState<_Foo, _Plain> createState() => _PlainState();
}

final class _PlainState extends InheritedProviderState<_Foo, _Plain> {
  @override
  void initState() => setValue(component.value);

  @override
  void didUpdateComponent(_Plain oldComponent) => setValue(component.value);
}

/// Watches `_Foo?`, records what each build read, and records its disposal.
final class _Watcher extends StatefulComponent {
  const _Watcher(this.seen, {this.log, this.onBuild});

  final List<String?> seen;
  final List<String>? log;
  final void Function()? onBuild;

  @override
  State<_Watcher> createState() => _WatcherState();
}

final class _WatcherState extends State<_Watcher> {
  _Foo? kept;

  @override
  void didChangeDependencies() => kept = context.watch<_Foo?>();

  @override
  Component build(BuildContext context) {
    component.seen.add(context.watch<_Foo?>()?.name);
    component.onBuild?.call();
    return const Leaf('watcher');
  }

  @override
  void dispose() => component.log?.add('dispose state $kept');
}

/// Runs [onBuild], then shows what it returned.
final class _Building extends StatelessComponent {
  const _Building(this.onBuild);

  final Component Function(BuildContext context) onBuild;

  @override
  Component build(BuildContext context) => onBuild(context);
}

/// Throws from `initState` while [fails] says so. No element between it and
/// the one above holds that error.
final class _Entering extends StatefulComponent {
  const _Entering(this.fails);

  final bool Function() fails;

  @override
  State<_Entering> createState() => _EnteringState();
}

final class _EnteringState extends State<_Entering> {
  @override
  void initState() {
    if (component.fails()) throw const _Boom('child');
  }

  @override
  Component build(BuildContext context) => const Leaf('entered');
}

/// Shows [child] in place of a component of any other type.
final class _Frame extends StatelessComponent {
  const _Frame(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// Keeps the reports it is given.
final class _ReportingOwner extends BuildOwner {
  final List<TreeErrorDetails> reports = [];

  @override
  void reportError(TreeErrorDetails details) => reports.add(details);
}

/// A new [_ReportingOwner], disposed with the test.
_ReportingOwner _reportingOwner() {
  final owner = _ReportingOwner();
  addTearDown(owner.dispose);
  return owner;
}

/// The error of the one report that [owner] was given, which is taken.
Object _reported(_ReportingOwner owner) {
  final error = owner.reports.single.exception;
  owner.reports.clear();
  return error;
}

Future<void> _microtasks() => Future<void>.delayed(Duration.zero);

BuildOwner _owner() {
  final owner = BuildOwner();
  addTearDown(owner.dispose);
  return owner;
}

/// The element of the only watcher beneath [root].
Element _watcherElement(Element root) =>
    elementsWhere(root, (e) => e.component is _Watcher).single;

/// One tree, on a bare owner or on a binding.
abstract interface class _Driver {
  BuildOwner get owner;
  Element mount(Component root);

  /// Runs what is owed now.
  void flush();
}

final class _BareDriver implements _Driver {
  @override
  final BuildOwner owner = _owner();

  @override
  Element mount(Component root) => owner.mountRoot(root);

  @override
  void flush() => owner.flush();
}

final class _BindingDriver implements _Driver {
  _BindingDriver() {
    addTearDown(_binding.dispose);
  }

  final TreeBinding _binding = TreeBinding();

  @override
  BuildOwner get owner => _binding.owner;

  @override
  Element mount(Component root) {
    _binding.attachRoot(root);
    return _binding.rootElement!;
  }

  @override
  void flush() => _binding.pump();
}

/// The signatures of the public and protected members that the class starting
/// at [declaration] has in [source], in the order they are written.
///
/// Reads formatted source as text: a member starts on a line that is indented
/// by exactly two spaces.
List<String> _publicMembers(String source, String declaration) {
  final lines = source.split('\n');
  final start = lines.indexOf(declaration);
  if (start < 0) fail('no line reads "$declaration"');
  final end = lines.indexOf('}', start);
  final annotations = RegExp(r'^(?:@[\w.]+(?:\([^)]*\))?\s*)+');
  // Only a type, with modifiers, get or set, stands before the name.
  final private = RegExp(
    r'^(?:(?:static|external|abstract|covariant|late|final|const|var)\s+)*'
    r'(?:[\w.]+(?:<[^()]*>)?\??\s+)?(?:(?:get|set)\s+)?'
    r'_\w*(?:<[^()]*>)?\s*(?:[(=;{]|$)',
  );
  final members = <String>[];
  for (final line in lines.sublist(start + 1, end)) {
    if (!RegExp(r'^  [^ /})\]]').hasMatch(line)) continue;
    final member = line.substring(2).replaceFirst(annotations, '');
    if (member.isEmpty || private.hasMatch(member)) continue;
    members.add(member.split(RegExp(' =>| {|;')).first);
  }
  return members;
}

void main() {
  group('hook order', () {
    test('at mount: initState, didChangeDependencies, buildWithChild, then '
        'the child', () {
      final script = _Script();
      _owner().mountRoot(
        _Recording(
          script,
          child: _Building((_) {
            script.log.add('child');
            return const Leaf('x');
          }),
        ),
      );
      expect(script.log, [
        'initState',
        'didChangeDependencies',
        'buildWithChild',
        'child',
      ]);
    });

    test('a watched value changed: didChangeDependencies, buildWithChild', () {
      final script = _Script()
        ..onDependencies = (state) => state.context.watch<String>();
      late HostState host;
      final owner = _owner();
      final recording = _Recording(script, child: const Leaf('x'));
      Component beneath(String value) =>
          Provider<String>.value(value: value, child: recording);
      owner.mountRoot(Host(beneath('1'), (state) => host = state));
      script.log.clear();

      host.show(beneath('2'));
      owner.flush();
      expect(script.log, ['didChangeDependencies', 'buildWithChild']);
    });

    test('the configuration changed: didUpdateComponent, buildWithChild', () {
      final script = _Script();
      late HostState host;
      final owner = _owner();
      owner.mountRoot(
        Host(
          _Recording(script, child: const Leaf('x')),
          (state) => host = state,
        ),
      );
      script.log.clear();

      host.show(_Recording(script, config: 'b', child: const Leaf('x')));
      owner.flush();
      expect(script.log, ['didUpdateComponent a>b', 'buildWithChild']);
    });

    test('both in one rebuild: didUpdateComponent, didChangeDependencies, '
        'buildWithChild', () {
      final script = _Script()
        ..onDependencies = (state) => state.context.watch<String>();
      late HostState host;
      final owner = _owner();
      Component beneath(String value, String config) => Provider<String>.value(
        value: value,
        child: _Recording(script, config: config, child: const Leaf('x')),
      );
      owner.mountRoot(Host(beneath('1', 'a'), (state) => host = state));
      script.log.clear();

      host.show(beneath('2', 'b'));
      owner.flush();
      expect(script.log, [
        'didUpdateComponent a>b',
        'didChangeDependencies',
        'buildWithChild',
      ]);
    });

    test('any other rebuild runs buildWithChild alone: a new downstream from '
        'a Nest, a mark, the delivery of a change', () async {
      final script = _Script();
      late HostState host;
      final owner = _owner();
      final link = _Recording(script);
      final root = owner.mountRoot(
        Host(
          Nest(children: [link], child: const Leaf('1')),
          (state) => host = state,
        ),
      );
      script.log.clear();

      host.show(Nest(children: [link], child: const Leaf('2')));
      owner.flush();
      expect(script.log, ['buildWithChild']);
      final leaf = elementsWhere(root, (e) => e is LeafElement).single;
      expect((leaf.component as Leaf).tag, '2');

      script.log.clear();
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(script.log, ['buildWithChild']);

      script.log.clear();
      script.state.set(_Foo('1'));
      await _microtasks();
      owner.flush();
      expect(script.log, ['buildWithChild']);
    });

    test('at unmount: dispose, then disposeValue', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final owner = _owner()
        ..mountRoot(_Recording(script, child: const Leaf('x')));
      script.log.clear();

      owner.unmountRoot();
      expect(script.log, ['dispose', 'disposeValue 1']);
    });

    test('a hook that threw in a direct update runs again in the next, with '
        'the configuration the state saw last', () {
      final script = _Script();
      final owner = _owner();
      final root = owner.mountRoot(_Recording(script, child: const Leaf('x')));
      script
        ..log.clear()
        ..onUpdate = (_, _) => throw const _Boom('update');

      expect(
        () => root.update(
          _Recording(script, config: 'b', child: const Leaf('x')),
        ),
        throwsA(isA<_Boom>()),
      );
      expect(script.log, ['didUpdateComponent a>b']);

      script
        ..log.clear()
        ..onUpdate = null;
      root.update(_Recording(script, config: 'c', child: const Leaf('x')));
      owner.flush();
      expect(script.log, ['didUpdateComponent a>c', 'buildWithChild']);
    });

    test('a hook that throws beneath a holder costs the provider, which is '
        'made fresh by the next good build', () {
      final script = _Script();
      late HostState host;
      final owner = _reportingOwner();
      final root = owner.mountRoot(
        Host(
          _Recording(script, child: const Leaf('x')),
          (state) => host = state,
        ),
      );
      script
        ..log.clear()
        ..onUpdate = (_, _) => throw const _Boom('update');

      host.show(_Recording(script, config: 'b', child: const Leaf('x')));
      owner.flush();
      expect(_reported(owner), isA<_Boom>());
      expect(script.log.take(2), ['didUpdateComponent a>b', 'dispose']);
      expect(
        (root as BuildableElement).child!.component,
        isA<ErrorComponent>(),
      );

      script.log.clear();
      host.show(_Recording(script, config: 'c', child: const Leaf('x')));
      owner.flush();
      expect(owner.reports, isEmpty);
      expect(script.log, [
        'initState',
        'didChangeDependencies',
        'buildWithChild',
      ]);
    });

    test('a rebuild with the same configuration, after a child failed to '
        'mount, is no change of configuration', () {
      final script = _Script();
      late HostState host;
      final owner = _reportingOwner();
      final root = owner.mountRoot(
        Host(
          _Recording(script, child: const Leaf('x')),
          (state) => host = state,
        ),
      );
      script.log.clear();
      var fails = true;

      host.show(_Recording(script, config: 'b', child: _Entering(() => fails)));
      owner.flush();
      expect(_reported(owner), isA<_Boom>());
      expect(script.log, ['didUpdateComponent a>b', 'buildWithChild']);
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        hasLength(1),
      );

      script.log.clear();
      fails = false;
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(script.log, ['buildWithChild']);
      expect(owner.reports, isEmpty);
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        isEmpty,
      );
    });

    test('a didChangeDependencies that threw is owed again', () {
      final script = _Script()
        ..onDependencies = (state) => state.context.watch<String>();
      late HostState host;
      final owner = _reportingOwner();
      final recording = _Recording(script, child: const Leaf('x'));
      Component beneath(String value) =>
          Provider<String>.value(value: value, child: recording);
      owner.mountRoot(Host(beneath('1'), (state) => host = state));
      script
        ..log.clear()
        ..onDependencies = (_) => throw const _Boom('dependencies');

      host.show(beneath('2'));
      owner.flush();
      expect(owner.reports.single.context, 'while rebuilding dirty elements');
      expect(_reported(owner), isA<_Boom>());
      expect(script.log, ['didChangeDependencies']);
      script
        ..log.clear()
        ..onDependencies = null;
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(script.log, ['didChangeDependencies', 'buildWithChild']);
    });

    test('a provider with no child from either source says so', () {
      final owner = _reportingOwner();
      final root = owner.mountRoot(_Recording(_Script()));
      expect(
        _reported(owner),
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('_Recording has no child to wrap'),
        ),
      );
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        hasLength(1),
      );
    });
  });

  group('buildWithChild', () {
    test('puts what it returns between the provider and its child, at mount '
        'and in every rebuild', () {
      var wrapper = 'first';
      final script = _Script()
        ..wrap = (child) => Node(wrapper, children: [child]);
      final owner = _owner();
      final root = owner.mountRoot(_Recording(script, child: const Leaf('x')));

      // Everything beneath the provider, which is the root.
      List<Element> beneath() =>
          elementsWhere(root, (e) => !identical(e, root));
      final mounted = beneath();
      expect(mounted, [isA<NodeElement>(), isA<LeafElement>()]);
      expect((mounted.first.component as Node).name, 'first');

      wrapper = 'second';
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(beneath(), [same(mounted.first), same(mounted.last)]);
      expect((mounted.first.component as Node).name, 'second');
    });
  });

  group('a value set in initState', () {
    test("is read by the child's first build", () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      _owner().mountRoot(_Recording(script, child: _Watcher(seen)));
      expect(seen, ['1']);
      expect(script.asked, isEmpty);
    });

    test('is disposed once when initState throws, after one dispose, and '
        'mountRoot fails with that error', () {
      final script = _Script()
        ..onInit = (state) {
          state.set(_Foo('1'));
          throw const _Boom('init');
        };
      expect(
        () => _owner().mountRoot(_Recording(script, child: const Leaf('x'))),
        throwsA(isA<_Boom>().having((e) => e.where, 'where', 'init')),
      );
      expect(script.log, ['initState', 'dispose', 'disposeValue 1']);
    });
  });

  for (final (name, create) in <(String, _Driver Function())>[
    ('on a bare BuildOwner', _BareDriver.new),
    ('on a TreeBinding', _BindingDriver.new),
  ]) {
    group('a change from outside the hooks $name', () {
      test('changes nothing inside the call, and after its delivery a watcher '
          'has rebuilt once and reads it', () async {
        final script = _Script()..onInit = (state) => state.set(_Foo('1'));
        final seen = <String?>[];
        final driver = create();
        driver.mount(_Recording(script, child: _Watcher(seen)));

        script.state.set(_Foo('2'));
        expect(driver.owner.needsFlush, isFalse);
        expect(script.state.value, _Foo('1'));
        expect(seen, ['1']);

        await _microtasks();
        driver.flush();
        expect(script.state.value, _Foo('2'));
        expect(seen, ['1', '2']);
        expect(script.disposals, ['disposeValue 1']);
      });

      test(
        'three calls before the delivery are one rebuild with the last '
        'value, and the two superseded values are disposed at once',
        () async {
          final script = _Script()..onInit = (state) => state.set(_Foo('0'));
          final seen = <String?>[];
          final driver = create();
          driver.mount(_Recording(script, child: _Watcher(seen)));

          script.state.set(_Foo('1'));
          expect(script.disposals, isEmpty);
          script.state.set(_Foo('2'));
          expect(script.disposals, ['disposeValue 1']);
          script.state.set(_Foo('3'));
          expect(script.disposals, ['disposeValue 1', 'disposeValue 2']);

          await _microtasks();
          driver.flush();
          expect(seen, ['0', '3']);
          expect(script.disposals, [
            'disposeValue 1',
            'disposeValue 2',
            'disposeValue 0',
          ]);
        },
      );

      test('the value that waits already, asked for again, is not disposed and '
          'is delivered', () async {
        final next = _Foo('2');
        final script = _Script()..onInit = (state) => state.set(_Foo('1'));
        final seen = <String?>[];
        final driver = create();
        driver.mount(_Recording(script, child: _Watcher(seen)));

        script.state
          ..set(next)
          ..set(next);
        expect(script.disposals, isEmpty);

        await _microtasks();
        driver.flush();
        expect(seen, ['1', '2']);
        expect(script.state.value, same(next));
        expect(script.disposals, ['disposeValue 1']);
      });

      test('the value already held discards the one that waits: that one is '
          'disposed at once and no dependent is rebuilt', () async {
        final held = _Foo('held');
        final script = _Script()..onInit = (state) => state.set(held);
        final seen = <String?>[];
        final driver = create();
        driver.mount(_Recording(script, child: _Watcher(seen)));
        script.log.clear();

        script.state
          ..set(_Foo('waiting'))
          ..set(held);
        expect(script.log, ['disposeValue waiting']);

        await _microtasks();
        driver.flush();
        expect(seen, ['held']);
        expect(script.log, ['disposeValue waiting']);
        expect(script.state.value, same(held));
      });

      test('a clear waits like a value, and one where nothing is held '
          'discards a value that waits', () async {
        final script = _Script();
        final seen = <String?>[];
        final driver = create();
        driver.mount(_Recording(script, child: _Watcher(seen)));

        script.state
          ..set(_Foo('1'))
          ..clear();
        expect(script.disposals, ['disposeValue 1']);
        await _microtasks();
        driver.flush();
        expect(seen, [null]);

        script.state.set(_Foo('2'));
        await _microtasks();
        driver.flush();
        script.state.clear();
        expect(script.state.hasValue, isTrue);
        await _microtasks();
        driver.flush();
        expect(script.state.hasValue, isFalse);
        expect(seen, [null, '2', null]);
      });

      test('a call from the build of a descendant waits too', () async {
        final script = _Script()..onInit = (state) => state.set(_Foo('1'));
        final seen = <String?>[];
        final driver = create();
        final inside = <_Foo?>[];
        driver.mount(
          _Recording(
            script,
            child: _Watcher(
              seen,
              onBuild: () {
                if (inside.isNotEmpty) return;
                script.state.set(_Foo('2'));
                inside.add(script.state.value);
              },
            ),
          ),
        );
        expect(inside, [_Foo('1')]);

        await _microtasks();
        driver.flush();
        expect(seen, ['1', '2']);
      });
    });
  }

  test('a change from outside the hooks on a TreeBinding is delivered by a '
      'pump that comes before any microtask', () {
    final script = _Script()..onInit = (state) => state.set(_Foo('1'));
    final seen = <String?>[];
    final driver = _BindingDriver()
      ..mount(_Recording(script, child: _Watcher(seen)));

    script.state.set(_Foo('2'));
    driver.flush();
    expect(seen, ['1', '2']);
  });

  group('a waiting change', () {
    test('is taken before the hooks of a rebuild made for another reason, and '
        'the delivery then marks nothing', () async {
      final read = <String>[];
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..onDependencies = ((state) => state.context.watch<String>());
      final seen = <String?>[];
      late HostState host;
      final owner = _owner();
      Component beneath(String value, String config) => Provider<String>.value(
        value: value,
        child: _Recording(script, config: config, child: _Watcher(seen)),
      );
      owner.mountRoot(Host(beneath('x', 'a'), (state) => host = state));
      script
        ..onUpdate = ((state, _) => read.add('update ${state.value}'))
        ..onDependencies = ((state) => read.add('dependencies ${state.value}'))
        ..onBuild = (state) => read.add('build ${state.value}');

      script.state.set(_Foo('2'));
      host.show(beneath('y', 'b'));
      owner.flush();
      expect(read, ['update 2', 'dependencies 2', 'build 2']);
      expect(seen.last, '2');

      await _microtasks();
      expect(owner.needsFlush, isFalse);
      expect(owner.flush(), isEmpty);
    });

    test('that clears is taken the same way', () async {
      final read = <bool>[];
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher(seen)));
      script.onBuild = (state) => read.add(state.hasValue);

      script.state
        ..clear()
        ..context.markNeedsRebuild();
      owner.flush();
      expect(read, [false]);
      expect(seen, ['1', null]);

      await _microtasks();
      expect(owner.needsFlush, isFalse);
    });

    test('that a hook replaces: a watcher rebuilds once with the value of the '
        'hook, and the value taken first is disposed when the flush has '
        'ended', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      final owner = _owner()
        ..mountRoot(
          _Recording(
            script,
            child: _Watcher(
              seen,
              onBuild: () =>
                  script.log.add('watcher, disposed ${script.disposals}'),
            ),
          ),
        );
      script
        ..log.clear()
        ..onBuild = (state) {
          expect(state.value, _Foo('taken'));
          state.set(_Foo('hook'));
        };

      script.state
        ..set(_Foo('taken'))
        ..context.markNeedsRebuild();
      owner.flush();
      expect(seen, ['1', 'hook']);
      expect(script.asked, ['1>taken', 'taken>hook']);
      expect(script.log.take(2), ['buildWithChild', 'watcher, disposed ()']);
      expect(
        script.disposals,
        unorderedEquals(['disposeValue 1', 'disposeValue taken']),
      );
    });

    test('that a hook sets again itself is not disposed', () {
      final waiting = _Foo('2');
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher(seen)));
      script.onBuild = (state) => state.set(waiting);

      script.state
        ..set(waiting)
        ..context.markNeedsRebuild();
      owner.flush();
      expect(seen, ['1', '2']);
      expect(script.disposals, ['disposeValue 1']);
      expect(script.state.value, same(waiting));
    });

    test('that an element above made in its build is taken when it rebuilds '
        'the provider in the same flush', () async {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      // The same child each time: only its dependency rebuilds the watcher.
      final watcher = _Watcher(seen);
      var builds = 0;
      late BuildContext above;
      final owner = _owner();
      owner.mountRoot(
        _Building((context) {
          above = context;
          if (builds++ > 0) script.state.set(_Foo('2'));
          return _Recording(script, child: watcher);
        }),
      );

      above.markNeedsRebuild();
      owner.flush();
      expect(seen, ['1', '2']);
      expect(script.disposals, ['disposeValue 1']);

      await _microtasks();
      expect(owner.needsFlush, isFalse);
    });

    test('stays as it was when updateShouldNotify throws', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      final owner = _reportingOwner()
        ..mountRoot(_Recording(script, child: _Watcher(seen)));
      script.notify = (_, _) => throw const _Boom('notify');

      script.state
        ..set(_Foo('2'))
        ..context.markNeedsRebuild();
      owner.flush();
      expect(_reported(owner), isA<_Boom>());
      expect(script.state.value, _Foo('1'));

      script.notify = null;
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(seen, ['1', '2']);
      expect(script.disposals, ['disposeValue 1']);
    });
  });

  group('when a value is disposed', () {
    test('a replaced one goes when the flush has ended, after the state of '
        'every element the flush dropped', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      late HostState host;
      final owner = _owner();
      owner.mountRoot(
        Host(
          _Recording(script, child: _Watcher([], log: script.log)),
          (state) => host = state,
        ),
      );
      script
        ..log.clear()
        ..onUpdate = (state, _) => state.set(_Foo('2'));

      host.show(_Recording(script, config: 'b', child: const Leaf('x')));
      owner.flush();
      expect(script.log, [
        'didUpdateComponent a>b',
        'buildWithChild',
        'dispose state 1',
        'disposeValue 1',
      ]);
    });

    test('one that was cleared and set again before the flush ended is left '
        'alone', () {
      final value = _Foo('1');
      final script = _Script()..onInit = (state) => state.set(value);
      final owner = _owner()
        ..mountRoot(_Recording(script, child: const Leaf('x')));
      script.onBuild = (state) => state
        ..clear()
        ..set(value);

      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(script.disposals, isEmpty);

      owner.unmountRoot();
      expect(script.disposals, ['disposeValue 1']);
    });

    test('one that waits again when its disposal is due is left alone, and '
        'taken later', () async {
      final value = _Foo('1');
      final script = _Script()..onInit = (state) => state.set(value);
      final seen = <String?>[];
      final owner = _owner();
      var again = false;
      owner.mountRoot(
        _Recording(
          script,
          child: _Watcher(
            seen,
            onBuild: () {
              if (again) script.state.set(value);
              again = false;
            },
          ),
        ),
      );
      script.onBuild = (state) => state.set(_Foo('2'));

      again = true;
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(script.disposals, isEmpty);

      script.onBuild = null;
      await _microtasks();
      owner.flush();
      expect(seen, ['1', '2', '1']);
      expect(script.disposals, ['disposeValue 2']);
    });

    test('a superseded one that is owed a disposal already waits for it, '
        'after the states the flush dropped', () {
      final value = _Foo('1');
      final script = _Script()..onInit = (state) => state.set(value);
      late HostState host;
      final owner = _owner();
      owner.mountRoot(
        Host(
          _Recording(script, child: _Watcher([], log: script.log)),
          (state) => host = state,
        ),
      );
      script
        ..log.clear()
        ..onUpdate = (state, _) => state.set(_Foo('2'));

      host.show(
        _Recording(
          script,
          config: 'b',
          child: _Building((_) {
            script.state
              ..set(value)
              ..set(_Foo('3'));
            return const Leaf('x');
          }),
        ),
      );
      owner.flush();
      expect(script.log, [
        'didUpdateComponent a>b',
        'buildWithChild',
        'dispose state 1',
        'disposeValue 1',
      ]);
    });

    test('a flush in which a build fails disposes the replaced one, once', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      late HostState host;
      final owner = _reportingOwner();
      owner.mountRoot(
        Host(
          _Recording(script, child: const Leaf('x')),
          (state) => host = state,
        ),
      );
      script.onUpdate = (state, _) => state.set(_Foo('2'));

      host.show(_Recording(script, config: 'b', child: const Bomb()));
      owner.flush();
      expect(_reported(owner), isStateError);
      expect(script.disposals, ['disposeValue 1']);

      script.onUpdate = null;
      host.show(_Recording(script, config: 'c', child: const Leaf('x')));
      owner.flush();
      expect(script.disposals, ['disposeValue 1']);
    });

    test('each of two replaced in one flush goes, also when the disposal of '
        'both throws, and the owner gets one report for each', () {
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..onDisposeValue = (_, value) => throw _Boom('$value');
      final owner = _ReportingOwner();
      addTearDown(owner.dispose);
      owner.mountRoot(_Recording(script, child: const Leaf('x')));
      script.onBuild = (state) => state
        ..set(_Foo('2'))
        ..set(_Foo('3'));

      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(
        script.disposals,
        unorderedEquals(['disposeValue 1', 'disposeValue 2']),
      );
      expect([
        for (final report in owner.reports) (report.exception as _Boom).where,
      ], unorderedEquals(['1', '2']));
      expect(script.state.value, _Foo('3'));
    });

    test('one let go and taken again in a flush in which a build failed goes '
        'once, at unmount', () {
      final value = _Foo('1');
      final script = _Script()..onInit = (state) => state.set(value);
      late HostState host;
      final owner = _reportingOwner();
      owner.mountRoot(
        Host(
          _Recording(script, child: const Leaf('x')),
          (state) => host = state,
        ),
      );
      script.onUpdate = (state, _) => state
        ..clear()
        ..set(value);

      host.show(_Recording(script, config: 'b', child: const Bomb()));
      owner.flush();
      expect(_reported(owner), isStateError);
      expect(script.disposals, isEmpty);

      owner.unmountRoot();
      expect(script.disposals, ['disposeValue 1']);
    });

    test('at unmount: every state beneath, then dispose, then the value '
        'held', () {
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..onDispose = (state) => state._log.add('still ${state.value}');
      final owner = _owner()
        ..mountRoot(
          _Recording(
            script,
            child: Node(
              'n',
              children: [
                _Watcher([], log: script.log),
                _Watcher([], log: script.log),
              ],
            ),
          ),
        );
      script.log.clear();

      owner.unmountRoot();
      expect(script.log, [
        'dispose state 1',
        'dispose state 1',
        'dispose',
        'still 1',
        'disposeValue 1',
      ]);
    });

    test('one that still waits at unmount goes once, after the value held, '
        'and its delivery does nothing', () async {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher([], log: script.log)));
      script.log.clear();

      script.state.set(_Foo('2'));
      owner.unmountRoot();
      const expected = [
        'dispose state 1',
        'dispose',
        'disposeValue 1',
        'disposeValue 2',
      ];
      expect(script.log, expected);

      await _microtasks();
      expect(owner.flush(), isEmpty);
      expect(script.log, expected);
    });

    test('one that still waits at unmount with none held is the only one '
        'disposed', () async {
      final script = _Script();
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher([], log: script.log)));
      script.log.clear();

      script.state.set(_Foo('1'));
      owner.unmountRoot();
      const expected = ['dispose state null', 'dispose', 'disposeValue 1'];
      expect(script.log, expected);

      await _microtasks();
      expect(owner.flush(), isEmpty);
      expect(script.log, expected);
    });
  });

  group('who is told', () {
    test('nobody of the identical value, and nothing is disposed', () async {
      final value = _Foo('1');
      final script = _Script()..onInit = (state) => state.set(value);
      final seen = <String?>[];
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher(seen)));

      script.state.set(value);
      await _microtasks();
      expect(owner.needsFlush, isFalse);

      script.onBuild = (state) => state.set(value);
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(seen, ['1']);
      expect(script.asked, isEmpty);
      expect(script.disposals, isEmpty);
    });

    test('nobody when updateShouldNotify is false: read returns the new value '
        'and the old one is disposed', () async {
      final next = _Foo('2');
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..notify = (_, _) => false;
      final seen = <String?>[];
      final owner = _owner();
      final root = owner.mountRoot(_Recording(script, child: _Watcher(seen)));

      script.state.set(next);
      await _microtasks();
      owner.flush();
      expect(seen, ['1']);
      expect(script.asked, ['1>2']);
      expect(_watcherElement(root).context.read<_Foo>(), same(next));
      expect(script.disposals, ['disposeValue 1']);
    });

    test('a watcher of a cleared value reads null, and the value set again, '
        'with the same State', () async {
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        // Not asked when a value goes or arrives.
        ..notify = (_, _) => false;
      final seen = <String?>[];
      final states = <String>[];
      final owner = _owner();
      final root = owner.mountRoot(
        _Recording(script, child: _Watcher(seen, log: states)),
      );
      final watcher = _watcherElement(root);

      script.state.clear();
      await _microtasks();
      owner.flush();
      expect(seen, ['1', null]);
      expect(script.disposals, ['disposeValue 1']);
      expect(() => script.state.value, throwsStateError);

      script.state.set(_Foo('2'));
      await _microtasks();
      owner.flush();
      expect(seen, ['1', null, '2']);
      expect(script.asked, isEmpty);
      // One element has one State, and none was disposed.
      expect(_watcherElement(root), same(watcher));
      expect(states, isEmpty);
    });

    test('without an override of updateShouldNotify, nobody of an equal value '
        'and everybody of an unequal one', () {
      final equal = _Foo('1');
      final seen = <String?>[];
      final watcher = _Watcher(seen);
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        Host(_Plain(_Foo('1'), child: watcher), (state) => host = state),
      );

      host.show(_Plain(equal, child: watcher));
      owner.flush();
      expect(seen, ['1']);
      expect(_watcherElement(root).context.read<_Foo>(), same(equal));

      host.show(_Plain(_Foo('2'), child: watcher));
      owner.flush();
      expect(seen, ['1', '2']);
    });

    test('everybody, also when marking the first of them throws', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final first = <String?>[];
      final second = <String?>[];
      final child = Node('n', children: [_Watcher(first), _Watcher(second)]);
      final owner = _reportingOwner()
        ..mountRoot(_Recording(script, child: child));
      script.state
        ..set(_Foo('2'))
        ..context.markNeedsRebuild();

      var throws = true;
      owner.onNeedsFlush = () {
        if (!throws) return;
        throws = false;
        throw const _Boom('driver');
      };
      owner.flush();
      expect(_reported(owner), isA<_Boom>());
      expect(throws, isFalse);
      expect(first, ['1', '2']);
      expect(second, ['1', '2']);
      expect(script.disposals, ['disposeValue 1']);
    });

    test('everybody, also when announcing the disposal of the replaced value '
        'throws', () {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      final child = _Watcher(seen);
      final owner = _owner();
      final root = owner.mountRoot(_Recording(script, child: child));
      final next = _Foo('2');
      script.onUpdate = (state, _) => state.set(next);

      var throws = true;
      owner.onNeedsFlush = () {
        if (!throws) return;
        throws = false;
        throw const _Boom('driver');
      };
      // Outside a flush the disposal is announced, before any mark.
      expect(
        () => root.update(_Recording(script, config: 'b', child: child)),
        throwsA(isA<_Boom>()),
      );

      owner.flush();
      expect(seen, ['1', '2']);
      expect(script.disposals, ['disposeValue 1']);
    });

    test('nobody of clearValue or setValue(null) where none is held', () async {
      final script = _Script();
      final seen = <String?>[];
      final owner = _owner()
        ..mountRoot(_Recording(script, child: _Watcher(seen)));

      script.state
        ..clear()
        ..set(null);
      await _microtasks();
      expect(owner.needsFlush, isFalse);

      script.onBuild = (state) => state
        ..clear()
        ..set(null);
      script.state.context.markNeedsRebuild();
      owner.flush();
      expect(seen, [null]);
      expect(script.asked, isEmpty);
      expect(script.disposals, isEmpty);
    });
  });

  group('refused calls', () {
    test('setValue and clearValue throw inside dispose and after unmount, and '
        'take nothing', () async {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      script.onDispose = (state) {
        expect(() => state.set(_Foo('2')), throwsStateError);
        expect(state.clear, throwsStateError);
        expect(state.value, _Foo('1'));
        script.log.add('refused');
      };
      final owner = _owner()
        ..mountRoot(_Recording(script, child: const Leaf('x')));
      script.log.clear();

      owner.unmountRoot();
      expect(() => script.state.set(_Foo('3')), throwsStateError);
      expect(script.state.clear, throwsStateError);
      await _microtasks();
      expect(script.log, ['dispose', 'refused', 'disposeValue 1']);
    });

    test('setValue throws on a state that has no element', () {
      expect(() => _RecordingState().set(_Foo('1')), throwsStateError);
      expect(_RecordingState().clear, throwsStateError);
    });

    test('watch in initState fails an assertion', () {
      final script = _Script()
        ..onInit = (state) => state.context.watch<String?>();
      expect(
        () => _owner().mountRoot(_Recording(script, child: const Leaf('x'))),
        throwsA(isA<AssertionError>()),
      );
    });

    test('a lookup through the context after unmount throws', () {
      final script = _Script();
      final owner = _owner()
        ..mountRoot(_Recording(script, child: const Leaf('x')));
      final context = script.state.context;
      owner.unmountRoot();
      expect(() => context.read<String?>(), throwsStateError);
      expect(() => context.watch<String?>(), throwsStateError);
      expect(() => script.state.context.read<String?>(), throwsStateError);
    });

    test('an aspect is refused, also where no value is held', () {
      final script = _Script();
      final errors = <Object>[];
      _owner().mountRoot(
        _Recording(
          script,
          child: _Building((context) {
            try {
              context.dependOnInheritedValueOfExactType<_Foo?>(aspect: 'a');
            } on ArgumentError catch (error) {
              errors.add(error.name!);
            }
            return const Leaf('x');
          }),
        ),
      );
      expect(errors, ['aspect']);
    });
  });

  group('a move by a GlobalKey', () {
    test('keeps the state and the value, and didChangeDependencies runs where '
        'the watched value differs', () {
      final value = _Foo('1');
      final watched = <String>[];
      final script = _Script()
        ..onInit = ((state) => state.set(value))
        ..onDependencies = ((state) =>
            watched.add(state.context.watch<String>()));
      final seen = <String?>[];
      late HostState host;
      final owner = _owner();
      final moving = _Recording(
        script,
        key: GlobalKey(),
        child: _Watcher(seen, log: script.log),
      );
      Component place({required bool left}) => Node(
        'places',
        children: [
          Provider<String>.value(
            value: 'left',
            child: _Frame(left ? moving : const Leaf('x')),
          ),
          Provider<String>.value(
            value: 'right',
            child: _Frame(left ? const Leaf('x') : moving),
          ),
        ],
      );
      final root = owner.mountRoot(
        Host(place(left: true), (state) => host = state),
      );
      final state = script.state;
      final watcher = _watcherElement(root);
      script.log.clear();

      host.show(place(left: false));
      owner.flush();
      expect(script.log, ['didChangeDependencies', 'buildWithChild']);
      expect(watched, ['left', 'right']);
      expect(script.state, same(state));
      expect(state.value, same(value));
      expect(_watcherElement(root), same(watcher));
      expect(seen.last, '1');
    });

    test('keeps a change that waits', () async {
      final script = _Script()..onInit = (state) => state.set(_Foo('1'));
      final seen = <String?>[];
      late HostState host;
      final owner = _owner();
      final moving = _Recording(
        script,
        key: GlobalKey(),
        child: _Watcher(seen),
      );
      owner.mountRoot(Host(moving, (state) => host = state));

      script.state.set(_Foo('2'));
      host.show(_Frame(moving));
      owner.flush();
      expect(seen.last, '2');
      await _microtasks();
      expect(owner.needsFlush, isFalse);
      expect(script.disposals, ['disposeValue 1']);
    });
  });

  group('a provider with no value', () {
    test('hides an outer Provider of the same type that holds one', () {
      final script = _Script();
      final seen = <String?>[];
      final errors = <Object>[];
      _owner().mountRoot(
        Provider<_Foo>.value(
          value: _Foo('outer'),
          child: _Recording(
            script,
            child: _Building((context) {
              seen
                ..add(context.watch<_Foo?>()?.name)
                ..add(context.read<_Foo?>()?.name);
              try {
                context.watch<_Foo>();
              } on StateError catch (error) {
                errors.add(error.message);
              }
              return const Leaf('x');
            }),
          ),
        ),
      );
      expect(seen, [null, null]);
      expect(errors, [contains('the nearest one holds no value')]);
    });
  });

  group('errors at unmount', () {
    test('a dispose and a disposeValue that throw: both run, and the owner '
        'gets one report for each', () {
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..onDispose = ((_) => throw const _Boom('dispose'))
        ..onDisposeValue = (_, value) => throw _Boom('$value');
      final owner = _ReportingOwner();
      final root = owner.mountRoot(_Recording(script, child: const Leaf('x')));
      script.log.clear();

      owner.unmountRoot();
      expect(script.log, ['dispose', 'disposeValue 1']);
      expect(
        [for (final report in owner.reports) (report.exception as _Boom).where],
        ['dispose', '1'],
      );
      for (final report in owner.reports) {
        expect(report.context, 'finalizing the tree');
        expect(report.elements.first, startsWith('_Recording#'));
      }
      expect(root.mounted, isFalse);
    });

    test('the value that waits is still disposed when the one before it '
        'throws', () {
      final script = _Script()
        ..onInit = ((state) => state.set(_Foo('1')))
        ..onDisposeValue = (_, value) => throw _Boom('$value');
      final owner = _ReportingOwner()
        ..mountRoot(_Recording(script, child: const Leaf('x')));
      script.log.clear();

      script.state.set(_Foo('2'));
      owner.unmountRoot();
      expect(script.log, ['dispose', 'disposeValue 1', 'disposeValue 2']);
      expect(owner.reports, hasLength(2));
    });
  });

  group('the phase of a callback run for a state', () {
    test('is initState, the phase before is current again afterwards, and the '
        'result is returned', () {
      final owner = _owner();
      final phases = <TreeLifecyclePhase>[];
      void record() => phases.add(owner.lifecyclePhaseGuard.phase);
      String? result;
      final script = _Script()
        ..onBuild = (state) {
          record();
          result = runInInitStatePhase(state, () {
            record();
            return 'made';
          });
          record();
        };
      owner.mountRoot(_Recording(script, child: const Leaf('x')));
      expect(phases, [
        TreeLifecyclePhase.building,
        TreeLifecyclePhase.initState,
        TreeLifecyclePhase.building,
      ]);
      expect(result, 'made');
    });

    test('is left again when the callback throws, and the error passes on', () {
      final owner = _owner();
      TreeLifecyclePhase? after;
      final script = _Script()
        ..onBuild = (state) {
          expect(
            () => runInInitStatePhase<void>(
              state,
              () => throw const _Boom('callback'),
            ),
            throwsA(isA<_Boom>().having((e) => e.where, 'where', 'callback')),
          );
          after = owner.lifecyclePhaseGuard.phase;
        };
      owner.mountRoot(_Recording(script, child: const Leaf('x')));
      expect(after, TreeLifecyclePhase.building);
    });

    test('refuses a watch, and one made after it succeeds', () {
      final read = <String?>[];
      final script = _Script()
        ..onBuild = (state) {
          expect(
            () => runInInitStatePhase(
              state,
              () => state.context.watch<String?>(),
            ),
            throwsA(isA<AssertionError>()),
          );
          read.add(state.context.watch<String?>());
        };
      _owner().mountRoot(
        Provider<String>.value(
          value: 's',
          child: _Recording(script, child: const Leaf('x')),
        ),
      );
      expect(read, ['s']);
    });
  });

  group('the public members of the state', () {
    test('are the ones written here', () {
      final file = File('lib/src/inherited_provider.dart');
      if (!file.existsSync()) {
        fail('${file.path} not found: run dart test from packages/tree/');
      }
      expect(
        _publicMembers(
          file.readAsStringSync(),
          'abstract class InheritedProviderState'
          '<T, P extends InheritedProvider<T>> {',
        ),
        [
          'P get component',
          'BuildContext get context',
          'bool get hasValue',
          'T get value',
          'void setValue(T value)',
          'void clearValue()',
          'void initState()',
          'void didChangeDependencies()',
          'void didUpdateComponent(covariant P oldComponent)',
          'bool updateShouldNotify(T previous, T current)',
          'Component buildWithChild(BuildContext context, Component child)',
          'void disposeValue(T value)',
          // Package-internal.
          'bool takesOverDisposalOf(T value)',
          'void dispose()',
        ],
      );
    });
  });
}
