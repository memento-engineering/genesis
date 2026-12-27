import 'package:genesis_tree/genesis_tree.dart';
import 'package:genesis_tree/rendering.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';

/// The root of a render tree of one object, painted by [owner].
class _Surface extends RenderComponent {
  const _Surface(this.owner);

  final RenderOwner owner;

  @override
  RenderElement createElement() => _SurfaceElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _Shape();
}

class _SurfaceElement extends RenderElement {
  _SurfaceElement(_Surface super.component);

  @override
  RenderOwner createRenderOwner() => (component as _Surface).owner;
}

class _Shape extends RenderObject {}

/// A direct subclass that declares no constructor.
class _Painter extends RenderOwner {
  /// The root each paint was given.
  final List<RenderObject> painted = [];

  /// Runs inside the next paint only.
  void Function(RenderObject root)? onNextPaint;

  @override
  void performPaint(RenderObject root) {
    painted.add(root);
    final hook = onNextPaint;
    onNextPaint = null;
    hook?.call(root);
  }
}

void main() {
  late TreeBinding binding;
  late _Painter owner;

  setUp(() {
    binding = TreeBinding(owner: RecordingBuildOwner());
    addTearDown(binding.dispose);
    owner = _Painter();
  });

  test('performPaint is given the root when the root is attached', () async {
    binding.attachRoot(_Surface(owner));
    await pumpEventQueue();

    expect(owner.root, isNotNull);
    expect(owner.painted, [same(owner.root)]);
  });

  test('the paint mark is cleared before performPaint runs', () {
    bool? before;
    bool? inside;
    binding.attachRoot(_Surface(owner));
    owner.onNextPaint = (_) => inside = owner.needsPaint;

    owner.root!.markNeedsPaint();
    before = owner.needsPaint;
    binding.pump();

    expect(before, isTrue);
    expect(inside, isFalse);
  });

  test('a paint asked for inside performPaint is owed to one follow-up '
      'frame', () async {
    binding.attachRoot(_Surface(owner));
    await pumpEventQueue();
    owner.painted.clear();
    owner.onNextPaint = (root) => root.markNeedsPaint();

    owner.root!.markNeedsPaint();
    binding.pump();
    expect(owner.painted, hasLength(1));
    expect(owner.needsPaint, isTrue);

    await pumpEventQueue();
    expect(owner.painted, hasLength(2));
    expect(owner.needsPaint, isFalse);
  });

  test('a paint that threw is not asked for again', () async {
    binding.attachRoot(_Surface(owner));
    await pumpEventQueue();
    owner.painted.clear();
    final error = StateError('paint');
    owner.onNextPaint = (_) => throw error;

    owner.root!.markNeedsPaint();
    expect(reportedBy(binding, binding.pump), [same(error)]);
    expect(owner.painted, hasLength(1));
    expect(owner.needsPaint, isFalse);

    binding.scheduleFrame();
    await pumpEventQueue();
    expect(owner.painted, hasLength(1));

    owner.root!.markNeedsPaint();
    await pumpEventQueue();
    expect(owner.painted, hasLength(2));
  });

  test('paint without a root does not call performPaint', () {
    expect(owner.root, isNull);

    owner.paint();

    expect(owner.painted, isEmpty);
  });
}
