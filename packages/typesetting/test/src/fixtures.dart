// Shared test fixtures: domain composition over the render vocabulary.
//
// Typesetting's LIB knows no domain node types — the domain here is the REAL
// one: the `Node`/`Field` data components of genesis_tree, read as values and
// mapped into render components by a Stateless adapter the way widgets compose
// RenderObjectWidgets (register A23).
import 'dart:async';

import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';

/// A build owner that keeps every error the tree reports to it.
class RecordingBuildOwner extends BuildOwner {
  /// What was reported and not taken yet, in the order it arrived.
  final errors = <TreeErrorDetails>[];

  @override
  void reportError(TreeErrorDetails details) => errors.add(details);
}

/// Runs [frame], and returns what was thrown in it and reported to the owner
/// of [binding], a [RecordingBuildOwner], in the order it arrived.
///
/// What [frame] throws itself leaves this call, so a test that lists the
/// reports also asserts that nothing was thrown.
List<Object> reportedBy(TreeBinding binding, void Function() frame) {
  final errors = (binding.owner as RecordingBuildOwner).errors;
  final before = errors.length;
  frame();
  return [for (final report in errors.skip(before)) report.exception];
}

/// The adapter: maps a data [Node] (with [Field] leaves) into
/// a [Box] of `name: value` [Text] lines — domain vocabulary composing
/// render components, exactly as widgets compose RenderObjectWidgets.
class NodeBox extends StatelessComponent {
  const NodeBox(this.node, {this.accent = -1, super.key});

  /// The data to typeset. It is read, never mounted.
  final Node node;

  /// 256-color accent for the box border, or -1 for terminal default.
  final int accent;

  @override
  Component build(BuildContext context) => Box(
    title: node.name,
    accent: accent,
    children: [
      for (final child in node.children)
        if (child is Field)
          Text('${child.name}: ${child.value}', key: child.key),
    ],
  );
}

/// A container that shows nothing of its own: it is no render element, so what
/// its [children] show attaches to the region above it.
class Group extends MultiChildComponent {
  const Group({super.children, super.key});
}

/// Static subtree that counts its builds — instrumentation for the
/// "static subtree never rebuilt" assertion.
class CountingStaticBox extends StatelessComponent {
  const CountingStaticBox({required this.onBuild, super.key});

  final void Function() onBuild;

  @override
  Component build(BuildContext context) {
    onBuild();
    return const NodeBox(
      Node(
        'static',
        children: [
          Field('mode', 'idle', key: ValueKey('mode')),
          Field('uptime', 'n/a', key: ValueKey('uptime')),
        ],
      ),
    );
  }
}

/// The fixture scene: a [Stage] with three boxes — two live (Watch-driven
/// off StreamControllers the caller controls) and one completely static.
/// The data vocabulary over the typesetting render vocabulary.
///
/// Box order: 0 = ticker (Watch&lt;int&gt;, 4 rows), 1 = static (4 rows),
/// 2 = feed (Watch&lt;String&gt;, 3 rows).
class LocalityFixture {
  LocalityFixture({
    required Sink<List<int>> sink,
    this.width = 40,
    this.height = 12,
    void Function(FrameRecord frame)? onFrame,
  }) {
    stageSeed = Stage(
      width: width,
      height: height,
      sink: sink,
      onFrame: onFrame,
      children: [
        Watch<int>(
          ticker.stream,
          (v) {
            tickerBuilds++;
            return NodeBox(
              Node(
                'ticker',
                children: [
                  Field('count', '$v', key: ValueKey('count')),
                  Field('square', '${v * v}', key: ValueKey('square')),
                ],
              ),
            );
          },
          initialValue: 0,
          key: ValueKey('ticker'),
        ),
        CountingStaticBox(
          onBuild: () => staticBuilds++,
          key: ValueKey('static'),
        ),
        Watch<String>(
          feed.stream,
          (msg) {
            feedBuilds++;
            return NodeBox(
              Node(
                'feed',
                children: [Field('last', msg, key: ValueKey('last'))],
              ),
            );
          },
          initialValue: '(none)',
          key: ValueKey('feed'),
        ),
      ],
    );
  }

  final int width;
  final int height;
  final ticker = StreamController<int>();
  final feed = StreamController<String>();
  late final Stage stageSeed;

  /// Builder/build call counters (each is 1 after mount).
  int tickerBuilds = 0;
  int staticBuilds = 0;
  int feedBuilds = 0;

  Future<void> dispose() async {
    await ticker.close();
    await feed.close();
  }
}

/// Byte sink fake (Fakes, not mocks): collects every emitted payload.
class RecordingSink implements Sink<List<int>> {
  final List<List<int>> payloads = [];
  bool closed = false;

  int get totalBytes =>
      payloads.fold(0, (sum, payload) => sum + payload.length);

  @override
  void add(List<int> data) {
    payloads.add(data);
  }

  @override
  void close() {
    closed = true;
  }
}
