/// What a chain of providers costs, as it is and with a prototype of the
/// merge. Needs `MultiProvider`.
library;

import 'package:genesis_tree/genesis_tree.dart';

import 'harness.dart';

/// A provider that can be given its child by a [MergedProviders]. `Provider`
/// keeps its configuration private, so the prototype has one of its own. It
/// has the same element as `Provider`, and today's chain is measured with it
/// too, so the two differ in the chain alone.
final class CostProvider extends InheritedProvider<int> {
  const CostProvider(this.value, {super.child, super.key});

  final int value;

  CostProvider withChild(Component child) =>
      CostProvider(value, key: key, child: child);

  @override
  InheritedProviderState<int, CostProvider> createState() => _CostState();
}

final class _CostState extends InheritedProviderState<int, CostProvider> {
  @override
  void initState() => setValue(component.value);

  @override
  void didUpdateComponent(CostProvider oldComponent) =>
      setValue(component.value);
}

/// The prototype: a chain in which a provider's own element is the link. It
/// folds copies of the providers around the child, as `provider` does.
final class MergedProviders extends StatelessComponent {
  const MergedProviders({required this.providers, required this.child});

  final List<CostProvider> providers;
  final Component child;

  @override
  Component build(BuildContext context) {
    var chain = child;
    for (final provider in providers.reversed) {
      chain = provider.withChild(chain);
    }
    return chain;
  }
}

/// Reads the innermost provider, to show that a chain provides.
class Reader extends StatefulComponent {
  const Reader();

  @override
  ReaderState createState() => ReaderState();
}

class ReaderState extends State<Reader> {
  static late ReaderState last;

  @override
  void initState() => last = this;

  int get value => context.read<int>();

  @override
  Component build(BuildContext context) => const Leaf();
}

void main() {
  for (final length in [1, 10, 100]) {
    final repeat = 2000 ~/ length;
    final providers = [for (var i = 0; i < length; i++) CostProvider(i)];
    final built = [
      for (var i = 0; i < length; i++) Provider<int>.value(value: i),
    ];
    final shapes = <(String, Component Function())>[
      (
        'MultiProvider of Provider.value',
        () => MultiProvider(providers: built, child: const Reader()),
      ),
      (
        'MultiProvider',
        () => MultiProvider(providers: providers, child: const Reader()),
      ),
      (
        'merged',
        () => MergedProviders(providers: providers, child: const Reader()),
      ),
    ];
    for (final (name, make) in shapes) {
      final owner = BuildOwner();
      final root = owner.mountRoot(Rebuilder(make));
      if (ReaderState.last.value != length - 1) {
        throw StateError('wrong provider');
      }
      final count = elementsOf(root)
          .where(
            (e) =>
                e.component is! Leaf &&
                e.component is! Reader &&
                e.component is! Rebuilder,
          )
          .length;
      final state = RebuilderState.last;
      final rebuild = time(() {
        for (var i = 0; i < repeat; i++) {
          state.rebuild();
          // The chain is rebuilt from above, and its child is not.
          final built = owner.flush().length;
          if (built != 1) throw StateError('$built builds');
        }
      }, repeat: repeat);
      final both = timeMount(make, repeat: repeat);
      row([name, length, count, both.mount, both.unmount, rebuild]);
    }
  }
}
