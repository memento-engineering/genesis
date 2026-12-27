/// What one provider costs. Uses only API that is the same before and after
/// genesis-4ib, so the same file runs on both commits.
library;

import 'package:genesis_tree/genesis_tree.dart';

import 'harness.dart';

class Watcher extends StatelessComponent {
  const Watcher(this.index);

  final int index;

  @override
  Component build(BuildContext context) {
    context.watch<int>();
    return const Leaf();
  }
}

Component create(Component child) =>
    Provider<int>(create: (_) => 1, child: child);

Component adopt(Component child) => Provider<int>.value(value: 1, child: child);

Component _chain(Component Function(Component child) wrap, int length) {
  Component child = const Leaf();
  for (var i = 0; i < length; i++) {
    child = wrap(child);
  }
  return child;
}

void main() {
  for (final (name, wrap) in [('create:', create), ('.value', adopt)]) {
    final owner = BuildOwner();
    final root = owner.mountRoot(wrap(const Leaf()));
    final elements = elementsOf(root).where((e) => e.component is! Leaf);
    row([
      '`$name`',
      'elements ${elements.length}',
      elements.map((e) => e.runtimeType).join(', '),
    ]);

    // Ten thousand providers: one chain of them, and a hundred chains of a
    // hundred.
    for (final (shape, count, length) in [
      ('one chain', 1, 10000),
      ('100 chains of 100', 100, 100),
      ('1,000 chains of 10', 1000, 10),
      ('10,000 beside each other', 10000, 1),
    ]) {
      Component chains() =>
          Fan([for (var i = 0; i < count; i++) _chain(wrap, length)]);
      try {
        final both = timeMount(chains);
        row(['`$name`', 'mount 10,000, $shape', both.mount]);
        row(['`$name`', 'unmount 10,000, $shape', both.unmount]);
      } on StackOverflowError {
        row(['`$name`', '10,000, $shape', 'the stack overflows']);
      }
    }
  }

  for (final dependents in [1, 100, 10000]) {
    final repeat = dependents == 1
        ? 2000
        : dependents == 100
        ? 100
        : 1;
    var value = 0;
    final child = Fan([for (var i = 0; i < dependents; i++) Watcher(i)]);
    final owner = BuildOwner();
    owner.mountRoot(
      Rebuilder(() => Provider<int>.value(value: value, child: child)),
    );
    final state = RebuilderState.last;
    final times = time(() {
      for (var i = 0; i < repeat; i++) {
        value++;
        state.rebuild();
        // The one that rebuilds the provider, and every dependent.
        final built = owner.flush().length;
        if (built != dependents + 1) throw StateError('$built builds');
      }
    }, repeat: repeat);
    row(['change of value', '$dependents dependents', times]);
  }
}
