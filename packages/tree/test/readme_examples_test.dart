// Compiles and runs the provider examples of README.md, and the sample of
// CHANGELOG.md that is part of one. The last group fails when an example there
// differs from the code here.
import 'dart:async';
import 'dart:io';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';

final class Address {
  const Address(this.host);

  final String host;
}

/// A fake connection that knows whether it was closed.
final class Connection {
  Connection(this.address);

  final Address address;
  bool closed = false;

  void close() => closed = true;
}

final class Forecast {
  const Forecast(this.text);

  final String text;
}

final class Settings {
  Settings({this.name = 'default', this.enabled = true});

  final String name;
  final bool enabled;
}

/// A fake client that answers when a test says so, and knows whether it was
/// closed.
final class Client {
  Client([this.settings]);

  final Settings? settings;
  final Completer<Forecast> _answer = Completer<Forecast>();
  bool closed = false;

  Future<Forecast> fetch() => _answer.future;

  void answer(String text) => _answer.complete(Forecast(text));

  void close() => closed = true;
}

/// A fake service that knows whether it was disposed.
final class SomeService {
  bool disposed = false;

  void dispose() => disposed = true;
}

final class User {
  const User(this.name);

  final String name;
}

class Counter extends StateNotifier<int> {
  Counter() : super(0);

  void increment() => state++;
}

/// Hands on what is provided to it, for a test to read.
final class App extends StatelessComponent {
  const App();

  @override
  Component build(BuildContext context) => _Shown(
    client: context.watch<Client?>(),
    counter: context.watch<Counter?>(),
    count: context.watch<int?>(),
    service: context.watch<SomeService?>(),
  );
}

/// What an [App] was provided with when it was last built.
final class _Shown extends Leaf {
  const _Shown({this.client, this.counter, this.count, this.service})
    : super('shown');

  final Client? client;
  final Counter? counter;
  final int? count;
  final SomeService? service;
}

final class Title extends StatelessComponent {
  const Title(this.text, this.child);

  final String text;
  final Component? child;

  @override
  Component build(BuildContext context) => Node(text, children: [?child]);
}

final class Body extends StatelessComponent {
  const Body();

  @override
  Component build(BuildContext context) => const Leaf('body');
}

/// Provides a [Connection] to the [Address] above it. Opens a new one when the
/// address changes, and every hour.
final class ConnectionProvider extends InheritedProvider<Connection> {
  const ConnectionProvider({super.child, super.key});

  @override
  InheritedProviderState<Connection, ConnectionProvider> createState() =>
      _ConnectionProviderState();
}

final class _ConnectionProviderState
    extends InheritedProviderState<Connection, ConnectionProvider> {
  late final Timer _hourly;
  late Address _address;

  @override
  void initState() {
    _hourly = Timer.periodic(
      const Duration(hours: 1),
      (_) => setValue(Connection(_address)),
    );
  }

  @override
  void didChangeDependencies() {
    _address = context.watch<Address>();
    setValue(Connection(_address));
  }

  @override
  void disposeValue(Connection value) => value.close();

  @override
  void dispose() => _hourly.cancel();
}

/// Holds the forecast of the [Client] above it, and null until it is loaded.
class Weather extends StateNotifier<Forecast?> with LocatorMixin {
  Weather() : super(null);

  var _pass = 0;

  @override
  void update(Locator watch) {
    final pass = ++_pass;
    final client = watch<Client>();
    unawaited(_load(client, pass));
  }

  Future<void> _load(Client client, int pass) async {
    final result = await client.fetch();
    if (pass != _pass || !mounted) return;
    state = result;
  }
}

/// Records what each of its builds reads.
final class _Seen<T> extends StatelessComponent {
  const _Seen(this.values);

  final List<T> values;

  @override
  Component build(BuildContext context) {
    values.add(context.watch<T>());
    return const Leaf('seen');
  }
}

Component _stack() => MultiProvider(
  providers: [
    Provider<Settings>(create: (context) => Settings()),
    ProxyProvider<Settings, Client>(
      update: (context, settings, previous) => Client(settings),
      dispose: (client) => client.close(),
    ),
    StateNotifierProvider<Counter, int>(create: (context) => Counter()),
  ],
  child: const App(),
);

Component _optionalService() => ProxyProvider0<SomeService?>(
  update: (context, previous) =>
      context.watch<Settings>().enabled ? previous ?? SomeService() : null,
  dispose: (service) => service?.dispose(),
  child: const App(),
);

final class _UserName extends StatelessComponent {
  const _UserName();

  @override
  Component build(BuildContext context) {
    final name = context.select<User, String>((user) => user.name);
    return Leaf(name);
  }
}

Component _consumer() => Provider<Settings>(
  create: (context) => Settings(),
  child: Consumer<Settings>(
    builder: (context, settings, child) => Title(settings.name, child),
    child: const Body(),
  ),
);

/// The only component of type [C] in the subtree at [root].
C _only<C extends Component>(Element root) =>
    elementsWhere(root, (it) => it.component is C).single.component as C;

BuildOwner _owner() {
  final owner = BuildOwner();
  addTearDown(owner.dispose);
  return owner;
}

/// The only fenced Dart example of [file] that contains [text].
String _example(String file, String text) => File(file)
    .readAsStringSync()
    .split('```')
    .where((it) => it.startsWith('dart') && it.contains(text))
    .single
    .substring('dart'.length)
    .trim();

void main() {
  group('ConnectionProvider', () {
    test('opens a connection for each address and closes the old one', () {
      final seen = <Connection>[];
      final provider = ConnectionProvider(child: _Seen<Connection>(seen));
      Component beneath(Address address) =>
          Provider<Address>.value(value: address, child: provider);
      late HostState host;
      final owner = _owner();
      owner.mountRoot(
        Host(beneath(const Address('a')), (state) => host = state),
      );
      expect(seen.single.address.host, 'a');

      host.show(beneath(const Address('b')));
      owner.flush();
      expect(seen, hasLength(2));
      expect(seen.first.closed, isTrue);
      expect(seen.last.address.host, 'b');
      expect(seen.last.closed, isFalse);

      owner.unmountRoot();
      expect(seen.last.closed, isTrue);
    });

    test('opens a connection to the current address every hour', () async {
      final seen = <Connection>[];
      final provider = ConnectionProvider(child: _Seen<Connection>(seen));
      Component beneath(Address address) =>
          Provider<Address>.value(value: address, child: provider);
      late HostState host;
      late Duration interval;
      late void Function(Timer timer) tick;
      late Timer hourly;
      final owner = _owner();
      runZoned(
        () => owner.mountRoot(
          Host(beneath(const Address('a')), (state) => host = state),
        ),
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            interval = period;
            tick = callback;
            return hourly = parent.createPeriodicTimer(zone, period, callback);
          },
        ),
      );
      expect(interval, const Duration(hours: 1));

      host.show(beneath(const Address('b')));
      owner.flush();
      expect(seen, hasLength(2));

      tick(hourly);
      expect(seen, hasLength(2));
      await pumpEventQueue();
      owner.flush();
      expect(seen, hasLength(3));
      expect(seen[1].closed, isTrue);
      expect(seen.last.address.host, 'b');
      expect(seen.last.closed, isFalse);

      owner.unmountRoot();
      expect(seen.last.closed, isTrue);
      expect(hourly.isActive, isFalse);
    });
  });

  group('Weather', () {
    test('drops the late answer of an earlier pass', () async {
      final first = Client();
      final second = Client();
      final seen = <Forecast?>[];
      final provider = StateNotifierProvider<Weather, Forecast?>(
        create: (context) => Weather(),
        child: _Seen<Forecast?>(seen),
      );
      Component beneath(Client client) =>
          Provider<Client>.value(value: client, child: provider);
      late HostState host;
      final owner = _owner();
      owner.mountRoot(Host(beneath(first), (state) => host = state));
      host.show(beneath(second));
      owner.flush();

      first.answer('old');
      await pumpEventQueue();
      owner.flush();
      expect(seen, everyElement(isNull));

      second.answer('new');
      await pumpEventQueue();
      owner.flush();
      expect(seen.last?.text, 'new');
    });

    test('ignores an answer that arrives after it was disposed', () async {
      final client = Client();
      final seen = <Forecast?>[];
      final owner = _owner();
      owner.mountRoot(
        Provider<Client>.value(
          value: client,
          child: StateNotifierProvider<Weather, Forecast?>(
            create: (context) => Weather(),
            child: _Seen<Forecast?>(seen),
          ),
        ),
      );
      owner.unmountRoot();

      client.answer('late');
      await pumpEventQueue();
      expect(seen, [null]);
    });
  });

  group('The short example of', () {
    test('MultiProvider provides each value to what is after it', () async {
      final owner = _owner();
      final root = owner.mountRoot(_stack());
      final client = _only<_Shown>(root).client!;
      expect(client.settings?.name, 'default');
      expect(_only<_Shown>(root).count, 0);

      _only<_Shown>(root).counter!.increment();
      await pumpEventQueue();
      owner.flush();
      expect(_only<_Shown>(root).count, 1);
      expect(client.closed, isFalse);

      owner.unmountRoot();
      expect(client.closed, isTrue);
    });

    test('ProxyProvider0 lets a service come and go', () {
      final provider = _optionalService();
      Component beneath({required bool enabled}) => Provider<Settings>.value(
        value: Settings(enabled: enabled),
        child: provider,
      );
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(
        Host(beneath(enabled: true), (state) => host = state),
      );
      final service = _only<_Shown>(root).service!;
      expect(service.disposed, isFalse);

      host.show(beneath(enabled: false));
      owner.flush();
      expect(_only<_Shown>(root).service, isNull);
      expect(service.disposed, isTrue);

      host.show(beneath(enabled: true));
      owner.flush();
      expect(_only<_Shown>(root).service?.disposed, isFalse);
    });

    test('select follows the selected part', () {
      Component beneath(String name) =>
          Provider<User>.value(value: User(name), child: const _UserName());
      late HostState host;
      final owner = _owner();
      final root = owner.mountRoot(Host(beneath('a'), (state) => host = state));
      expect(_only<Leaf>(root).tag, 'a');

      host.show(beneath('b'));
      owner.flush();
      expect(_only<Leaf>(root).tag, 'b');
    });

    test('Consumer hands the value and its child to the builder', () {
      final root = _owner().mountRoot(_consumer());
      expect(_only<Title>(root).text, 'default');
      expect(_only<Title>(root).child, isA<Body>());
      expect(_only<Leaf>(root).tag, 'body');
    });
  });

  group('The code here is what is shown in', () {
    final source = File('test/readme_examples_test.dart').readAsStringSync();

    // Each with what stands around it here, so that an example cut short fails
    // too.
    for (final (text, before, after) in [
      ('class ConnectionProvider', '}\n\n', '\n\n/// Holds the forecast'),
      ('class Weather', '}\n\n', '\n\n/// Records what'),
      ('MultiProvider(', '_stack() => ', ';\n'),
      ('ProxyProvider0<', '_optionalService() => ', ';\n'),
      ('context.select<', '{\n    ', '\n    return Leaf(name);'),
      ('Consumer<', '_consumer() => ', ';\n'),
    ]) {
      test('README.md, in the example with $text', () {
        final example = _example('README.md', text);
        expect(source, contains('$before$example$after'));
      });
    }

    // The sample belongs to the release it migrates to. When a later release
    // changes the API it shows, remove this test and leave the CHANGELOG as it
    // is.
    test('CHANGELOG.md, in the sample of a pass counter', () {
      final example = _example('CHANGELOG.md', 'var _pass');
      expect(
        source,
        contains('super(null);\n\n  $example\n}\n\n/// Records what'),
      );
    });
  });
}
