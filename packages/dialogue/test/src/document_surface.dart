// A dialogue surface whose messages show a document, and a finder for the
// elements a message mounted.
import 'package:genesis_dialogue/genesis_dialogue.dart';
import 'package:genesis_taxonomy/genesis_taxonomy.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'dialogue_fixture.g.dart';

/// A [DialogueSurface] on a binding, for messages whose root is a `document`
/// over one child.
///
/// What the message shows is written on [document] as JSON, once for the
/// first frame and once for each later frame in which it changed. The binding
/// is disposed when the test ends.
class DocumentSurface {
  DocumentSurface() {
    addTearDown(binding.dispose);
  }

  final TreeBinding binding = TreeBinding();

  /// What has been painted. A test clears it before the change it reads.
  final StringBuffer document = StringBuffer();

  // Made once: a painter made in a build is another painter after each build.
  late final JsonPainter _painter = JsonPainter(document);

  /// The generated registry, and `document`. That one is not in the catalog
  /// file, because a painter cannot come from the wire.
  late final DialogueSurface surface = DialogueSurface(
    binding: binding,
    registry: ComponentRegistry(
      catalogName: componentRegistry.catalogName,
      catalogVersion: componentRegistry.catalogVersion,
      entries: {
        ...componentRegistry.entries,
        'document': RegistryEntry(
          container: true,
          knownProps: const {},
          build: (props, children, key) =>
              Document(key: key, painter: _painter, child: children.single),
        ),
      },
    ),
  );

  /// Mounts [message] and returns the element of its document, which has been
  /// painted.
  Element mount(Map<String, Object?> message) =>
      surface.mount(parseUpdateComponents(message));

  /// Applies [message]. It updates the tree outside a frame: what it changed
  /// is painted by the next `binding.pump()`.
  void apply(Map<String, Object?> message) =>
      surface.apply(parseUpdateComponents(message));
}

/// The first element whose key is the component id [id]: [root], or one at any
/// depth beneath it.
///
/// The children of a data component are not the direct children of its element,
/// so this walks. Throws [StateError] when there is none.
Element elementById(Element root, String id) {
  final key = ValueKey(id);
  Element? found;
  void walk(Element element) {
    if (found != null) return;
    if (element.key == key) {
      found = element;
      return;
    }
    element.visitChildren(walk);
  }

  walk(root);
  return found ?? (throw StateError('No element has the key $key.'));
}
