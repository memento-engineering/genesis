import 'dart:io';

import 'package:genesis_tree/genesis_tree.dart';

/// How many timed runs each number is the median of.
const int runs = 41;

/// How many runs are thrown away before the timed ones.
const int warmUp = 15;

/// The leaf of every measured tree.
class Leaf extends MultiChildComponent {
  const Leaf();
}

/// Several children beside each other.
class Fan extends MultiChildComponent {
  const Fan(List<Component> children) : super(children: children);
}

/// Rebuilds what [builder] returns each time [rebuild] is called.
class Rebuilder extends StatefulComponent {
  const Rebuilder(this.builder);

  final Component Function() builder;

  @override
  RebuilderState createState() => RebuilderState();
}

class RebuilderState extends State<Rebuilder> {
  static late RebuilderState last;

  @override
  void initState() => last = this;

  void rebuild() => setState(() {});

  @override
  Component build(BuildContext context) => component.builder();
}

/// Every element of the tree beneath and including [root].
List<Element> elementsOf(Element root) {
  final all = <Element>[];
  final open = [root];
  while (open.isNotEmpty) {
    final element = open.removeLast();
    all.add(element);
    element.visitChildren(open.add);
  }
  return all;
}

/// The median and the spread of a list of times, in microseconds.
class Times {
  Times(List<double> samples) : _sorted = [...samples]..sort();

  final List<double> _sorted;

  double _at(double share) => _sorted[((_sorted.length - 1) * share).round()];

  double get median => _at(0.5);

  @override
  String toString() =>
      '${_format(median)} (${_format(_at(0.1))} to '
      '${_format(_at(0.9))})';

  static String _format(double micros) => micros >= 100
      ? micros.toStringAsFixed(0)
      : micros >= 10
      ? micros.toStringAsFixed(1)
      : micros.toStringAsFixed(2);
}

/// Times [body], which does the same work [repeat] times, and returns the time
/// of one. [before] and [after] are not timed.
Times time(
  void Function() body, {
  int repeat = 1,
  void Function()? before,
  void Function()? after,
}) {
  final samples = <double>[];
  final watch = Stopwatch();
  for (var run = 0; run < warmUp + runs; run++) {
    before?.call();
    watch
      ..reset()
      ..start();
    body();
    watch.stop();
    after?.call();
    if (run >= warmUp) {
      samples.add(watch.elapsedTicks * 1e6 / watch.frequency / repeat);
    }
  }
  return Times(samples);
}

/// The time to mount and the time to unmount what [make] returns, each for
/// one of [repeat] trees.
({Times mount, Times unmount}) timeMount(
  Component Function() make, {
  int repeat = 1,
}) {
  var owners = <BuildOwner>[];
  var components = <Component>[];
  void prepare() {
    owners = [for (var i = 0; i < repeat; i++) BuildOwner()];
    components = [for (var i = 0; i < repeat; i++) make()];
  }

  void mountAll() {
    for (var i = 0; i < repeat; i++) {
      owners[i].mountRoot(components[i]);
    }
  }

  void unmountAll() {
    for (final owner in owners) {
      owner.unmountRoot();
    }
  }

  return (
    mount: time(mountAll, repeat: repeat, before: prepare, after: unmountAll),
    unmount: time(
      unmountAll,
      repeat: repeat,
      before: () {
        prepare();
        mountAll();
      },
    ),
  );
}

/// Writes one line of a table to the standard output.
void row(List<Object> cells) => stdout.writeln('| ${cells.join(' | ')} |');
