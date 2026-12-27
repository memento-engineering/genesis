import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

final class _Foo {
  const _Foo(this.name);
  final String name;
}

/// Calls [onBuild] in every build.
final class _Counting extends StatelessComponent {
  const _Counting(this.onBuild);
  final void Function() onBuild;

  @override
  Component build(BuildContext context) {
    onBuild();
    return const Leaf('child');
  }
}

/// A link that shows itself as a [Node] around its downstream.
final class _Frame extends SingleChildStatelessComponent {
  const _Frame(this.name);
  final String name;

  @override
  Component buildWithChild(BuildContext context, Component child) =>
      Node(name, children: [child]);
}

/// Provides a value in the same build that watches the outer one.
final class _ProvidesAndConsumes extends StatelessComponent {
  const _ProvidesAndConsumes({required this.watched, required this.consumed});
  final List<String> watched;
  final List<String> consumed;

  @override
  Component build(BuildContext context) {
    watched.add(context.watch<_Foo>().name);
    return Provider<_Foo>.value(
      value: const _Foo('inner'),
      child: Consumer<_Foo>(
        builder: (context, foo, child) {
          consumed.add(foo.name);
          return Leaf(foo.name);
        },
      ),
    );
  }
}

/// The names of the nodes and the tags of the leaves, in tree order.
List<String> _labels(Element root) => [
  for (final element in elementsWhere(
    root,
    (e) => e.component is Node || e.component is Leaf,
  ))
    switch (element.component) {
      Node(:final name) => name,
      Leaf(:final tag) => tag,
      final other => throw StateError('unexpected $other'),
    },
];

void main() {
  group('Consumer', () {
    test('calls the builder with the value, and once more when it changes', () {
      final names = <String>[];
      late HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      // One instance throughout: a new one would call the builder again
      // without any dependency.
      final consumer = Consumer<_Foo>(
        builder: (context, foo, child) {
          names.add(foo.name);
          return Leaf(foo.name);
        },
      );
      owner.mountRoot(
        Host(
          Provider<_Foo>.value(value: const _Foo('a'), child: consumer),
          (state) => host = state,
        ),
      );
      expect(names, ['a']);

      host.show(Provider<_Foo>.value(value: const _Foo('b'), child: consumer));
      owner.flush();
      expect(names, ['a', 'b']);
    });

    test('hands its child to the builder, and a change does not build it', () {
      var childBuilds = 0;
      final received = <Component?>[];
      late HostState host;
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final child = _Counting(() => childBuilds++);
      final consumer = Consumer<_Foo>(
        builder: (context, foo, child) {
          received.add(child);
          return Node(foo.name, children: [child!]);
        },
        child: child,
      );
      final root = owner.mountRoot(
        Host(
          Provider<_Foo>.value(value: const _Foo('a'), child: consumer),
          (state) => host = state,
        ),
      );
      expect(_labels(root), ['a', 'child']);

      host.show(Provider<_Foo>.value(value: const _Foo('b'), child: consumer));
      owner.flush();
      expect(_labels(root), ['b', 'child']);
      expect(received, [same(child), same(child)]);
      expect(childBuilds, 1);
    });

    test('standing alone with no child, hands null to the builder', () {
      final received = <Component?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      owner.mountRoot(
        Provider<_Foo>.value(
          value: const _Foo('a'),
          child: Consumer<_Foo>(
            builder: (context, foo, child) {
              received.add(child);
              return Leaf(foo.name);
            },
          ),
        ),
      );
      expect(received, [null]);
    });

    test('as a link of a Nest, receives the rest of the chain', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final root = owner.mountRoot(
        Nest(
          children: [
            Provider<_Foo>.value(value: const _Foo('a')),
            Consumer<_Foo>(
              builder: (context, foo, child) =>
                  Node('consumer', children: [child!]),
            ),
            const _Frame('frame'),
          ],
          child: const Leaf('leaf'),
        ),
      );
      expect(_labels(root), ['consumer', 'frame', 'leaf']);
    });

    test('as a link of a MultiProvider, receives the rest of the chain', () {
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      final root = owner.mountRoot(
        MultiProvider(
          providers: [
            Provider<_Foo>.value(value: const _Foo('a')),
            Consumer<_Foo>(
              builder: (context, foo, child) =>
                  Node('consumer', children: [child!]),
            ),
            const _Frame('frame'),
          ],
          child: const Leaf('leaf'),
        ),
      );
      expect(_labels(root), ['consumer', 'frame', 'leaf']);
    });

    test('with no value of a non-nullable type, holds the error of watch', () {
      var calls = 0;
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      final root = owner.mountRoot(
        Consumer<_Foo>(
          builder: (context, foo, child) {
            calls++;
            return Leaf(foo.name);
          },
        ),
      );
      expect(
        owner.takeErrors().single.exception,
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('watch<_Foo>() found no provider of _Foo'),
            contains('watch<_Foo?>()'),
          ),
        ),
      );
      expect(
        elementsWhere(root, (e) => e.component is ErrorComponent),
        hasLength(1),
      );
      expect(calls, 0);
    });

    test('with no value of a nullable type, hands null to the builder', () {
      final values = <_Foo?>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      owner.mountRoot(
        Consumer<_Foo?>(
          builder: (context, foo, child) {
            values.add(foo);
            return const Leaf('none');
          },
        ),
      );
      expect(values, [null]);
    });

    test('receives the value of a provider that the same build mounts', () {
      final watched = <String>[];
      final consumed = <String>[];
      final owner = BuildOwner();
      addTearDown(owner.dispose);
      owner.mountRoot(
        Provider<_Foo>.value(
          value: const _Foo('outer'),
          child: _ProvidesAndConsumes(watched: watched, consumed: consumed),
        ),
      );
      expect(watched, ['outer']);
      expect(consumed, ['inner']);
    });
  });
}
