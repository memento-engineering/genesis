import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

void main() {}

/// Shared analyzer fixture with synthetic `genesis_foundation`,
/// `state_notifier` and `genesis_tree` packages shaped like the published ones.
///
/// The package `lookalike` declares members of the same names, which no rule
/// may match.
abstract class TreeRuleTest extends AnalysisRuleTest {
  @override
  void setUp() {
    newPackage('genesis_foundation')
      ..addFile('lib/genesis_foundation.dart', r'''
export 'src/annotations.dart';
''')
      ..addFile('lib/src/annotations.dart', r'''
final class DeriveOnly {
  const DeriveOnly();
}

const deriveOnly = DeriveOnly();

final class EffectMarker {
  const EffectMarker();
}

const effect = EffectMarker();

final class EffectLeafMarker {
  const EffectLeafMarker();
}

const effectLeaf = EffectLeafMarker();
''');
    newPackage('state_notifier').addFile('lib/state_notifier.dart', r'''
typedef Locator = T Function<T>();

abstract class StateNotifier<T> {
  StateNotifier(this.state);

  T state;
}

mixin LocatorMixin {
  Locator _locator = <T>() => throw 0;

  Locator get read => _locator;

  set read(Locator read) => _locator = read;

  void initState() {}

  void update(Locator watch) {}
}
''');
    newPackage('genesis_tree').addFile('lib/genesis_tree.dart', r'''
export 'package:genesis_foundation/genesis_foundation.dart';
export 'package:state_notifier/state_notifier.dart'
    show Locator, LocatorMixin, StateNotifier;

abstract class BuildContext {
  bool get mounted;
  T? dependOnInheritedValueOfExactType<T extends Object>({Object? aspect});
  T? getInheritedValueOfExactType<T extends Object>();
  void markNeedsRebuild();
}

abstract class HookBuildContext implements BuildContext {}

extension ProviderBuildContext on BuildContext {
  T watch<T>() => throw 0;
  T read<T>() => throw 0;
}

abstract class Component {
  const Component();
}

abstract class StatelessComponent extends Component {
  const StatelessComponent();

  Component build(BuildContext context);
}

abstract class HookComponent extends Component {
  const HookComponent();

  Component build(HookBuildContext context);
}

abstract class StatefulComponent extends Component {
  const StatefulComponent();

  State<StatefulComponent> createState();
}

abstract class State<T extends StatefulComponent> {
  T get component => throw 0;

  BuildContext get context => throw 0;

  void initState() {}

  void didChangeDependencies() {}

  Component build(BuildContext context);

  void dispose() {}

  void setState(void Function() fn) {}
}

abstract class SingleChildState<T extends StatefulComponent> extends State<T> {
  Component buildWithChild(BuildContext context, Component child);

  @override
  Component build(BuildContext context) => throw 0;
}

abstract class InheritedProvider<T> extends Component {
  const InheritedProvider({this.child});

  final Component? child;

  InheritedProviderState<T, InheritedProvider<T>> createState();
}

abstract class InheritedProviderState<T, P extends InheritedProvider<T>> {
  BuildContext get context => throw 0;

  void initState() {}

  void didChangeDependencies() {}

  Component buildWithChild(BuildContext context, Component child) => child;
}

abstract class Provider<T> extends InheritedProvider<T> {
  const Provider({super.child});

  static T of<T>(BuildContext context, {bool listen = true}) => throw 0;
}

abstract class Element {}
''');
    newPackage('lookalike').addFile('lib/lookalike.dart', r'''
import 'package:genesis_tree/genesis_tree.dart' show BuildContext, Component;

typedef Lookup = T Function<T>();

class Reader {
  T read<T>() => throw 0;
}

mixin LocatorMixin {
  Lookup get read => throw 0;
}

class Cache {
  Lookup get read => throw 0;
}

abstract class Provider {
  static T of<T>(BuildContext context, {bool listen = true}) => throw 0;
}

abstract class InheritedProviderState {
  void initState() {}

  Component buildWithChild(BuildContext context, Component child) => child;
}
''');
    super.setUp();
    _extendMockAsyncLibrary();
  }

  /// Adds the `dart:async` members the rules match and the mock SDK omits.
  void _extendMockAsyncLibrary() {
    final path = convertPath('${sdkRoot.path}/lib/async/async.dart');
    final source = getFile(path).readAsStringSync();
    const anchor = '  static void run(';
    if (!source.contains(anchor)) {
      throw StateError('The mock dart:async Timer no longer declares run.');
    }
    newFile(
      path,
      '${source.replaceFirst(anchor, '''
  factory Timer.periodic(
    Duration duration,
    void Function(Timer timer) callback,
  ) => throw 0;

$anchor''')}\nvoid scheduleMicrotask(void Function() callback) {}\n',
    );
  }
}
