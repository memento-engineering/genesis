// Compiles and runs the examples of README.md, and the sample of
// CHANGELOG.md that is part of one. The last group fails when an example there
// differs from the code here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:genesis_tree/data.dart'
    show Document, Field, JsonPainter, Node, Sequence;
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart' hide Node;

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

/// Keeps every error that its tree reports.
final class RecordingOwner extends BuildOwner {
  final List<TreeErrorDetails> reports = [];

  @override
  void reportError(TreeErrorDetails details) => reports.add(details);
}

/// Shows [root] once, takes it down, and returns every error it reported.
List<TreeErrorDetails> failuresOf(Component root) {
  final owner = RecordingOwner();
  TreeBinding(owner: owner)
    ..attachRoot(root)
    ..dispose();
  return owner.reports;
}

/// Shows an engine and a radio side by side.
final class Station extends StatelessComponent {
  const Station();

  @override
  Component build(BuildContext context) =>
      const Node('station', children: [Engine(), Radio()]);
}

/// Where the radio throws.
enum Fault { none, build, hook }

/// Logs when its state starts and stops.
final class Engine extends StatefulComponent {
  const Engine();

  @override
  State<Engine> createState() => _EngineState();
}

final class _EngineState extends State<Engine> {
  late List<String> _log;

  @override
  void didChangeDependencies() {
    _log = context.watch<List<String>>()..add('engine starts');
  }

  @override
  Component build(BuildContext context) => const Field('engine', 'on');

  @override
  void dispose() => _log.add('engine stops');
}

/// Throws where the [Fault] above it says.
final class Radio extends StatefulComponent {
  const Radio();

  @override
  State<Radio> createState() => _RadioState();
}

final class _RadioState extends State<Radio> {
  @override
  void initState() {
    if (context.read<Fault>() == Fault.hook) throw StateError('no signal');
  }

  @override
  Component build(BuildContext context) {
    if (context.watch<Fault>() == Fault.build) throw StateError('no signal');
    return const Field('radio', 'on');
  }
}

/// Builds to [child], and so holds what the hooks of [child] throw.
final class _Around extends StatelessComponent {
  const _Around(this.child);

  final Component child;

  @override
  Component build(BuildContext context) => child;
}

/// A step of a plan. Two steps with equal fields are equal.
typedef Step = ({String id, String status});

/// Shows the steps of a plan, and builds again only those that changed.
final class StepList extends StatelessComponent {
  const StepList(this.steps);

  final List<Step> steps;

  @override
  Component build(BuildContext context) => Sequence(
    'steps',
    children: [
      Each(
        steps,
        keyOf: (step) => step.id,
        builder: (step, key) => Node(
          'step',
          key: key,
          children: [Field('id', step.id), Field('status', step.status)],
        ),
      ),
    ],
  );
}

/// Shows one field for each alarm, and nothing while there is none.
final class Alarms extends StatelessComponent {
  const Alarms(this.names);

  final List<String> names;

  @override
  Component build(BuildContext context) =>
      Fragment(children: [for (final name in names) Field(name, 'on')]);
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

  test('RecordingOwner receives the error of a build that threw', () {
    final report = failuresOf(const Bomb()).single;
    expect(report.exception, isStateError);
    expect(report.context, startsWith('building Bomb#'));
  });

  group('Station', () {
    late List<String> log;
    late StringBuffer out;
    late RecordingOwner owner;
    late TreeBinding binding;
    late HostState host;
    late Component document;

    setUp(() {
      log = [];
      out = StringBuffer();
      owner = RecordingOwner();
      binding = TreeBinding(owner: owner);
    });
    tearDown(() => binding.dispose());

    Component beneath(Fault fault) =>
        Provider<Fault>.value(value: fault, child: document);

    void attach(Component station, Fault fault) {
      document = Document(painter: JsonPainter(out), child: station);
      binding.attachRoot(
        Provider<List<String>>.value(
          value: log,
          child: Host(beneath(fault), (state) => host = state),
        ),
      );
    }

    Map<String, Object?> errorNode() => {
      'error-1': {
        'message': 'Bad state: no signal',
        'context': owner.reports.single.context,
      },
    };

    test('loses only what the radio built when its build throws', () {
      attach(const Station(), Fault.none);
      expect(jsonDecode('$out'), {
        'station': {'engine': 'on', 'radio': 'on'},
      });
      out.clear();

      host.show(beneath(Fault.build));
      binding.pump();
      expect(jsonDecode('$out'), {
        'station': {'engine': 'on', ...errorNode()},
      });
      expect(log, ['engine starts']);
    });

    test('loses the engine too when a hook of the radio throws', () {
      attach(const Station(), Fault.hook);
      expect(jsonDecode('$out'), errorNode());
      expect(log, ['engine starts', 'engine stops']);
    });

    test('keeps the engine when a component around the radio holds the '
        'error of its hook', () {
      attach(
        const Node('station', children: [Engine(), _Around(Radio())]),
        Fault.hook,
      );
      expect(jsonDecode('$out'), {
        'station': {'engine': 'on', ...errorNode()},
      });
      expect(log, ['engine starts']);
    });
  });

  group('Alarms', () {
    test(
      'shows a field for each alarm beside the engine, and none without',
      () {
        final out = StringBuffer();
        final painter = JsonPainter(out);
        final owner = RecordingOwner();
        final binding = TreeBinding(owner: owner);
        addTearDown(binding.dispose);
        Component beneath(List<String> names) => Document(
          painter: painter,
          child: Node(
            'station',
            children: [const Field('engine', 'on'), Alarms(names)],
          ),
        );
        late HostState host;
        binding.attachRoot(Host(beneath(const []), (state) => host = state));
        expect(jsonDecode('$out'), {
          'station': {'engine': 'on'},
        });
        out.clear();

        host.show(beneath(const ['heat', 'smoke']));
        binding.pump();
        expect(jsonDecode('$out'), {
          'station': {'engine': 'on', 'heat': 'on', 'smoke': 'on'},
        });
        expect(owner.reports, isEmpty);
      },
    );
  });

  group('StepList', () {
    test('shows the steps in order, and then the one that changed', () {
      final out = StringBuffer();
      final painter = JsonPainter(out);
      final owner = RecordingOwner();
      final binding = TreeBinding(owner: owner);
      addTearDown(binding.dispose);
      Component beneath(List<Step> steps) => Document(
        painter: painter,
        child: Node('plan', children: [StepList(steps)]),
      );
      late HostState host;
      binding.attachRoot(
        Host(
          beneath([
            (id: 'fetch', status: 'done'),
            (id: 'build', status: 'running'),
          ]),
          (state) => host = state,
        ),
      );
      expect(jsonDecode('$out'), {
        'plan': {
          'steps': [
            {'id': 'fetch', 'status': 'done'},
            {'id': 'build', 'status': 'running'},
          ],
        },
      });
      out.clear();

      host.show(
        beneath([(id: 'fetch', status: 'done'), (id: 'build', status: 'done')]),
      );
      binding.pump();
      expect(jsonDecode('$out'), {
        'plan': {
          'steps': [
            {'id': 'fetch', 'status': 'done'},
            {'id': 'build', 'status': 'done'},
          ],
        },
      });
      expect(owner.reports, isEmpty);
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
      ('class RecordingOwner', '}\n\n', '\n\n/// Shows an engine'),
      ('class Station', '}\n\n', '\n\n/// Where the radio throws'),
      ('class StepList', '}\n\n', '\n\n/// Shows one field for each alarm'),
      ('class Alarms', '}\n\n', '\n\nComponent _stack()'),
    ]) {
      test('README.md, in the example with $text', () {
        final example = _example('README.md', text);
        expect(source, contains('$before$example$after'));
      });
    }

    test('README.md, which has one section on errors', () {
      final onErrors = RegExp('throw|error|fail', caseSensitive: false);
      final headings = File('README.md').readAsLinesSync().where(
        (line) => line.startsWith('#') && onErrors.hasMatch(line),
      );
      expect(headings, ['## When a build throws']);
    });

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
