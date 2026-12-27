// `context.select`: which changes of a provided value rebuild an element that
// took a part of it, what an absent value does, what a failed build does, where
// the lookup may be made, and what a selection answers when it is asked whether
// a value changes it.
//
// The subtree beneath the provider is one instance in every configuration a
// test shows, so only a dependency can rebuild the element under test.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/src/inherited_provider.dart'
    show ProviderSelection;
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// A value with two parts, equal only to itself.
final class _Foo {
  _Foo(this.a, this.b);
  final int a;
  final int b;
}

final class _Boom implements Exception {
  const _Boom();
}

/// A selected value that cannot be compared.
final class _Incomparable {
  @override
  bool operator ==(Object other) => throw const _Boom();

  @override
  int get hashCode => 0;
}

/// Runs [onBuild] in its build, and counts the builds.
final class _Selecting extends StatelessComponent {
  _Selecting(this.onBuild, {this.child = const Leaf('selecting'), super.key});

  final void Function(BuildContext context) onBuild;
  final Component child;
  final _Record record = _Record();

  @override
  Component build(BuildContext context) {
    record
      ..builds += 1
      ..context = context;
    onBuild(context);
    return child;
  }
}

final class _Record {
  int builds = 0;
  late BuildContext context;
}

/// Shows [child]. Stands between a provider and an element whose build fails.
final class _Frame extends StatelessComponent {
  const _Frame(this.child);
  final Component child;

  @override
  Component build(BuildContext context) => child;
}

typedef _Hook = void Function(BuildContext context);

/// Runs what a test gives it in the hooks of its state.
final class _Stateful extends StatefulComponent {
  const _Stateful({
    this.onInit,
    this.onDependencies,
    this.onBuild,
    this.onCreate,
  });

  final _Hook? onInit;
  final _Hook? onDependencies;
  final _Hook? onBuild;
  final void Function(_StatefulState state)? onCreate;

  @override
  State<_Stateful> createState() {
    final state = _StatefulState();
    onCreate?.call(state);
    return state;
  }
}

final class _StatefulState extends State<_Stateful> {
  @override
  void initState() => component.onInit?.call(context);

  @override
  void didChangeDependencies() => component.onDependencies?.call(context);

  @override
  Component build(BuildContext context) {
    component.onBuild?.call(context);
    return const Leaf('stateful');
  }
}

final class _Hooked extends HookComponent {
  const _Hooked(this.onBuild);
  final _Hook onBuild;

  @override
  Component build(HookBuildContext context) {
    onBuild(context);
    return const Leaf('hooked');
  }
}

/// A provider that selects in its `buildWithChild`.
final class _SelectingProvider extends InheritedProvider<String> {
  const _SelectingProvider({super.child});

  @override
  InheritedProviderState<String, _SelectingProvider> createState() =>
      _SelectingProviderState();
}

final class _SelectingProviderState
    extends InheritedProviderState<String, _SelectingProvider> {
  @override
  Component buildWithChild(BuildContext context, Component child) {
    context.select<_Foo, int>((foo) => foo.a);
    return child;
  }
}

/// One mounted [subtree] beneath a provider whose value a test replaces.
final class _Tree {
  _Tree(this.subtree, _Foo? value) {
    root = owner.mountRoot(Host(_provide(value), (state) => _host = state));
  }

  final Component subtree;
  final RecordingBuildOwner owner = _owner();
  late final Element root;
  late final HostState _host;

  Component _provide(_Foo? value) =>
      Provider<_Foo?>.value(value: value, child: subtree);

  /// Asks for [value] to be provided from the next flush on.
  void provide(_Foo? value) => _host.show(_provide(value));

  /// Flushes, and expects one report that matches [error] and a stand-in as
  /// the child of the element of [failing].
  void flushHolding(Component failing, Matcher error) {
    owner.flush();
    expect(owner.takeErrors().single.exception, error);
    final element = elementsWhere(
      root,
      (e) => identical(e.component, failing),
    ).single;
    Element? child;
    element.visitChildren((e) => child = e);
    expect(child!.component, isA<ErrorComponent>());
  }

  /// Provides [value] and flushes.
  void show(_Foo? value) {
    provide(value);
    owner.flush();
  }
}

/// An owner that keeps its reports. A test fails for one it did not take.
RecordingBuildOwner _owner() {
  final owner = RecordingBuildOwner();
  addTearDown(() {
    owner.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });
  return owner;
}

/// Mounts [root], and throws the one error that was reported meanwhile, if
/// there was one: an element beneath the root holds it.
void _mountReported(Component root) {
  final owner = _owner();
  throwReported(owner, () => owner.mountRoot(root));
}

final Matcher _refused = throwsA(
  isA<StateError>().having(
    (error) => error.message,
    'message',
    allOf(
      contains('select called outside a build'),
      contains('didChangeDependencies'),
      contains('read'),
    ),
  ),
);

final Matcher _foundNone = throwsA(
  isA<StateError>().having(
    (error) => error.message,
    'message',
    allOf(
      startsWith('select<_Foo, int>(...) found no provider of _Foo in scope'),
      endsWith('or write select<_Foo?, int>(...) if absence is acceptable.'),
    ),
  ),
);

void main() {
  group('what rebuilds', () {
    test('another selected part does, and the same part does not', () {
      final seen = <int>[];
      final selecting = _Selecting(
        (context) => seen.add(context.select<_Foo, int>((foo) => foo.a)),
      );
      final tree = _Tree(selecting, _Foo(1, 1));
      expect(seen, [1]);

      tree.show(_Foo(1, 2));
      expect(seen, [1]);

      tree.show(_Foo(2, 2));
      expect(seen, [1, 2]);
    });

    test('a new list with equal contents does not, one with others does', () {
      final seen = <List<int>>[];
      final selecting = _Selecting(
        (context) =>
            seen.add(context.select<_Foo, List<int>>((foo) => [foo.a, 0])),
      );
      final tree = _Tree(selecting, _Foo(1, 1));

      tree.show(_Foo(1, 2));
      expect(seen, [
        [1, 0],
      ]);

      tree.show(_Foo(2, 2));
      expect(seen, [
        [1, 0],
        [2, 0],
      ]);
    });

    test('a new map that holds an equal list does not, one that holds another '
        'list does', () {
      final seen = <Map<String, List<int>>>[];
      final selecting = _Selecting(
        (context) => seen.add(
          context.select<_Foo, Map<String, List<int>>>(
            (foo) => {
              'parts': [foo.a, 0],
            },
          ),
        ),
      );
      final tree = _Tree(selecting, _Foo(1, 1));

      tree.show(_Foo(1, 2));
      expect(seen, [
        {
          'parts': [1, 0],
        },
      ]);

      tree.show(_Foo(2, 2));
      expect(seen, [
        {
          'parts': [1, 0],
        },
        {
          'parts': [2, 0],
        },
      ]);
    });

    test('a change of any of the parts one build selected does', () {
      final selecting = _Selecting((context) {
        context
          ..select<_Foo, int>((foo) => foo.a)
          ..select<_Foo, int>((foo) => foo.b);
      });
      final tree = _Tree(selecting, _Foo(1, 1));

      tree.show(_Foo(1, 1));
      expect(selecting.record.builds, 1);
      tree.show(_Foo(2, 1));
      expect(selecting.record.builds, 2);
      tree.show(_Foo(2, 2));
      expect(selecting.record.builds, 3);
    });

    test('only what the last build selected does', () {
      var selectsB = false;
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>(
          selectsB ? (foo) => foo.b : (foo) => foo.a,
        ),
      );
      final tree = _Tree(selecting, _Foo(1, 1));
      selectsB = true;
      tree.show(_Foo(2, 1));
      expect(selecting.record.builds, 2);

      tree.show(_Foo(3, 1));
      expect(selecting.record.builds, 2);

      tree.show(_Foo(3, 2));
      expect(selecting.record.builds, 3);
    });

    test('nothing does after a build that selected nothing', () {
      var selects = true;
      final selecting = _Selecting((context) {
        if (selects) context.select<_Foo?, int?>((foo) => foo?.a);
      });
      final tree = _Tree(selecting, _Foo(1, 1));
      selects = false;
      tree.show(_Foo(2, 1));
      expect(selecting.record.builds, 2);

      tree.show(_Foo(3, 1));
      expect(selecting.record.builds, 2, reason: 'a change');
      tree.show(null);
      expect(selecting.record.builds, 2, reason: 'the value goes absent');
      tree.show(_Foo(4, 1));
      expect(selecting.record.builds, 2, reason: 'a value arrives');
    });

    test('every change does for a state that watches the whole value too', () {
      var dependencies = 0;
      var builds = 0;
      late _StatefulState state;
      final tree = _Tree(
        _Stateful(
          onCreate: (created) => state = created,
          onDependencies: (context) {
            dependencies++;
            context.watch<_Foo>();
          },
          onBuild: (context) {
            builds++;
            context.select<_Foo, int>((foo) => foo.a);
          },
        ),
        _Foo(1, 1),
      );
      expect((dependencies, builds), (1, 1));

      tree.show(_Foo(1, 2));
      expect((dependencies, builds), (2, 2));

      // A rebuild that watches nothing keeps the whole-value dependency.
      state.setState(() {});
      tree.owner.flush();
      expect((dependencies, builds), (2, 3));
      tree.show(_Foo(1, 3));
      expect((dependencies, builds), (3, 4));

      // Dirty already when the value changes.
      state.setState(() {});
      tree.show(_Foo(1, 4));
      expect((dependencies, builds), (4, 5));
    });

    test('every change does for a build that selects a part and then watches '
        'the whole value', () {
      final seen = <int>[];
      final selecting = _Selecting((context) {
        context.select<_Foo, int>((foo) => foo.a);
        seen.add(context.watch<_Foo>().b);
      });
      final tree = _Tree(selecting, _Foo(1, 1));
      expect(seen, [1]);

      tree.show(_Foo(1, 2));
      expect(seen, [1, 2]);
      tree.show(_Foo(1, 3));
      expect(seen, [1, 2, 3]);
    });

    test('every change does once a later build watches the whole value', () {
      var watches = false;
      final selecting = _Selecting((context) {
        context.select<_Foo, int>((foo) => foo.a);
        if (watches) context.watch<_Foo>();
      });
      final tree = _Tree(selecting, _Foo(1, 1));
      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 1, reason: 'it only selects so far');

      watches = true;
      selecting.record.context.markNeedsRebuild();
      tree.owner.flush();
      expect(selecting.record.builds, 2);

      tree.show(_Foo(1, 3));
      expect(selecting.record.builds, 3);
    });

    test('an element that is dirty already builds once, and its selector '
        'runs in that build only', () {
      var selectorRuns = 0;
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>((foo) {
          selectorRuns++;
          return foo.a;
        }),
      );
      final tree = _Tree(selecting, _Foo(1, 1));
      expect((selecting.record.builds, selectorRuns), (1, 1));

      selecting.record.context.markNeedsRebuild();
      tree.show(_Foo(2, 1));
      expect((selecting.record.builds, selectorRuns), (2, 2));
    });

    test('of two flushes with no microtask between them, what the build of '
        'the second selected does', () {
      var selectsB = false;
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>(
          selectsB ? (foo) => foo.b : (foo) => foo.a,
        ),
      );
      final tree = _Tree(selecting, _Foo(1, 1));

      selectsB = true;
      selecting.record.context.markNeedsRebuild();
      tree.owner.flush();
      selectsB = false;
      selecting.record.context.markNeedsRebuild();
      tree.owner.flush();
      expect(selecting.record.builds, 3);

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 3);
      tree.show(_Foo(2, 2));
      expect(selecting.record.builds, 4);
    });

    test('the new provider does, and the old one does not, after a move by a '
        'GlobalKey', () {
      final seen = <int>[];
      final moved = _Selecting(
        (context) => seen.add(context.select<_Foo, int>((foo) => foo.a)),
        key: GlobalKey(),
      );
      Component beneath(_Foo left, _Foo right, {required bool inLeft}) => Node(
        'both',
        children: [
          Provider<_Foo>.value(
            value: left,
            child: Node('left', children: [if (inLeft) moved]),
          ),
          Provider<_Foo>.value(
            value: right,
            child: Node('right', children: [if (!inLeft) moved]),
          ),
        ],
      );
      late HostState host;
      final owner = _owner()
        ..mountRoot(
          Host(
            beneath(_Foo(1, 1), _Foo(10, 1), inLeft: true),
            (state) => host = state,
          ),
        );
      expect(seen, [1]);

      host.show(beneath(_Foo(1, 1), _Foo(10, 1), inLeft: false));
      owner.flush();
      expect(seen, [1, 10]);

      host.show(beneath(_Foo(2, 1), _Foo(10, 2), inLeft: false));
      owner.flush();
      expect(seen, [1, 10], reason: 'the old provider changed');

      host.show(beneath(_Foo(2, 1), _Foo(20, 2), inLeft: false));
      owner.flush();
      expect(seen, [1, 10, 20]);
    });
  });

  group('absent value', () {
    test('throws for a non-nullable type, with no provider and with one that '
        'holds none', () {
      Component selecting() =>
          _Selecting((context) => context.select<_Foo, int>((foo) => foo.a));
      expect(() => _mountReported(selecting()), _foundNone);
      expect(
        () => _mountReported(
          Provider<_Foo?>.value(value: null, child: selecting()),
        ),
        _foundNone,
      );
    });

    test('gives the selector null for a nullable type, with no provider and '
        'with one that holds none', () {
      final given = <_Foo?>[];
      final results = <int?>[];
      Component selecting() => _Selecting(
        (context) => results.add(
          context.select<_Foo?, int?>((foo) {
            given.add(foo);
            return foo?.a ?? -1;
          }),
        ),
      );
      _owner().mountRoot(selecting());
      expect(given, [null]);
      expect(results, [-1]);

      _owner().mountRoot(
        Provider<_Foo?>.value(value: null, child: selecting()),
      );
      expect(given, [null, null]);
      expect(results, [-1, -1]);
    });

    test('a value that goes absent and one that arrives rebuild, also when '
        'the result stays the same', () {
      final results = <int?>[];
      final selecting = _Selecting(
        (context) => results.add(context.select<_Foo?, int?>((foo) => null)),
      );
      final tree = _Tree(selecting, _Foo(1, 1));
      tree.show(_Foo(2, 1));
      expect(results, [null], reason: 'one value replaces another');

      tree.show(null);
      expect(results, [null, null], reason: 'the value goes absent');

      tree.show(_Foo(1, 1));
      expect(results, [null, null, null], reason: 'a value arrives');
    });
  });

  group('failed build', () {
    test('one that threw before select is rebuilt at the next change', () {
      var fails = false;
      final selecting = _Selecting((context) {
        if (fails) throw const _Boom();
        context.select<_Foo, int>((foo) => foo.a);
      });
      final tree = _Tree(_Frame(selecting), _Foo(1, 1));
      fails = true;
      selecting.record.context.markNeedsRebuild();
      tree.flushHolding(selecting, isA<_Boom>());
      fails = false;
      tree.owner.flush();
      expect(selecting.record.builds, 2, reason: 'nothing retries it');

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 3);

      // Its last build returned, so the selected part decides again.
      tree.show(_Foo(1, 3));
      expect(selecting.record.builds, 3);
    });

    test('one whose selector threw is rebuilt at the next change', () {
      var fails = false;
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>(
          (foo) => fails ? throw const _Boom() : foo.a,
        ),
      );
      final tree = _Tree(_Frame(selecting), _Foo(1, 1));
      fails = true;
      selecting.record.context.markNeedsRebuild();
      tree.flushHolding(selecting, isA<_Boom>());
      fails = false;

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 3);
    });

    test('one whose selector threw in its first lookup of the provider is '
        'rebuilt at the next change', () {
      var selects = false;
      var fails = true;
      final selecting = _Selecting((context) {
        if (!selects) return;
        context.select<_Foo, int>((foo) => fails ? throw const _Boom() : foo.a);
      });
      final tree = _Tree(_Frame(selecting), _Foo(1, 1));
      final element = elementsWhere(
        tree.root,
        (e) => identical(e.component, selecting),
      ).single;
      final provider = elementsWhere(
        tree.root,
        (e) => e is InheritedProviderElement,
      ).single;
      expect(element.dependencies, isEmpty);

      selects = true;
      element.markNeedsRebuild();
      tree.flushHolding(selecting, isA<_Boom>());
      expect(element.dependencies, [same(provider)]);
      fails = false;

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 3);
    });

    test('a selector that throws at a notification rebuilds the element, '
        'which holds its error', () {
      final error = StateError('two');
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>(
          (foo) => foo.a == 2 ? throw error : foo.a,
        ),
      );
      final tree = _Tree(_Frame(selecting), _Foo(1, 1))..provide(_Foo(2, 1));
      tree.flushHolding(selecting, same(error));
      expect(selecting.record.builds, 2);
    });

    test('one that returned, with an error held from beneath it, is rebuilt '
        'for the selected part only', () {
      final selecting = _Selecting(
        (context) => context.select<_Foo, int>((foo) => foo.a),
        child: _Stateful(onInit: (_) => throw const _Boom()),
      );
      final tree = _Tree(selecting, _Foo(1, 1));
      expect(tree.owner.takeErrors().single.exception, isA<_Boom>());

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 1);
      tree.provide(_Foo(2, 2));
      tree.flushHolding(selecting, isA<_Boom>());
      expect(selecting.record.builds, 2);
    });

    test('one that a hook kept from running is rebuilt at the next '
        'change', () {
      var fails = false;
      var builds = 0;
      final tree = _Tree(
        _Frame(
          _Stateful(
            onDependencies: (_) {
              if (fails) throw const _Boom();
            },
            onBuild: (context) {
              builds++;
              context.select<_Foo, int>((foo) => foo.a);
            },
          ),
        ),
        _Foo(1, 1),
      );
      fails = true;
      tree.show(_Foo(2, 1));
      expect(tree.owner.takeErrors().single.exception, isA<_Boom>());
      expect(builds, 1);
      fails = false;

      tree.show(_Foo(2, 2));
      expect(builds, 2);
    });

    test('a build that caught the error of its selector is rebuilt at the '
        'next change', () {
      var fails = true;
      final caught = <Object>[];
      final selecting = _Selecting((context) {
        try {
          context.select<_Foo, int>(
            (foo) => fails ? throw const _Boom() : foo.a,
          );
        } on _Boom catch (error) {
          caught.add(error);
        }
      });
      final tree = _Tree(_Frame(selecting), _Foo(1, 1));
      expect(caught, hasLength(1));
      fails = false;

      tree.show(_Foo(1, 2));
      expect(selecting.record.builds, 2);
      expect(caught, hasLength(1));
    });
  });

  group('where select may be called', () {
    /// Mounts [child] beneath a provider of a value whose `a` is 1.
    /// Throws what is reported meanwhile.
    void mount(Component child) =>
        _mountReported(Provider<_Foo>.value(value: _Foo(1, 1), child: child));

    int select(BuildContext context) =>
        context.select<_Foo, int>((foo) => foo.a);

    test('in the build of a stateless component, a state and a hook '
        'component', () {
      final seen = <int>[];
      void onBuild(BuildContext context) => seen.add(select(context));
      for (final component in [
        _Selecting(onBuild),
        _Stateful(onBuild: onBuild),
        _Hooked(onBuild),
      ]) {
        seen.clear();
        final tree = _Tree(component, _Foo(1, 1));
        tree.show(_Foo(1, 2));
        tree.show(_Foo(2, 2));
        expect(seen, [1, 2], reason: '${component.runtimeType}');
      }
    });

    test('not in didChangeDependencies', () {
      expect(() => mount(_Stateful(onDependencies: select)), _refused);
    });

    test('not on a context that was kept from a build', () {
      final selecting = _Selecting((_) {});
      mount(selecting);
      expect(() => select(selecting.record.context), _refused);
    });

    test('not on a context that was kept from a build that threw', () {
      final selecting = _Selecting((_) => throw const _Boom());
      expect(() => mount(selecting), throwsA(isA<_Boom>()));
      expect(() => select(selecting.record.context), _refused);
    });

    test('not in the update of a proxy', () {
      expect(
        () => mount(
          ProxyProvider0<int>(
            update: (context, previous) => select(context),
            child: const Leaf('x'),
          ),
        ),
        _refused,
      );
    });

    test('not in buildWithChild of a provider state', () {
      expect(() => mount(const _SelectingProvider(child: Leaf('x'))), _refused);
    });

    test('not on an outer context in the builder of a Watch', () {
      expect(() => mount(const _WatchInside()), _refused);
    });

    test('not in initState, where the lifecycle assertion answers', () {
      expect(
        () => mount(_Stateful(onInit: select)),
        throwsA(
          isA<AssertionError>().having(
            (error) => error.message,
            'message',
            contains('called from initState'),
          ),
        ),
      );
    });

    test('not over a plain InheritedComponent', () {
      expect(
        () => _mountReported(
          InheritedComponent<_Foo?>(
            value: _Foo(1, 1),
            child: _Selecting(select),
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('asking whether a value changes a selection', () {
    test('does not change it', () {
      final first = _Foo(1, 1);
      final other = _Foo(2, 1);
      final selection = ProviderSelection<_Foo, int>((foo) => foo.a)
        ..resolve(first);

      expect(selection.isChangedBy(other), isTrue);
      expect(selection.isChangedBy(other), isTrue, reason: 'asked again');
      expect(selection.isChangedBy(first), isFalse);
    });

    test('answers true when no result is kept', () {
      final selection = ProviderSelection<_Foo, int>((foo) => foo.a);
      expect(selection.hasOutcome, isFalse);
      expect(selection.isChangedBy(_Foo(1, 1)), isTrue);
    });

    test('answers true when the selector throws', () {
      final selection = ProviderSelection<_Foo, int>(
        (foo) => foo.a == 2 ? throw const _Boom() : foo.a,
      )..resolve(_Foo(1, 1));
      expect(selection.outcome, 1);
      expect(selection.isChangedBy(_Foo(2, 1)), isTrue);
    });

    test('answers true when the comparison throws', () {
      // A new instance each time, so the two are never identical.
      final selection = ProviderSelection<_Foo, _Incomparable>(
        (_) => _Incomparable(),
      )..resolve(_Foo(1, 1));
      expect(selection.outcome, isA<_Incomparable>());
      expect(selection.isChangedBy(_Foo(1, 1)), isTrue);
    });
  });
}

/// Selects through its own context, in the builder of a [Watch] beneath it.
final class _WatchInside extends StatelessComponent {
  const _WatchInside();

  @override
  Component build(BuildContext context) =>
      Watch<int>(const Stream<int>.empty(), (_) {
        context.select<_Foo, int>((foo) => foo.a);
        return const Leaf('x');
      }, initialValue: 0);
}
