// Compiles and runs the examples of README.md. The declarations between the
// fakes and main stand in the README word for word, and the last group fails
// when they differ.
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

/// A fake client that answers when a test says so.
final class Client {
  final Completer<Forecast> _answer = Completer<Forecast>();

  Future<Forecast> fetch() => _answer.future;

  void answer(String text) => _answer.complete(Forecast(text));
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

BuildOwner _owner() {
  final owner = BuildOwner();
  addTearDown(owner.dispose);
  return owner;
}

/// The fenced Dart example of the README that contains [declaration].
String _readmeExample(String declaration) => File('README.md')
    .readAsStringSync()
    .split('```')
    .where((it) => it.startsWith('dart') && it.contains(declaration))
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

    test('opens a new connection when its timer fires', () async {
      final seen = <Connection>[];
      late void Function(Timer timer) tick;
      late Timer hourly;
      final owner = _owner();
      runZoned(
        () => owner.mountRoot(
          Provider<Address>.value(
            value: const Address('a'),
            child: ConnectionProvider(child: _Seen<Connection>(seen)),
          ),
        ),
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            tick = callback;
            return hourly = parent.createPeriodicTimer(zone, period, callback);
          },
        ),
      );

      tick(hourly);
      expect(seen, hasLength(1));
      await pumpEventQueue();
      owner.flush();
      expect(seen, hasLength(2));
      expect(seen.first.closed, isTrue);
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

  group('README.md', () {
    final source = File('test/readme_examples_test.dart').readAsStringSync();

    // Each with what follows it here, so that an example cut short fails too.
    for (final (declaration, next) in [
      ('class ConnectionProvider', '/// Holds the forecast'),
      ('class Weather', '/// Records what'),
    ]) {
      test('shows $declaration as it is compiled here', () {
        final example = _readmeExample(declaration);
        expect(source, contains('}\n\n$example\n\n$next'));
      });
    }
  });
}
