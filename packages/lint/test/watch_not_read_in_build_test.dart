// ignore_for_file: non_constant_identifier_names

import 'package:genesis_lint/src/rules/watch_not_read_in_build.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/tree_rule_test.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(WatchNotReadInBuildRuleTest);
  });
}

const _preamble = r'''
import 'package:genesis_tree/genesis_tree.dart';

class Config {}

class Leaf extends StatelessComponent {
  const Leaf(this.config);

  final Config? config;

  @override
  Component build(BuildContext context) => this;
}
''';

@reflectiveTest
final class WatchNotReadInBuildRuleTest extends TreeRuleTest {
  @override
  void setUp() {
    rule = WatchNotReadInBuildRule();
    super.setUp();
  }

  Future<void> test_snapshot_lookup_in_stateless_build() async {
    const source =
        _preamble +
        r'''
class Reader extends StatelessComponent {
  @override
  Component build(BuildContext context) =>
      Leaf(context.getInheritedValueOfExactType<Config>());
}
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('getInheritedValueOfExactType<Config>'),
        'getInheritedValueOfExactType'.length,
      ),
    ]);
  }

  Future<void> test_provider_read_in_state_build() async {
    const source =
        _preamble +
        r'''
class Reader extends StatefulComponent {
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  @override
  Component build(BuildContext context) => Leaf(context.read<Config>());
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('read<Config>'), 'read'.length),
    ]);
  }

  Future<void> test_stored_provider_read_in_state_build() async {
    const source =
        _preamble +
        r'''
class Reader extends StatefulComponent {
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  late Config _config;

  @override
  Component build(BuildContext context) {
    _config = context.read<Config>();
    return Leaf(_config);
  }
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('read<Config>'), 'read'.length),
    ]);
  }

  Future<void> test_snapshot_lookup_in_hook_build() async {
    const source =
        _preamble +
        r'''
class Reader extends HookComponent {
  @override
  Component build(HookBuildContext context) =>
      Leaf(context.getInheritedValueOfExactType<Config>());
}
''';
    await assertDiagnostics(source, [
      lint(
        source.indexOf('getInheritedValueOfExactType<Config>'),
        'getInheritedValueOfExactType'.length,
      ),
    ]);
  }

  Future<void> test_snapshot_read_in_a_synchronous_callback() async {
    const source =
        _preamble +
        r'''
class Reader extends StatelessComponent {
  const Reader(this.names);

  final List<String> names;

  @override
  Component build(BuildContext context) {
    final configs = names.map((_) => context.read<Config>()).toList();
    return Leaf(configs.first);
  }
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('read<Config>'), 'read'.length),
    ]);
  }

  Future<void> test_depending_reads_are_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Reader extends StatelessComponent {
  @override
  Component build(BuildContext context) {
    final watched = context.watch<Config?>();
    return Leaf(
      watched ?? context.dependOnInheritedValueOfExactType<Config>(),
    );
  }
}
''',
    );
  }

  Future<void> test_snapshot_reads_outside_build_are_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Button extends Component {
  const Button(this.onPressed);

  final void Function() onPressed;
}

class Reader extends StatefulComponent {
  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader> {
  Config? initial;

  @override
  void initState() {
    initial = context.getInheritedValueOfExactType<Config>();
  }

  @override
  Component build(BuildContext context) =>
      Button(() => context.read<Config>());
}
''',
    );
  }

  Future<void> test_provider_of_in_build() async {
    const source =
        _preamble +
        r'''
class Reader extends StatelessComponent {
  @override
  Component build(BuildContext context) =>
      Leaf(Provider.of<Config>(context, listen: false));
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('of<Config>'), 'of'.length),
    ]);
  }

  Future<void> test_provider_of_that_listens_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Reader extends StatelessComponent {
  const Reader(this.listens);

  final bool listens;

  @override
  Component build(BuildContext context) {
    final omitted = Provider.of<Config?>(context);
    final listening = Provider.of<Config?>(context, listen: true);
    final unknown = Provider.of<Config?>(context, listen: listens);
    return Leaf(omitted ?? listening ?? unknown);
  }
}
''',
    );
  }

  Future<void> test_locator_read_in_build() async {
    const source =
        _preamble +
        r'''
class Counter extends StateNotifier<int> with LocatorMixin {
  Counter() : super(0);
}

class Reader extends StatelessComponent {
  const Reader(this.notifier);

  final Counter notifier;

  @override
  Component build(BuildContext context) => Leaf(notifier.read<Config>());
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('read<Config>'), 'read'.length),
    ]);
  }

  Future<void> test_provider_state_read_in_build_with_child() async {
    const source =
        _preamble +
        r'''
class ConfigProvider extends InheritedProvider<Config> {
  @override
  ConfigProviderState createState() => ConfigProviderState();
}

class ConfigProviderState
    extends InheritedProviderState<Config, ConfigProvider> {
  @override
  Component buildWithChild(BuildContext context, Component child) =>
      Leaf(context.read<Config>());
}
''';
    await assertDiagnostics(source, [
      lint(source.indexOf('read<Config>'), 'read'.length),
    ]);
  }

  Future<void> test_provider_state_read_in_init_state_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
void use(Config config) {}

class ConfigProvider extends InheritedProvider<Config> {
  @override
  ConfigProviderState createState() => ConfigProviderState();
}

class ConfigProviderState
    extends InheritedProviderState<Config, ConfigProvider> {
  @override
  void initState() {
    use(context.read<Config>());
  }
}
''',
    );
  }

  Future<void> test_lookalike_reads_are_silent() async {
    await assertNoDiagnostics(r'''
import 'package:genesis_tree/genesis_tree.dart';
import 'package:lookalike/lookalike.dart' as other;

class Config {}

class Leaf extends Component {
  const Leaf(this.configs);

  final List<Config> configs;
}

class Located with other.LocatorMixin {}

class Lookalikes extends StatelessComponent {
  const Lookalikes(this.reader, this.located, this.cache);

  final other.Reader reader;
  final Located located;
  final other.Cache cache;

  @override
  Component build(BuildContext context) => Leaf([
    reader.read<Config>(),
    located.read<Config>(),
    cache.read<Config>(),
    other.Provider.of<Config>(context, listen: false),
  ]);
}
''');
  }

  Future<void> test_unrelated_read_is_silent() async {
    await assertNoDiagnostics(
      _preamble +
          r'''
class Cache {
  Config? read() => null;
}

class Reader extends StatelessComponent {
  const Reader(this.cache);

  final Cache cache;

  @override
  Component build(BuildContext context) => Leaf(cache.read());
}
''',
    );
  }
}
