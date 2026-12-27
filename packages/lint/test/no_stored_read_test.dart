// ignore_for_file: non_constant_identifier_names

import 'package:genesis_lint/src/rules/no_stored_read.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/tree_rule_test.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(NoStoredReadRuleTest);
  });
}

const _preamble = r'''
import 'package:genesis_tree/genesis_tree.dart';

class Service {}

class Holder {
  Service? service;
}

class Host extends StatefulComponent {
  @override
  State<Host> createState() => HostState();
}
''';

const _notifierPreamble = r'''
import 'package:genesis_tree/genesis_tree.dart';

class Service {}
''';

const _storedInInitState =
    _preamble +
    r'''
class HostState extends State<Host> {
  late Service _service;

  Service get service => _service;

  @override
  void initState() {
    _service = context.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''';

@reflectiveTest
final class NoStoredReadRuleTest extends TreeRuleTest {
  @override
  void setUp() {
    rule = NoStoredReadRule();
    super.setUp();
  }

  /// Asserts that [source] draws one diagnostic, on the [name] of its only
  /// provider read, whose message names [target].
  Future<void> _assertStored(
    String source,
    String target, {
    String name = 'read',
  }) => assertDiagnostics(source, [
    lint(
      source.indexOf('$name<'),
      name.length,
      messageContainsAll: ["'$target'"],
    ),
  ]);

  Future<void> test_field_in_init_state() async {
    await assertDiagnostics(_storedInInitState, [
      lint(
        _storedInInitState.indexOf('read<Service>'),
        'read'.length,
        messageContainsAll: ["A value from read is stored in '_service'."],
        correctionContains:
            'Take a handle that is kept with watch in didChangeDependencies, '
            'or in the update of a notifier, so that it is replaced when its '
            'provider changes.',
      ),
    ]);
  }

  Future<void> test_field_in_state_build() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  late Service _service;

  Service get service => _service;

  @override
  Component build(BuildContext context) {
    _service = context.read<Service>();
    return component;
  }
}
''',
      '_service',
    );
  }

  Future<void> test_late_final_field_initializer() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  late final Service _service = context.read<Service>();

  Service get service => _service;

  @override
  Component build(BuildContext context) => component;
}
''',
      '_service',
    );
  }

  Future<void> test_top_level_variable_assignment() async {
    await _assertStored(
      _preamble +
          r'''
Service? current;

void remember(BuildContext context) {
  current = context.read<Service>();
}

class HostState extends State<Host> {
  @override
  Component build(BuildContext context) => component;
}
''',
      'current',
    );
  }

  Future<void> test_static_field_assignment() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  static Service? shared;

  @override
  void initState() {
    shared = context.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      'shared',
    );
  }

  Future<void> test_property_of_a_field() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  final holder = Holder();

  @override
  void initState() {
    holder.service = context.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      'holder.service',
    );
  }

  Future<void> test_index_of_a_map_field() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  final _services = <String, Service>{};

  @override
  void initState() {
    _services['a'] = context.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      "_services['a']",
    );
  }

  Future<void> test_null_assertion_over_parentheses() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  late Service _service;

  Service get service => _service;

  @override
  void initState() {
    _service = (context.read<Service?>())!;
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      '_service',
    );
  }

  Future<void> test_cast() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  late Service _service;

  Service get service => _service;

  @override
  void initState() {
    _service = context.read<Object>() as Service;
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      '_service',
    );
  }

  Future<void> test_top_level_variable_initializer() async {
    await _assertStored(
      _preamble +
          r'''
BuildContext get root => throw 0;

final current = root.read<Service>();

class HostState extends State<Host> {
  @override
  Component build(BuildContext context) => component;
}
''',
      'current',
    );
  }

  Future<void> test_constructor_field_initializer() async {
    await _assertStored(
      _preamble +
          r'''
class Client {
  Client(BuildContext context) : service = context.read<Service>();

  final Service service;
}

class HostState extends State<Host> {
  @override
  Component build(BuildContext context) => component;
}
''',
      'service',
    );
  }

  Future<void> test_property_of_a_local_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
void use(Holder holder) {}

class HostState extends State<Host> {
  @override
  void initState() {
    final holder = Holder();
    holder.service = context.read<Service>();
    use(holder);
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_watch_in_did_change_dependencies_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class HostState extends State<Host> {
  late Service _service;

  Service get service => _service;

  @override
  void didChangeDependencies() {
    _service = context.watch<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_local_variable_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
void run(Service service) {}

class HostState extends State<Host> {
  @override
  void initState() {
    final service = context.read<Service>();
    run(service);
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_argument_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
void run(Service service) {}

class HostState extends State<Host> {
  @override
  void initState() {
    run(context.read<Service>());
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_parameter_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
Service resolve(BuildContext context, Service? service) {
  service = context.read<Service>();
  return service;
}

class HostState extends State<Host> {
  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_null_aware_assignment_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class HostState extends State<Host> {
  Service? _service;

  Service? get service => _service;

  @override
  void initState() {
    _service ??= context.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_read_of_an_unrelated_class_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Cache {
  T read<T>() => throw 0;
}

class HostState extends State<Host> {
  final cache = Cache();
  Service? service;

  @override
  void initState() {
    service = cache.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_locator_read_in_a_field() async {
    await _assertStored(
      _notifierPreamble +
          r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  Service? service;

  @override
  void initState() {
    service = read<Service>();
  }
}
''',
      'service',
    );
  }

  Future<void> test_locator_read_in_a_late_variable() async {
    await _assertStored(
      _notifierPreamble +
          r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  late final Service _service = read<Service>();

  Service get service => _service;
}
''',
      '_service',
    );
  }

  Future<void> test_locator_read_on_a_receiver() async {
    await _assertStored(
      _notifierPreamble +
          r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);
}

class Snapshot {
  Service? service;

  void capture(Counter notifier) {
    service = notifier.read<Service>();
  }
}
''',
      'service',
    );
  }

  Future<void> test_locator_read_through_wrappers() async {
    const source =
        _notifierPreamble +
        r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  Service? asserted;
  Service? converted;

  @override
  void initState() {
    asserted = (read<Service?>())!;
    converted = this.read<Object>() as Service;
  }
}
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('read<Service?>'),
        'read'.length,
        messageContainsAll: ["'asserted'"],
      ),
      lint(
        source.indexOf('read<Object>'),
        'read'.length,
        messageContainsAll: ["'converted'"],
      ),
    ]);
  }

  Future<void> test_locator_read_correction_names_update() async {
    const source =
        _notifierPreamble +
        r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  Service? service;

  @override
  void initState() {
    service = read<Service>();
  }
}
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('read<Service>'),
        'read'.length,
        correctionContains: 'or in the update of a notifier',
      ),
    ]);
  }

  Future<void> test_locator_read_used_at_once_is_silent() async {
    await assertNoDiagnostics(
      _notifierPreamble +
          r'''
void run(Service service) {}

class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  void increment() {
    run(read<Service>());
    final service = read<Service>();
    run(service);
  }
}
''',
    );
  }

  Future<void> test_locator_read_in_a_null_aware_assignment_is_silent() async {
    await assertNoDiagnostics(
      _notifierPreamble +
          r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  Service? service;

  @override
  void initState() {
    service ??= read<Service>();
  }
}
''',
    );
  }

  Future<void> test_locator_watch_in_update_is_silent() async {
    await assertNoDiagnostics(
      _notifierPreamble +
          r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);

  Service? service;

  @override
  void update(Locator watch) {
    service = watch<Service>();
  }
}
''',
    );
  }

  Future<void> test_provider_of_in_a_field() async {
    await _assertStored(
      _preamble +
          r'''
class HostState extends State<Host> {
  Service? service;

  @override
  void initState() {
    service = Provider.of<Service>(context, listen: false);
  }

  @override
  Component build(BuildContext context) => component;
}
''',
      'service',
      name: 'of',
    );
  }

  Future<void> test_provider_of_through_wrappers() async {
    const source =
        _preamble +
        r'''
class HostState extends State<Host> {
  Service? asserted;
  Service? converted;

  @override
  void initState() {
    asserted = (Provider.of<Service?>(context, listen: false))!;
    converted = Provider.of<Object>(context, listen: false) as Service;
  }

  @override
  Component build(BuildContext context) => component;
}
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('of<Service?>'),
        'of'.length,
        messageContainsAll: ["'asserted'"],
      ),
      lint(
        source.indexOf('of<Object>'),
        'of'.length,
        messageContainsAll: ["'converted'"],
      ),
    ]);
  }

  Future<void> test_provider_of_that_listens_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class HostState extends State<Host> {
  bool listens = false;
  Service? omitted;
  Service? listening;
  Service? unknown;

  @override
  void didChangeDependencies() {
    omitted = Provider.of<Service>(context);
    listening = Provider.of<Service>(context, listen: true);
    unknown = Provider.of<Service>(context, listen: listens);
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_lookalike_reads_are_silent() async {
    await assertNoDiagnostics(r'''
import 'package:genesis_tree/genesis_tree.dart';
import 'package:lookalike/lookalike.dart' as other;

class Service {}

class Located with other.LocatorMixin {
  Service? own;

  void capture() {
    own = read<Service>();
  }
}

class Snapshot {
  Service? method;
  Service? locator;
  Service? getter;
  Service? lookup;

  void capture(
    BuildContext context,
    other.Reader reader,
    Located located,
    other.Cache cache,
  ) {
    method = reader.read<Service>();
    locator = located.read<Service>();
    getter = cache.read<Service>();
    lookup = other.Provider.of<Service>(context, listen: false);
  }
}
''');
  }

  Future<void> test_read_of_an_unrelated_extension_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Cache {}

extension CacheReader on Cache {
  T read<T>() => throw 0;
}

class HostState extends State<Host> {
  final cache = Cache();
  Service? service;

  @override
  void initState() {
    service = cache.read<Service>();
  }

  @override
  Component build(BuildContext context) => component;
}
''',
    );
  }

  Future<void> test_test_directory_is_silent() async {
    final path = '$testPackageRootPath/test/stored_test.dart';
    newFile(path, _storedInInitState);

    await assertDiagnosticsInFile(path, []);
  }
}
