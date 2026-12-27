// What a provider that refuses a new configuration costs, and how it comes
// back.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

final class _Participant with TreeLifecycleParticipant {
  _Participant(this.name, this.log);
  final String name;
  final List<String> log;
  @override
  void initState(TreeSnapshotReader reader) => log.add('init $name');
  @override
  void dispose() => log.add('dispose $name');
}

class _Watcher extends StatelessComponent {
  const _Watcher(this.read);
  final String Function(BuildContext context) read;
  @override
  Component build(BuildContext context) => Leaf(read(context));
}

void main() {
  late RecordingBuildOwner owner;
  late List<String> log;
  late HostState host;
  late Element root;

  setUp(() {
    owner = RecordingBuildOwner();
    log = [];
  });
  tearDown(() {
    owner.dispose();
    expect(owner.errors, isEmpty, reason: 'reports that no test took');
  });

  void mount(Component initial) =>
      root = owner.mountRoot(Host(initial, (state) => host = state));

  List<String> shown() => [
    for (final e in elementsWhere(root, (e) => e.component is Leaf))
      (e.component as Leaf).tag,
  ];

  void expectRefused() {
    final report = owner.takeErrors().single;
    expect(report.exception, isStateError);
    expect(report.context, 'building Host#${root.elementId}');
    Element? child;
    root.visitChildren((element) => child = element);
    expect(child!.component, isA<ErrorComponent>());
    expect(owner.needsFlush, isFalse);
  }

  test('a Provider that refused a switch from create to value is dropped, '
      'and builds again when it is given create', () {
    var made = 0;
    Component creates() => Provider<String>(
      create: (_) => 'made ${++made}',
      dispose: (value) => log.add('dispose $value'),
      child: _Watcher((context) => context.watch<String>()),
    );
    mount(creates());
    expect(shown(), ['made 1']);

    host.show(
      Provider<String>.value(
        value: 'adopted',
        child: _Watcher((context) => context.watch<String>()),
      ),
    );
    owner.flush();
    expectRefused();
    // The value it had created is disposed, once.
    expect(log, ['dispose made 1']);

    host.show(creates());
    owner.flush();
    expect(shown(), ['made 2']);
    owner.unmountRoot();
    expect(log, ['dispose made 1', 'dispose made 2']);
  });

  test('a ProxyProvider whose update throws keeps its value, and hands it to '
      'the next update', () {
    final previous = <String?>[];
    Component proxied(int input) => Provider<int>.value(
      value: input,
      child: ProxyProvider<int, String>(
        create: (_) => 'created',
        update: (_, n, before) {
          previous.add(before);
          return n < 0 ? throw StateError('update') : 'derived $n';
        },
        dispose: (value) => log.add('dispose $value'),
        child: _Watcher((context) => context.watch<String>()),
      ),
    );
    mount(proxied(1));
    expect(shown(), ['derived 1']);
    log.clear();
    previous.clear();

    for (final bad in [-1, -2]) {
      host.show(proxied(bad));
      owner.flush();
      final report = owner.takeErrors().single;
      expect(report.exception, isStateError);
      expect(report.context, startsWith('building ProxyProvider<'));
      expect(shown(), isEmpty);
      expect(log, isEmpty);
    }

    host.show(proxied(2));
    owner.flush();
    expect(shown(), ['derived 2']);
    expect(previous, ['derived 1', 'derived 1', 'derived 1']);
    expect(log, ['dispose derived 1']);

    // The value of a proxy that fails and is then unmounted goes once.
    host.show(proxied(-3));
    owner.flush();
    expect(owner.takeErrors(), hasLength(1));
    owner.unmountRoot();
    expect(log, ['dispose derived 1', 'dispose derived 2']);
  });

  group('a ProxyProvider whose input is withdrawn', () {
    late List<String?> previous;
    setUp(() => previous = []);

    // A negative input makes the update throw, and null withdraws the input.
    Component proxied(int? input, {bool seeded = false}) =>
        InheritedComponent<int?>(
          value: input,
          child: ProxyProvider<int, String>(
            create: seeded ? (_) => 'created' : null,
            update: (_, n, before) {
              previous.add(before);
              return n < 0 ? throw StateError('update') : 'derived $n';
            },
            dispose: (value) => log.add('dispose $value'),
            child: _Watcher((context) => context.watch<String?>() ?? 'none'),
          ),
        );

    void show(int? input, {bool seeded = false}) {
      host.show(proxied(input, seeded: seeded));
      owner.flush();
    }

    test('after an update disposes its value once, in that flush', () {
      mount(proxied(1));
      show(2);
      expect(log, ['dispose derived 1']);

      show(null);
      expect(shown(), ['none']);
      expect(log, ['dispose derived 1', 'dispose derived 2']);

      show(3);
      expect(shown(), ['derived 3']);
      expect(previous, [null, 'derived 1', null]);
      owner.unmountRoot();
      expect(log, [
        'dispose derived 1',
        'dispose derived 2',
        'dispose derived 3',
      ]);
    });

    test('after an update that threw disposes its value once, in that '
        'flush', () {
      mount(proxied(1));
      show(-1);
      expect(owner.takeErrors(), hasLength(1));
      expect(log, isEmpty);

      show(null);
      expect(shown(), ['none']);
      expect(log, ['dispose derived 1']);

      show(2);
      expect(shown(), ['derived 2']);
      expect(previous, [null, 'derived 1', null]);
      owner.unmountRoot();
      expect(log, ['dispose derived 1', 'dispose derived 2']);
    });

    test('after an update that threw, and given back before the finalize, '
        'keeps a value that the next update returns again', () {
      final only = Object();
      final disposed = <Object>[];
      final previous = <Object?>[];
      Component place(int? input) => InheritedComponent<int?>(
        value: input,
        child: ProxyProvider<int, Object>(
          update: (_, n, before) {
            previous.add(before);
            return n < 0 ? throw StateError('update') : only;
          },
          dispose: disposed.add,
          child: _Watcher(
            (context) =>
                identical(context.watch<Object?>(), only) ? 'only' : 'none',
          ),
        ),
      );
      root = owner.mountRoot(place(1))
        ..update(place(-1))
        ..update(place(null));
      expect(shown(), ['none']);
      root.update(place(2));
      expect(disposed, isEmpty);

      owner.flush();
      expect(owner.takeErrors().single.exception, isStateError);
      expect(previous, [null, same(only), null]);
      expect(shown(), ['only']);
      expect(disposed, isEmpty);
      owner.unmountRoot();
      expect(disposed, [same(only)]);
    });

    test('before any update returned keeps the value it created', () {
      mount(proxied(null, seeded: true));
      show(-1, seeded: true);
      expect(owner.takeErrors(), hasLength(1));
      show(null, seeded: true);
      expect(log, isEmpty);

      show(1, seeded: true);
      expect(previous, ['created', 'created']);
      expect(log, ['dispose created']);
    });
  });

  group('a LifecycleProvider', () {
    Component watcher() =>
        _Watcher((context) => context.watch<_Participant>().name);

    test('that refused a switch from create to value is dropped, and builds '
        'again when it is given create', () {
      var made = 0;
      Component creates() => LifecycleProvider<_Participant>(
        create: () => _Participant('made ${++made}', log),
        child: watcher(),
      );
      mount(creates());
      host.show(
        LifecycleProvider<_Participant>.value(
          _Participant('adopted', log),
          child: watcher(),
        ),
      );
      owner.flush();
      expectRefused();
      expect(log, ['init made 1', 'dispose made 1']);

      host.show(creates());
      owner.flush();
      expect(shown(), ['made 2']);
      expect(log.last, 'init made 2');
    });

    test('that is given another participant is dropped and mounted '
        'fresh', () {
      Component adopts(_Participant participant) =>
          LifecycleProvider<_Participant>.value(participant, child: watcher());
      mount(adopts(_Participant('first', log)));
      final second = _Participant('second', log);
      host.show(adopts(second));
      owner.flush();
      expectRefused();

      host.show(adopts(second));
      owner.flush();
      expect(shown(), ['second']);
      // The tree disposes no participant it adopted.
      expect(log, ['init first', 'init second']);
    });
  });
}
