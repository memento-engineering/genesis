import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:genesis_consent/genesis_consent.dart';
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_typesetting/genesis_typesetting.dart';

import 'console_build_owner.dart';
import 'registry.dart';

/// The offline driver that wires the genesis stack into one terminal surface:
/// it deserializes A2UI v0.9 `updateComponents` through the component registry,
/// renders the live tree to a character grid, and routes client actions through
/// `genesis_consent`'s enforce/reject substrate.
///
/// The render pipeline emits frames on a scheduled microtask after mount, so
/// every method that can change the surface yields the microtask queue before
/// returning — a synchronous caller would otherwise observe a stale grid.
class Console {
  Console._(this._surface, this._router, this._owner);

  /// The wire type of the root component (`id == "root"`); maps to the render
  /// [Stage]. Fixed for the surface's lifetime.
  static const String rootType = 'screen';

  final DialogueSurface _surface;
  final ConsentRouter _router;
  final ConsoleBuildOwner _owner;
  bool _mounted = false;

  /// Creates a console rendering to [sink].
  ///
  /// The tree is built on [owner], which keeps the errors the tree reports
  /// until [takeErrors] or [writeErrorsTo] takes them. It is a new owner when
  /// it is left out.
  ///
  /// Parses the console catalog, assembles the registry, and asserts the
  /// catalog's type names are all backed by the registry (the `screen` root is
  /// registry-only by design — it affords nothing and is not addressable).
  static Future<Console> create({
    required Sink<List<int>> sink,
    ConsoleBuildOwner? owner,
  }) async {
    final catalog = Catalog.parse(await _loadCatalogJson());
    final registry = consoleRegistry(sink);
    final missing = [
      for (final type in catalog.types)
        if (!registry.entries.containsKey(type.name)) type.name,
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        'catalog/registry drift: catalog types $missing have no registry entry',
      );
    }
    // The screen is a stage, which a binding's frames paint.
    final treeOwner = owner ?? ConsoleBuildOwner();
    final surface = DialogueSurface(
      registry: registry,
      binding: TreeBinding(owner: treeOwner),
    );
    return Console._(
      surface,
      ConsentRouter(surface: surface, catalog: catalog),
      treeOwner,
    );
  }

  /// The mounted surface id, or null before the first [loadOrApply].
  String? get surfaceId => _surface.surfaceId;

  /// The live render grid as text (front buffer), or empty before mount.
  String snapshot() {
    final root = _surface.rootElement;
    return root is StageElement ? root.grid.frontToString() : '';
  }

  /// The number of render flush passes since mount (frame 0 excluded), or zero
  /// before mount. Unlike a byte-counting sink — which skips a pass whose diff
  /// is empty — this counts every pass, so it detects a rebuild that emitted no
  /// visible change (e.g. a rejection path that erroneously rebuilt the tree).
  int get flushCount {
    final root = _surface.rootElement;
    return root is StageElement ? root.flushCount : 0;
  }

  /// How many errors the tree reported that nothing has taken yet.
  int get errorCount => _owner.errorCount;

  /// Returns the errors the tree reported since they were last taken, in the
  /// order they arrived, and forgets them.
  ///
  /// The first [skip] of them are left waiting. Given the [errorCount] from
  /// before a call, it takes only what was reported since.
  List<TreeErrorDetails> takeErrors({int skip = 0}) =>
      _owner.takeErrors(skip: skip);

  /// Takes the errors the tree reported and writes one line for each to
  /// [out]: `error: ` and what was thrown. Writes nothing when there is none.
  void writeErrorsTo(StringSink out) {
    for (final details in takeErrors()) {
      out.writeln('error: ${details.exception}');
    }
  }

  /// Mounts [messageJson] on the first call, then reconciles each subsequent
  /// message by key. Enforces the root-type-stability precondition: the surface
  /// root must always be type [rootType] (a render root cannot change type
  /// across re-emissions), so a violating message is rejected before it reaches
  /// the surface.
  ///
  /// The frame that paints the message has run when this completes, also when
  /// it completes with an error, so [takeErrors] returns what that frame
  /// reported too.
  Future<void> loadOrApply(Object messageJson) async {
    final message = parseUpdateComponents(messageJson);
    final root = message.components.where((c) => c.id == 'root');
    if (root.isEmpty) {
      throw ArgumentError('updateComponents has no "root" component');
    }
    if (root.first.type != rootType) {
      throw ArgumentError(
        'console root must be type "$rootType" (got "${root.first.type}"): '
        'the render root is fixed for the surface lifetime',
      );
    }
    try {
      if (_mounted) {
        _router.apply(message);
      } else {
        _router.mount(message);
        _mounted = true;
      }
    } finally {
      await _drain();
    }
  }

  /// Routes a client action through consent and returns the structured outcome,
  /// yielding the render microtask so a follow-up [snapshot] reflects it.
  Future<ConsentOutcome> route(ActionEvent event) async {
    final outcome = _router.route(event);
    await _drain();
    return outcome;
  }

  /// A human-readable dump of the live element tree (key : type, mounted state).
  String treeDump() {
    final root = _router.rootElement;
    if (root == null) return '(nothing mounted)';
    final out = StringBuffer();
    void walk(Element element, int depth) {
      final tag = element.mounted ? '' : ' (unmounted)';
      out.writeln(
        '${'  ' * depth}${element.key ?? '·'} : '
        '${element.component.runtimeType}$tag',
      );
      element.visitChildren((child) => walk(child, depth + 1));
    }

    walk(root, 0);
    return out.toString();
  }

  // Frames emit on a scheduled microtask; a timer-backed zero delay completes
  // after the microtask queue drains, so the surface is up to date on return.
  Future<void> _drain() => Future<void>.delayed(Duration.zero);

  static Future<String> _loadCatalogJson() async {
    final uri = await Isolate.resolvePackageUri(
      Uri.parse('package:genesis_console/console.catalog.json'),
    );
    if (uri == null) {
      throw StateError(
        'cannot resolve package:genesis_console/console.catalog.json',
      );
    }
    return File.fromUri(uri).readAsString();
  }
}
