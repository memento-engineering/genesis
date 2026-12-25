// Guards two ways a frame can lose work it was told about: a mark announced
// while the frame runs, and a render owner hook that throws.
import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'binding_test.dart' show Handle, Probe, Row, Screen, ScreenLog;

const _empty = Row([]);

/// A render component that nests: each makes one [_RenderGroup].
class _Group extends RenderComponent {
  const _Group(this.name, this.child, {this.owner, super.key});

  final String name;
  final Component child;

  /// The owner of the render tree, given to its root only.
  final RenderOwner? owner;

  @override
  RenderElement createElement() => _GroupElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGroup(name);
}

class _GroupElement extends RenderElement {
  _GroupElement(_Group super.component);

  Element? _child;

  _Group get _group => component as _Group;

  @override
  RenderOwner? createRenderOwner() => _group.owner;

  @override
  void mount(Element? parent, Object? slot) {
    super.mount(parent, slot);
    _child = updateChild(null, renderScopeFor(_group.child), 0);
  }

  @override
  void visitChildren(void Function(Element child) visitor) {
    final child = _child;
    if (child != null) visitor(child);
  }
}

class _RenderGroup extends RenderObject {
  _RenderGroup(this.name);

  final String name;

  /// The render tree beneath this object, such as `root(g(a()b()))`.
  @override
  String toString() => '$name(${children.join()})';
}

/// An owner whose [rebuiltBeneath] throws while [fail] is set.
class _FailingHookOwner extends RenderOwner {
  _FailingHookOwner() : super(onPaint: (_) {});

  bool fail = false;

  @override
  void rebuiltBeneath(RenderObject above) {
    if (fail) throw StateError('rebuiltBeneath');
  }
}

void main() {
  test('a mark announced by a disposal and built by a direct update in the '
      'same frame does not silence later marks', () async {
    final log = ScreenLog();
    final host = Handle();
    final updated = Handle();
    final other = Handle();
    var show = true;
    final updatedComponent = Probe(updated, (_) => _empty);
    final binding = TreeBinding()
      ..attachRoot(
        Screen(
          log,
          child: Row([
            Probe(
              host,
              (_) => show
                  ? Probe(Handle(), (_) => _empty, onDispose: updated.mark)
                  : _empty,
            ),
            updatedComponent,
            Probe(other, (_) => _empty),
          ]),
        ),
      );
    addTearDown(binding.dispose);
    late Element updatedElement;
    void find(Element element) {
      if (identical(element.component, updatedComponent)) {
        updatedElement = element;
      }
      element.visitChildren(find);
    }

    find(binding.rootElement!);
    // The paint step builds the element the disposal marked, by hand.
    log.onPaint = () {
      log.onPaint = null;
      updatedElement.update(updatedComponent);
    };

    show = false;
    host.mark();
    log.owner!.root!.markNeedsPaint();
    await pumpEventQueue();
    expect(other.builds, 1);

    for (var i = 0; i < 3; i++) {
      other.mark();
      await pumpEventQueue();
    }
    expect(other.builds, 4);
  });

  test('a rebuiltBeneath that throws does not lose a reorder made '
      'elsewhere', () {
    final owner = _FailingHookOwner();
    final outside = Handle();
    final inside = Handle();
    var flip = false;
    final binding = TreeBinding()
      ..attachRoot(
        _Group(
          'root',
          Row([
            Probe(outside, (_) => _empty),
            _Group(
              'g',
              Probe(inside, (_) {
                const a = _Group('a', _empty, key: ValueKey('a'));
                const b = _Group('b', _empty, key: ValueKey('b'));
                return Row(flip ? const [b, a] : const [a, b]);
              }),
            ),
          ]),
          owner: owner,
        ),
      );
    addTearDown(binding.dispose);
    expect('${owner.root}', 'root(g(a()b()))');

    flip = true;
    outside.mark();
    inside.mark();
    owner.fail = true;
    expect(binding.pump, throwsStateError);

    owner.fail = false;
    binding.pump();
    outside.mark();
    binding.pump();
    expect('${owner.root}', 'root(g(b()a()))');
  });
}
