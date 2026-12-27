import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

final class _Source1 {
  const _Source1(this.value);
  final int value;
}

final class _Source2 {
  const _Source2(this.value);
  final int value;
}

final class _Source3 {
  const _Source3(this.value);
  final int value;
}

final class _Source4 {
  const _Source4(this.value);
  final int value;
}

final class _Source5 {
  const _Source5(this.value);
  final int value;
}

final class _Source6 {
  const _Source6(this.value);
  final int value;
}

final class _Derived {
  _Derived(Iterable<int> values) : values = List.unmodifiable(values);

  final List<int> values;
}

final class _UpdateCall {
  const _UpdateCall({
    required this.values,
    required this.previous,
    required this.result,
  });

  final List<int> values;
  final _Derived? previous;
  final _Derived result;
}

_Derived _derive(
  List<_UpdateCall> calls,
  List<int> values,
  _Derived? previous,
) {
  final result = _Derived(values);
  calls.add(_UpdateCall(values: values, previous: previous, result: result));
  return result;
}

final class _Leaf extends Component {
  const _Leaf();

  @override
  Element createElement() => _LeafElement(this);
}

final class _LeafElement extends Element {
  _LeafElement(_Leaf super.component);
}

final class _DerivedWatch extends StatelessComponent {
  const _DerivedWatch(this.observations);

  final List<List<int>?> observations;

  @override
  Component build(BuildContext context) {
    observations.add(context.watch<_Derived?>()?.values);
    return const _Leaf();
  }
}

/// A stable six-source ancestor. Updating one slot retains the other five
/// identities and never re-describes [child], so only that dependency edge
/// dirties the proxy under test.
final class _Sources extends StatefulComponent {
  const _Sources({required this.onCreate, required this.child});

  final void Function(_SourcesState state) onCreate;
  final Component child;

  @override
  State<_Sources> createState() {
    final state = _SourcesState();
    onCreate(state);
    return state;
  }
}

final class _SourcesState extends State<_Sources> {
  _Source1 _source1 = const _Source1(1);
  _Source2 _source2 = const _Source2(2);
  _Source3 _source3 = const _Source3(3);
  _Source4 _source4 = const _Source4(4);
  _Source5 _source5 = const _Source5(5);
  _Source6 _source6 = const _Source6(6);

  void change(int source, int value) {
    setState(() {
      switch (source) {
        case 1:
          _source1 = _Source1(value);
        case 2:
          _source2 = _Source2(value);
        case 3:
          _source3 = _Source3(value);
        case 4:
          _source4 = _Source4(value);
        case 5:
          _source5 = _Source5(value);
        case 6:
          _source6 = _Source6(value);
        default:
          throw ArgumentError.value(source, 'source');
      }
    });
  }

  @override
  Component build(BuildContext context) => Nest(
    children: [
      Provider<_Source1>.value(value: _source1),
      Provider<_Source2>.value(value: _source2),
      Provider<_Source3>.value(value: _source3),
      Provider<_Source4>.value(value: _source4),
      Provider<_Source5>.value(value: _source5),
      Provider<_Source6>.value(value: _source6),
    ],
    child: component.child,
  );
}

final class _DerivedTeardownRead extends StatefulComponent {
  const _DerivedTeardownRead(this.events);

  final List<String> events;

  @override
  State<_DerivedTeardownRead> createState() => _DerivedTeardownReadState();
}

final class _DerivedTeardownReadState extends State<_DerivedTeardownRead> {
  _Derived? _derived;

  @override
  void didChangeDependencies() {
    _derived = context.watch<_Derived?>();
  }

  @override
  Component build(BuildContext context) => const _Leaf();

  @override
  void dispose() {
    component.events.add('teardown read ${_derived?.values.single}');
  }
}

final class _OwnedResult {
  const _OwnedResult(this.name);

  final String name;
}

final class _AdoptedSource {
  _AdoptedSource(this.value, this.events);

  final int value;
  final List<String> events;
  bool disposed = false;

  void dispose() {
    disposed = true;
    events.add('dispose adopted $value');
  }
}

final class _AdoptedSourceHost extends StatefulComponent {
  const _AdoptedSourceHost({
    required this.initial,
    required this.onCreate,
    required this.child,
  });

  final _AdoptedSource initial;
  final void Function(_AdoptedSourceHostState state) onCreate;
  final Component child;

  @override
  State<_AdoptedSourceHost> createState() {
    final state = _AdoptedSourceHostState();
    onCreate(state);
    return state;
  }
}

final class _AdoptedSourceHostState extends State<_AdoptedSourceHost> {
  late _AdoptedSource _source;

  @override
  void initState() => _source = component.initial;

  void update(_AdoptedSource source) => setState(() => _source = source);

  @override
  Component build(BuildContext context) =>
      Provider<_AdoptedSource>.value(value: _source, child: component.child);
}

final class _OwnedWatch extends StatelessComponent {
  const _OwnedWatch(this.observations);

  final List<String?> observations;

  @override
  Component build(BuildContext context) {
    observations.add(context.watch<_OwnedResult?>()?.name);
    return const _Leaf();
  }
}

/// A configuration, by identity.
final class _Config {
  const _Config(this.name, {this.enabled = true});

  final String name;
  final bool enabled;
}

/// A value that counts its disposals. It is equal to another of the same
/// [name] and not identical to it.
final class _Service {
  _Service(this.name);

  final String name;
  int disposals = 0;

  bool get live => disposals == 0;

  void dispose() => disposals++;

  @override
  bool operator ==(Object other) => other is _Service && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

final class _Boom implements Exception {
  const _Boom();
}

/// Watches `_Service?`, and hands [onBuild] its state and what it read.
final class _ServiceWatch extends StatefulComponent {
  const _ServiceWatch(this.onBuild);

  final void Function(State<_ServiceWatch> state, _Service? service) onBuild;

  @override
  State<_ServiceWatch> createState() => _ServiceWatchState();
}

final class _ServiceWatchState extends State<_ServiceWatch> {
  @override
  Component build(BuildContext context) {
    component.onBuild(this, context.watch<_Service?>());
    return const _Leaf();
  }
}

/// Keeps the `_Service?` it watches, and logs its disposal with what it kept.
final class _ServiceKeeper extends StatefulComponent {
  const _ServiceKeeper(this.log);

  final List<String> log;

  @override
  State<_ServiceKeeper> createState() => _ServiceKeeperState();
}

final class _ServiceKeeperState extends State<_ServiceKeeper> {
  _Service? _kept;

  @override
  void didChangeDependencies() => _kept = context.watch<_Service?>();

  @override
  Component build(BuildContext context) => const _Leaf();

  @override
  void dispose() =>
      component.log.add('dispose state, $_kept live: ${_kept?.live}');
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

/// Provides [config], which may be absent, to [child].
Component _under(_Config? config, Component child) =>
    Provider<_Config?>.value(value: config, child: child);

/// The only proxy beneath [root] that provides a [_Service].
Element _proxyElement(Element root) =>
    elementsWhere(root, (e) => e is InheritedProviderElement<_Service>).single;

/// Flushes [owner], and expects one report that matches [error] and one
/// stand-in, as the child of the proxy that provides an [R] beneath [root].
/// Returns that proxy.
Element _flushHolding<R>(
  RecordingBuildOwner owner,
  Element root,
  Matcher error,
) {
  owner.flush();
  expect(owner.takeErrors().single.exception, error);
  final proxy = elementsWhere(
    root,
    (e) => e is InheritedProviderElement<R>,
  ).single;
  Element? child;
  proxy.visitChildren((element) => child = element);
  expect(child!.component, isA<ErrorComponent>());
  return proxy;
}

_Derived _update1(BuildContext _, _Source1 v1, _Derived? _) =>
    _Derived([v1.value]);

_Derived _update2(BuildContext _, _Source1 v1, _Source2 v2, _Derived? _) =>
    _Derived([v1.value, v2.value]);

_Derived _update3(
  BuildContext _,
  _Source1 v1,
  _Source2 v2,
  _Source3 v3,
  _Derived? _,
) => _Derived([v1.value, v2.value, v3.value]);

_Derived _update4(
  BuildContext _,
  _Source1 v1,
  _Source2 v2,
  _Source3 v3,
  _Source4 v4,
  _Derived? _,
) => _Derived([v1.value, v2.value, v3.value, v4.value]);

_Derived _update5(
  BuildContext _,
  _Source1 v1,
  _Source2 v2,
  _Source3 v3,
  _Source4 v4,
  _Source5 v5,
  _Derived? _,
) => _Derived([v1.value, v2.value, v3.value, v4.value, v5.value]);

_Derived _update6(
  BuildContext _,
  _Source1 v1,
  _Source2 v2,
  _Source3 v3,
  _Source4 v4,
  _Source5 v5,
  _Source6 v6,
  _Derived? _,
) => _Derived([v1.value, v2.value, v3.value, v4.value, v5.value, v6.value]);

void main() {
  test('arity 1 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy = ProxyProvider<_Source1, _Derived>(
      update: (_, value, previous) => _derive(calls, [value.value], previous),
      child: _DerivedWatch(observations),
    );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1]);
    expect(calls.single.previous, isNull);
    expect(observations, [
      [1],
    ]);

    final first = calls.single.result;
    sources.change(1, 11);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [11]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [11]);
  });

  test('arity 2 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy = ProxyProvider2<_Source1, _Source2, _Derived>(
      update: (_, value1, value2, previous) =>
          _derive(calls, [value1.value, value2.value], previous),
      child: _DerivedWatch(observations),
    );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1, 2]);
    expect(calls.single.previous, isNull);

    final first = calls.single.result;
    sources.change(2, 22);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [1, 22]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [1, 22]);
  });

  test('arity 3 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy = ProxyProvider3<_Source1, _Source2, _Source3, _Derived>(
      update: (_, value1, value2, value3, previous) =>
          _derive(calls, [value1.value, value2.value, value3.value], previous),
      child: _DerivedWatch(observations),
    );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1, 2, 3]);
    expect(calls.single.previous, isNull);

    final first = calls.single.result;
    sources.change(3, 33);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [1, 2, 33]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [1, 2, 33]);
  });

  test('arity 4 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy =
        ProxyProvider4<_Source1, _Source2, _Source3, _Source4, _Derived>(
          update: (_, value1, value2, value3, value4, previous) => _derive(
            calls,
            [value1.value, value2.value, value3.value, value4.value],
            previous,
          ),
          child: _DerivedWatch(observations),
        );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1, 2, 3, 4]);
    expect(calls.single.previous, isNull);

    final first = calls.single.result;
    sources.change(4, 44);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [1, 2, 3, 44]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [1, 2, 3, 44]);
  });

  test('arity 5 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy =
        ProxyProvider5<
          _Source1,
          _Source2,
          _Source3,
          _Source4,
          _Source5,
          _Derived
        >(
          update: (_, value1, value2, value3, value4, value5, previous) =>
              _derive(calls, [
                value1.value,
                value2.value,
                value3.value,
                value4.value,
                value5.value,
              ], previous),
          child: _DerivedWatch(observations),
        );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1, 2, 3, 4, 5]);
    expect(calls.single.previous, isNull);

    final first = calls.single.result;
    sources.change(5, 55);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [1, 2, 3, 4, 55]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [1, 2, 3, 4, 55]);
  });

  test('arity 6 rebuilds after a watched ancestor changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy =
        ProxyProvider6<
          _Source1,
          _Source2,
          _Source3,
          _Source4,
          _Source5,
          _Source6,
          _Derived
        >(
          update:
              (_, value1, value2, value3, value4, value5, value6, previous) =>
                  _derive(calls, [
                    value1.value,
                    value2.value,
                    value3.value,
                    value4.value,
                    value5.value,
                    value6.value,
                  ], previous),
          child: _DerivedWatch(observations),
        );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    expect(calls.single.values, [1, 2, 3, 4, 5, 6]);
    expect(calls.single.previous, isNull);

    final first = calls.single.result;
    sources.change(6, 66);
    owner.flush();
    expect(calls, hasLength(2));
    expect(calls.last.values, [1, 2, 3, 4, 5, 66]);
    expect(calls.last.previous, same(first));
    expect(observations.last, [1, 2, 3, 4, 5, 66]);
  });

  test('ProxyProvider3 rebuilds when each declared dependency changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy = ProxyProvider3<_Source1, _Source2, _Source3, _Derived>(
      update: (_, value1, value2, value3, previous) =>
          _derive(calls, [value1.value, value2.value, value3.value], previous),
      child: _DerivedWatch(observations),
    );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    final expected = [1, 2, 3];
    for (var source = 1; source <= 3; source++) {
      expected[source - 1] = 100 + source;
      sources.change(source, 100 + source);
      owner.flush();
      expect(calls, hasLength(source + 1));
      expect(calls.last.values, expected);
      expect(observations.last, expected);
    }
  });

  test('ProxyProvider6 rebuilds when each declared dependency changes', () {
    final calls = <_UpdateCall>[];
    final observations = <List<int>?>[];
    late _SourcesState sources;
    final proxy =
        ProxyProvider6<
          _Source1,
          _Source2,
          _Source3,
          _Source4,
          _Source5,
          _Source6,
          _Derived
        >(
          update:
              (_, value1, value2, value3, value4, value5, value6, previous) =>
                  _derive(calls, [
                    value1.value,
                    value2.value,
                    value3.value,
                    value4.value,
                    value5.value,
                    value6.value,
                  ], previous),
          child: _DerivedWatch(observations),
        );
    final owner = BuildOwner();
    addTearDown(owner.dispose);

    owner.mountRoot(
      _Sources(onCreate: (state) => sources = state, child: proxy),
    );
    final expected = [1, 2, 3, 4, 5, 6];
    for (var source = 1; source <= 6; source++) {
      expected[source - 1] = 100 + source;
      sources.change(source, 100 + source);
      owner.flush();
      expect(calls, hasLength(source + 1));
      expect(calls.last.values, expected);
      expect(observations.last, expected);
    }
  });

  test('shared machinery disposes after descendant teardown', () {
    final events = <String>[];
    final owner = BuildOwner();

    owner.mountRoot(
      Nest(
        children: [
          Provider<_Source1>(
            create: (_) {
              events.add('create outer');
              return const _Source1(7);
            },
            dispose: (value) => events.add('dispose outer ${value.value}'),
          ),
          ProxyProvider<_Source1, _Derived>(
            update: (_, source, previous) {
              events.add('update proxy');
              return _Derived([source.value]);
            },
            dispose: (value) =>
                events.add('dispose proxy ${value.values.single}'),
          ),
        ],
        child: _DerivedTeardownRead(events),
      ),
    );
    expect(events, ['create outer', 'update proxy']);

    owner.dispose();
    expect(events, [
      'create outer',
      'update proxy',
      'teardown read 7',
      'dispose proxy 7',
      'dispose outer 7',
    ]);
  });

  test('owned replacements dispose once and adopted sources never dispose', () {
    final events = <String>[];
    final observations = <String?>[];
    final adopted = [
      _AdoptedSource(1, events),
      _AdoptedSource(2, events),
      _AdoptedSource(3, events),
    ];
    late _AdoptedSourceHostState sources;
    final proxy = ProxyProvider<_AdoptedSource, _OwnedResult>(
      create: (_) {
        events.add('create component');
        return const _OwnedResult('component');
      },
      update: (_, source, previous) {
        events.add('update ${source.value} previous ${previous?.name}');
        if (source.value == 3) return previous!;
        return _OwnedResult(source.value == 1 ? 'first' : 'second');
      },
      dispose: (value) => events.add('dispose ${value.name}'),
      child: _OwnedWatch(observations),
    );
    final owner = BuildOwner();

    owner.mountRoot(
      _AdoptedSourceHost(
        initial: adopted[0],
        onCreate: (state) => sources = state,
        child: proxy,
      ),
    );
    expect(events, [
      'create component',
      'update 1 previous component',
      'dispose component',
    ]);
    expect(observations, ['first']);

    sources.update(adopted[1]);
    owner.flush();
    expect(events, [
      'create component',
      'update 1 previous component',
      'dispose component',
      'update 2 previous first',
      'dispose first',
    ]);
    expect(observations.last, 'second');

    sources.update(adopted[2]);
    owner.flush();
    expect(events.last, 'update 3 previous second');
    expect(events.where((event) => event == 'dispose second'), isEmpty);
    expect(observations.last, 'second');

    owner.dispose();
    expect(events.where((event) => event == 'dispose component'), hasLength(1));
    expect(events.where((event) => event == 'dispose first'), hasLength(1));
    expect(events.where((event) => event == 'dispose second'), hasLength(1));
    expect(
      events.where((event) => event.startsWith('dispose adopted')),
      isEmpty,
    );
    expect(adopted.every((source) => !source.disposed), isTrue);
  });

  test('missing dependencies withhold R', () {
    final observations = <List<int>?>[];
    final disposed = <_Derived>[];
    var updates = 0;
    final owner = BuildOwner();

    owner.mountRoot(
      ProxyProvider6<
        _Source1,
        _Source2,
        _Source3,
        _Source4,
        _Source5,
        _Source6,
        _Derived
      >(
        create: (_) => _Derived(const [0]),
        update: (_, value1, value2, value3, value4, value5, value6, previous) {
          updates++;
          return _Derived(const []);
        },
        dispose: disposed.add,
        child: _DerivedWatch(observations),
      ),
    );

    expect(updates, 0);
    expect(observations, [null]);

    owner.dispose();
    expect(disposed, hasLength(1));
    expect(disposed.single.values, [0]);
  });

  group('a service that comes and goes', () {
    test('is read as null, the service and null by a watcher that keeps its '
        'State', () {
      final seen = <String?>[];
      final states = <Object>[];
      final proxy = ProxyProvider<_Config, _Service?>(
        update: (_, config, previous) => previous ?? _Service(config.name),
        dispose: (service) => service?.dispose(),
        child: _ServiceWatch((state, service) {
          states.add(state);
          seen.add(service?.name);
        }),
      );
      late HostState host;
      final owner = _owner()
        ..mountRoot(Host(_under(null, proxy), (state) => host = state));
      expect(seen, [null]);

      host.show(_under(const _Config('a'), proxy));
      owner.flush();
      expect(seen, [null, 'a']);

      host.show(_under(null, proxy));
      owner.flush();
      expect(seen, [null, 'a', null]);
      expect(states, everyElement(same(states.first)));
    });
  });

  group('a service behind a watched configuration', () {
    ProxyProvider0<_Service?> proxy(Component child, {List<String>? log}) {
      var made = 0;
      return ProxyProvider0<_Service?>(
        update: (context, previous) => context.watch<_Config>().enabled
            ? previous ?? _Service('${++made}')
            : null,
        dispose: (service) {
          log?.add('dispose service');
          service?.dispose();
        },
        child: child,
      );
    }

    test('is read while the configuration enables it, and is null while it '
        'does not', () {
      final seen = <_Service?>[];
      final states = <Object>[];
      final link = proxy(
        _ServiceWatch((state, service) {
          seen.add(service);
          states.add(state);
        }),
      );
      late HostState host;
      final owner = _owner()
        ..mountRoot(
          Host(_under(const _Config('a'), link), (state) => host = state),
        );
      void show(_Config config) {
        host.show(_under(config, link));
        owner.flush();
      }

      final first = seen.single!;

      show(const _Config('b'));
      expect(seen, [same(first)], reason: 'the identical service is kept');
      expect(first.disposals, 0);

      show(const _Config('c', enabled: false));
      expect(seen, [same(first), null]);
      expect(first.disposals, 1);

      show(const _Config('d'));
      final second = seen.last!;
      expect(seen, [same(first), null, same(second)]);
      expect(second, isNot(same(first)));
      expect(second.disposals, 0);
      expect(first.disposals, 1);
      expect(states, everyElement(same(states.first)));
    });

    test('is disposed when the flush in which it went absent has ended, after '
        'a state which that flush dropped', () {
      final log = <String>[];
      late HostState services;
      late HostState child;
      // The proxy is one instance, so only the configuration reaches it.
      final link = proxy(
        Host(_ServiceKeeper(log), (state) => child = state),
        log: log,
      );
      final owner = _owner()
        ..mountRoot(
          Host(_under(const _Config('a'), link), (state) => services = state),
        );

      services.show(_under(const _Config('b', enabled: false), link));
      child.show(const _Leaf());
      owner.flush();
      expect(log, ['dispose state, 1 live: true', 'dispose service']);
    });
  });

  group('a proxy is one element', () {
    const child = _Leaf();
    const sources = [
      Provider<_Source1>.value(value: _Source1(1)),
      Provider<_Source2>.value(value: _Source2(2)),
      Provider<_Source3>.value(value: _Source3(3)),
      Provider<_Source4>.value(value: _Source4(4)),
      Provider<_Source5>.value(value: _Source5(5)),
      Provider<_Source6>.value(value: _Source6(6)),
    ];
    late List<_Derived> created;
    late List<_Derived?> previous;
    late List<_Derived> disposed;
    setUp(() {
      created = [];
      previous = [];
      disposed = [];
    });

    _Derived create(BuildContext _) {
      final value = _Derived(const [-1]);
      created.add(value);
      return value;
    }

    // An absent input reads as 0.
    _Derived derive(List<Object?> inputs, _Derived? last) {
      previous.add(last);
      return _Derived([
        for (final input in inputs)
          switch (input) {
            _Source1(:final value) ||
            _Source2(:final value) ||
            _Source3(:final value) ||
            _Source4(:final value) ||
            _Source5(:final value) ||
            _Source6(:final value) => value,
            _ => 0,
          },
      ]);
    }

    // The proxy of each arity, over the first of these inputs.
    List<Component> proxiesOf<T1, T2, T3, T4, T5, T6>() => [
      ProxyProvider<T1, _Derived>(
        create: create,
        update: (_, v1, last) => derive([v1], last),
        dispose: disposed.add,
        child: child,
      ),
      ProxyProvider2<T1, T2, _Derived>(
        create: create,
        update: (_, v1, v2, last) => derive([v1, v2], last),
        dispose: disposed.add,
        child: child,
      ),
      ProxyProvider3<T1, T2, T3, _Derived>(
        create: create,
        update: (_, v1, v2, v3, last) => derive([v1, v2, v3], last),
        dispose: disposed.add,
        child: child,
      ),
      ProxyProvider4<T1, T2, T3, T4, _Derived>(
        create: create,
        update: (_, v1, v2, v3, v4, last) => derive([v1, v2, v3, v4], last),
        dispose: disposed.add,
        child: child,
      ),
      ProxyProvider5<T1, T2, T3, T4, T5, _Derived>(
        create: create,
        update: (_, v1, v2, v3, v4, v5, last) =>
            derive([v1, v2, v3, v4, v5], last),
        dispose: disposed.add,
        child: child,
      ),
      ProxyProvider6<T1, T2, T3, T4, T5, T6, _Derived>(
        create: create,
        update: (_, v1, v2, v3, v4, v5, v6, last) =>
            derive([v1, v2, v3, v4, v5, v6], last),
        dispose: disposed.add,
        child: child,
      ),
    ];

    // Mounts [proxy] beneath the first [inputs] sources, less the one numbered
    // [without]. Checks the elements around it, unmounts the tree, and returns
    // what the proxy provided.
    _Derived? provided(Component proxy, {required int inputs, int? without}) {
      final links = [
        for (var i = 1; i <= inputs; i++)
          if (i != without) sources[i - 1],
      ];
      final parent = Node('parent', children: [proxy]);
      final owner = _owner();
      final root = owner.mountRoot(
        links.isEmpty ? parent : Nest(children: links, child: parent),
      );
      final parentElement =
          elementsWhere(root, (e) => e is NodeElement).single as NodeElement;
      final proxyElement = parentElement.children.single;
      expect(proxyElement, isA<InheritedProviderElement<_Derived?>>());
      expect(proxyElement.component, same(proxy));
      final children = <Element>[];
      proxyElement.visitChildren(children.add);
      expect(children, [isA<_LeafElement>()]);
      final value = children.single.context.read<_Derived?>();
      owner.unmountRoot();
      return value;
    }

    test('ProxyProvider0', () {
      final log = <Object?>[];
      ProxyProvider0<_Derived?> proxy(_Derived? value) =>
          ProxyProvider0<_Derived?>(
            update: (_, previous) {
              log.add(previous);
              return value;
            },
            child: child,
          );
      final value = _Derived(const [0]);
      expect(provided(proxy(value), inputs: 0), same(value));
      expect(provided(proxy(null), inputs: 0), isNull);
      expect(log, [null, null]);
    });

    for (var arity = 1; arity <= 6; arity++) {
      final name = 'ProxyProvider${arity == 1 ? '' : arity}';

      test(name, () {
        final proxies =
            proxiesOf<
              _Source1,
              _Source2,
              _Source3,
              _Source4,
              _Source5,
              _Source6
            >();
        final proxy = proxies[arity - 1];
        final value = provided(proxy, inputs: arity)!;
        expect(value.values, [for (var i = 1; i <= arity; i++) i]);
        expect(previous, [same(created.single)]);
        expect(disposed, [same(created.single), same(value)]);

        for (var without = 1; without <= arity; without++) {
          created.clear();
          previous.clear();
          disposed.clear();
          expect(
            provided(proxy, inputs: arity, without: without),
            isNull,
            reason: 'input $without is required',
          );
          expect(previous, isEmpty);
          expect(disposed, [same(created.single)]);
        }
      });

      test('$name, which passes an absent nullable input as null', () {
        final proxies =
            proxiesOf<
              _Source1?,
              _Source2?,
              _Source3?,
              _Source4?,
              _Source5?,
              _Source6?
            >();
        for (var without = 1; without <= arity; without++) {
          final value = provided(
            proxies[arity - 1],
            inputs: arity,
            without: without,
          );
          expect(value?.values, [
            for (var i = 1; i <= arity; i++) i == without ? 0 : i,
          ]);
        }
      });
    }
  });

  group('when update runs', () {
    late int updates;
    setUp(() => updates = 0);

    ProxyProvider<_Config, _Service> proxy({Component? child, Key? key}) =>
        ProxyProvider<_Config, _Service>(
          key: key,
          update: (_, config, previous) {
            updates++;
            return previous ?? _Service(config.name);
          },
          child: child,
        );

    test('once at mount, for a changed input, for a new configuration, and '
        'for both together', () {
      const child = _Leaf();
      const a = _Config('a');
      const b = _Config('b');
      final first = proxy(child: child);
      final second = proxy(child: child);
      late HostState host;
      final owner = _owner()
        ..mountRoot(Host(_under(a, first), (state) => host = state));
      expect(updates, 1);

      host.show(_under(b, first));
      owner.flush();
      expect(updates, 2, reason: 'the input changed');

      host.show(_under(b, second));
      owner.flush();
      expect(updates, 3, reason: 'the configuration changed');

      host.show(_under(a, first));
      owner.flush();
      expect(updates, 4, reason: 'both changed');
    });

    test('once after a move by a GlobalKey, with the identical input', () {
      final moving = proxy(key: GlobalKey(), child: const _Leaf());
      Component place({required bool left}) => _under(
        const _Config('a'),
        Node(
          'places',
          children: [
            Node('left', children: [if (left) moving]),
            Node('right', children: [if (!left) moving]),
          ],
        ),
      );
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        Host(place(left: true), (state) => host = state),
      );
      final element = _proxyElement(root);

      host.show(place(left: false));
      owner.flush();
      expect(_proxyElement(root), same(element));
      expect(updates, 2);
    });

    test('not for a new downstream from a Nest', () {
      final link = proxy();
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        _under(
          const _Config('a'),
          Host(
            Nest(children: [link], child: const Leaf('1')),
            (state) => host = state,
          ),
        ),
      );

      host.show(Nest(children: [link], child: const Leaf('2')));
      owner.flush();
      final leaf = elementsWhere(root, (e) => e is LeafElement).single;
      expect((leaf.component as Leaf).tag, '2');
      expect(updates, 1);
    });

    test('of a ProxyProvider0: once for a change of what it watched', () {
      final proxy = ProxyProvider0<_Service>(
        update: (context, previous) {
          updates++;
          return _Service(context.watch<_Config>().name);
        },
        child: const _Leaf(),
      );
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        Host(_under(const _Config('a'), proxy), (state) => host = state),
      );
      expect(updates, 1);

      host.show(_under(const _Config('b'), proxy));
      owner.flush();
      expect(updates, 2);

      _proxyElement(root).context.markNeedsRebuild();
      owner.flush();
      expect(updates, 2);
    });

    for (final (watches, expected) in [(true, 2), (false, 1)]) {
      test('of a ProxyProvider0 that a GlobalKey moves and that watched '
          '${watches ? 'something: once' : 'nothing: not at all'}', () {
        final moving = ProxyProvider0<_Service>(
          key: GlobalKey(),
          update: (context, previous) {
            updates++;
            if (watches) context.watch<_Config>();
            return previous ?? _Service('s');
          },
          child: const _Leaf(),
        );
        Component place({required bool left}) => _under(
          const _Config('a'),
          Node(
            'places',
            children: [
              Node('left', children: [if (left) moving]),
              Node('right', children: [if (!left) moving]),
            ],
          ),
        );
        late HostState host;
        final owner = _owner();
        final root = owner.mountRoot(
          Host(place(left: true), (state) => host = state),
        );
        final element = _proxyElement(root);
        expect(updates, 1);

        host.show(place(left: false));
        owner.flush();
        expect(_proxyElement(root), same(element));
        expect(updates, expected);
      });
    }

    test('again at the next rebuild when it threw', () {
      var fails = false;
      final previous = <_Service?>[];
      final proxy = ProxyProvider<_Config, _Service>(
        update: (_, config, last) {
          previous.add(last);
          return fails ? throw const _Boom() : _Service(config.name);
        },
        child: const _Leaf(),
      );
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        Host(_under(const _Config('a'), proxy), (state) => host = state),
      );
      final element = _proxyElement(root);

      fails = true;
      host.show(_under(const _Config('b'), proxy));
      expect(_flushHolding<_Service>(owner, root, isA<_Boom>()), same(element));
      expect(previous, [null, _Service('a')]);

      fails = false;
      element.context.markNeedsRebuild();
      owner.flush();
      expect(previous, [null, _Service('a'), _Service('a')]);
      expect(element.context.mounted, isTrue);

      element.context.markNeedsRebuild();
      owner.flush();
      expect(previous, hasLength(3), reason: 'nothing is owed any more');
    });
  });

  group('a value that update replaces', () {
    // What the proxy returned, and what its watcher read in each build.
    late List<_Service> returned;
    late List<_Service?> seen;
    late List<bool> firstLive;
    late HostState host;
    late BuildOwner owner;

    void mount(_Service Function(_Service? previous) update) {
      returned = [];
      seen = [];
      firstLive = [];
      final proxy = ProxyProvider<_Config, _Service>(
        update: (_, _, previous) {
          final next = update(previous);
          returned.add(next);
          return next;
        },
        dispose: (service) => service.dispose(),
        child: _ServiceWatch((_, service) {
          seen.add(service);
          firstLive.add(returned.first.live);
        }),
      );
      owner = _owner()
        ..mountRoot(
          Host(_under(const _Config('a'), proxy), (state) => host = state),
        );
      host.show(_under(const _Config('b'), proxy));
      owner.flush();
    }

    test('is live during the flush and disposed after it, and a watcher '
        'rebuilds for an equal value', () {
      mount((_) => _Service('same'));
      final [first, second] = returned;
      expect(first, second);
      expect(seen, [same(first), same(second)]);
      expect(firstLive, [true, true]);
      expect(first.disposals, 1);
      expect(second.disposals, 0);
    });

    test('by the identical one rebuilds nobody and disposes nothing', () {
      mount((previous) => previous ?? _Service('one'));
      expect(returned, hasLength(2));
      expect(returned.last, same(returned.first));
      expect(seen, [same(returned.first)]);
      expect(returned.first.disposals, 0);
    });
  });

  group('a created value', () {
    late List<_Service> created;
    late List<_Service?> previous;
    late List<_Service?> seen;
    late HostState host;
    late RecordingBuildOwner owner;
    late Element root;

    setUp(() {
      created = [];
      previous = [];
      seen = [];
      owner = _owner();
    });

    _Service make(BuildContext _) {
      final service = _Service('created ${created.length + 1}');
      created.add(service);
      return service;
    }

    // One proxy, whose `update` records what it is given.
    ProxyProvider<_Config, _Service?> proxy(
      _Service? Function(_Config config, _Service? previous) update, {
      ProviderCreate<_Service?>? create,
      void Function(_Service? service)? onBuild,
    }) => ProxyProvider<_Config, _Service?>(
      create: create ?? make,
      update: (_, config, last) {
        previous.add(last);
        return update(config, last);
      },
      dispose: (service) => service!.dispose(),
      child: _ServiceWatch((_, service) {
        seen.add(service);
        onBuild?.call(service);
      }),
    );

    void mount(_Config? config, Component child) => root = owner.mountRoot(
      Host(_under(config, child), (state) => host = state),
    );

    void show(_Config? config, Component child) {
      host.show(_under(config, child));
      owner.flush();
    }

    test('is not provided while the input is absent, goes to the first '
        'update, and is disposed at once when that returns another', () {
      final liveInBuild = <bool>[];
      final link = proxy(
        (config, _) => _Service(config.name),
        onBuild: (_) => liveInBuild.add(created.single.live),
      );
      mount(null, link);
      expect(created, hasLength(1));
      expect(previous, isEmpty);
      expect(seen, [null]);

      show(const _Config('a'), link);
      expect(previous, [same(created.single)]);
      expect(seen, [null, _Service('a')]);
      expect(liveInBuild, [true, false]);
      expect(created.single.disposals, 1);
    });

    test('is made again after a held value was lost with the input', () {
      final link = proxy((_, last) => last);
      mount(const _Config('a'), link);
      final first = created.single;
      expect(seen, [same(first)]);

      show(null, link);
      expect(created, hasLength(1));
      expect(first.disposals, 1);

      show(const _Config('b'), link);
      expect(created, hasLength(2));
      expect(previous, [same(first), same(created.last)]);
      expect(seen, [same(first), null, same(created.last)]);
      expect(first.disposals, 1);
      expect(created.last.disposals, 0);
    });

    test('is made again by the create of the configuration the proxy has '
        'then', () {
      ProxyProvider<_Config, _Service?> link(String name) =>
          proxy((_, last) => last, create: (_) => _Service(name));
      mount(const _Config('a'), link('mount'));
      show(null, link('lost'));
      final current = link('current');
      show(null, current);
      show(const _Config('b'), current);
      expect(previous, [_Service('mount'), _Service('current')]);
      expect(seen.last, _Service('current'));
    });

    test('of a ProxyProvider0 goes to the first update, is disposed at once '
        'when that returns another, and is made only once', () {
      final liveInBuild = <bool>[];
      final link = ProxyProvider0<_Service?>(
        create: make,
        update: (context, last) {
          previous.add(last);
          final config = context.watch<_Config>();
          return config.enabled ? _Service(config.name) : null;
        },
        dispose: (service) => service!.dispose(),
        child: _ServiceWatch((_, service) {
          seen.add(service);
          liveInBuild.add(created.single.live);
        }),
      );
      mount(const _Config('a'), link);
      expect(previous, [same(created.single)]);
      expect(liveInBuild, [false]);

      show(const _Config('off', enabled: false), link);
      show(const _Config('b'), link);
      expect(created, hasLength(1));
      expect(previous, [same(created.single), _Service('a'), null]);
      expect(seen, [_Service('a'), null, _Service('b')]);
      expect(created.single.disposals, 1);
    });

    // Shows [config] in a flush in which the driver throws once: at the first
    // announcement made while [when] holds.
    // The proxy holds that error. Returns its element.
    Element showWithFailingDriver(
      _Config? config,
      Component child, {
      required bool Function() when,
    }) {
      var throws = true;
      owner.onNeedsFlush = () {
        if (!throws || !when()) return;
        throws = false;
        throw const _Boom();
      };
      host.show(_under(config, child));
      return _flushHolding<_Service?>(owner, root, isA<_Boom>());
    }

    test('is made again also when telling of the loss threw', () {
      late State<_ServiceWatch> watcher;
      final link = ProxyProvider<_Config, _Service?>(
        create: make,
        update: (_, _, last) {
          previous.add(last);
          return last;
        },
        dispose: (service) => service!.dispose(),
        child: _ServiceWatch((state, service) {
          watcher = state;
          seen.add(service);
        }),
      );
      mount(const _Config('a'), link);

      // The value is gone by the time its watcher is marked.
      showWithFailingDriver(
        null,
        link,
        when: () => watcher.context.read<_Service?>() == null,
      );
      show(const _Config('b'), link);
      expect(created, hasLength(2));
      expect(previous, [same(created.first), same(created.last)]);
      expect(seen.last, same(created.last));
      expect([for (final service in created) service.disposals], [1, 0]);
    });

    test('is disposed also when telling of the value that replaced it '
        'threw', () {
      final link = proxy((config, _) => _Service(config.name));
      mount(null, link);

      final element = showWithFailingDriver(
        const _Config('a'),
        link,
        when: () => previous.isNotEmpty,
      );
      expect(created.single.disposals, 1);

      element.markNeedsRebuild();
      owner.flush();
      expect(seen.last, _Service('a'));
      expect(created.single.disposals, 1);
    });

    test('comes from a create that cannot watch at mount', () {
      final link = proxy(
        (_, last) => last,
        create: (context) => _Service(context.watch<_Config?>()!.name),
      );
      mount(const _Config('a'), link);
      // A hook of the proxy threw, so the provider above it holds the error.
      expect(owner.takeErrors().single.exception, isA<AssertionError>());
      expect(
        elementsWhere(root, (e) => e is InheritedProviderElement<_Service?>),
        isEmpty,
      );
      expect(previous, isEmpty);
    });

    test('comes from a create that cannot watch when it runs again, and that '
        'is owed until it returns', () {
      var watches = false;
      final link = proxy(
        (_, last) => last,
        create: (context) {
          if (watches) context.watch<_Config?>();
          return make(context);
        },
      );
      mount(const _Config('a'), link);
      show(null, link);

      watches = true;
      host.show(_under(const _Config('b'), link));
      _flushHolding<_Service?>(owner, root, isA<AssertionError>());
      expect(created, hasLength(1));
      expect(previous, hasLength(1));

      watches = false;
      show(const _Config('c'), link);
      expect(created, hasLength(2));
      expect(previous.last, same(created.last));
      expect(seen.last, same(created.last));
    });

    test('is not made again when update had returned null', () {
      final link = proxy((_, _) => null);
      mount(const _Config('a'), link);
      show(null, link);
      show(const _Config('b'), link);
      expect(created, hasLength(1));
      expect(created.single.disposals, 1);
      expect(previous, [same(created.single), null]);
      expect(seen, [null]);
    });

    // Mounts, loses the input and finds it again with an update that throws.
    ProxyProvider<_Config, _Service?> failedSecondUpdate() {
      final link = proxy(
        (config, last) => config.enabled ? last : throw const _Boom(),
      );
      mount(const _Config('a'), link);
      show(null, link);
      host.show(_under(const _Config('b', enabled: false), link));
      _flushHolding<_Service?>(owner, root, isA<_Boom>());
      expect(created, hasLength(2));
      expect(previous.last, same(created.last));
      return link;
    }

    test('that an update which threw did not take is given to the retry', () {
      final link = failedSecondUpdate();
      show(const _Config('c'), link);
      expect(created, hasLength(2));
      expect(previous, hasLength(3));
      expect(previous.last, same(created.last));
      expect(seen.last, same(created.last));
      expect(created.last.disposals, 0);
    });

    test('that no update ever took is disposed once at unmount', () {
      failedSecondUpdate();
      expect(created.last.disposals, 0);
      owner.unmountRoot();
      expect([for (final service in created) service.disposals], [1, 1]);
      expect(created, hasLength(2));
    });
  });

  group('the dispose callback of a proxy', () {
    test('is never given null, and is the one of the mount', () {
      final log = <String>[];
      ProxyProvider<_Config, _Service?> proxy(String callback) =>
          ProxyProvider<_Config, _Service?>(
            update: (_, config, _) =>
                config.enabled ? _Service(config.name) : null,
            dispose: (service) => log.add('$callback: $service'),
            child: const _Leaf(),
          );
      late HostState host;
      final owner = _owner()
        ..mountRoot(
          Host(
            _under(const _Config('a'), proxy('first')),
            (state) => host = state,
          ),
        );

      host.show(_under(const _Config('off', enabled: false), proxy('second')));
      owner.flush();
      expect(log, ['first: a']);

      host.show(_under(const _Config('b'), proxy('third')));
      owner.flush();
      expect(log, ['first: a']);

      host.show(_under(const _Config('c'), proxy('fourth')));
      owner.flush();
      expect(log, ['first: a', 'first: b']);

      owner.unmountRoot();
      expect(log, ['first: a', 'first: b', 'first: c']);
    });
  });

  group('the ProxyProviderBuilder typedefs', () {
    test('type the update of each proxy', () {
      const ProxyProviderBuilder<_Source1, _Derived> update1 = _update1;
      const ProxyProviderBuilder2<_Source1, _Source2, _Derived> update2 =
          _update2;
      const ProxyProviderBuilder3<_Source1, _Source2, _Source3, _Derived>
      update3 = _update3;
      const ProxyProviderBuilder4<
        _Source1,
        _Source2,
        _Source3,
        _Source4,
        _Derived
      >
      update4 = _update4;
      const ProxyProviderBuilder5<
        _Source1,
        _Source2,
        _Source3,
        _Source4,
        _Source5,
        _Derived
      >
      update5 = _update5;
      const ProxyProviderBuilder6<
        _Source1,
        _Source2,
        _Source3,
        _Source4,
        _Source5,
        _Source6,
        _Derived
      >
      update6 = _update6;

      final links = <SingleChildComponent>[
        ProxyProvider(update: update1),
        ProxyProvider2(update: update2),
        ProxyProvider3(update: update3),
        ProxyProvider4(update: update4),
        ProxyProvider5(update: update5),
        ProxyProvider6(update: update6),
      ];
      for (final (index, link) in links.indexed) {
        final observations = <List<int>?>[];
        _owner().mountRoot(
          _Sources(
            onCreate: (_) {},
            child: Nest(children: [link], child: _DerivedWatch(observations)),
          ),
        );
        expect(observations, [
          [for (var i = 1; i <= index + 1; i++) i],
        ]);
      }
    });
  });
}
