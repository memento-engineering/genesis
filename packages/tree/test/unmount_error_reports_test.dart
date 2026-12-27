// What becomes of an error thrown while elements are unmounted: each is one
// report, every unmount that is owed still runs, and the call returns.
import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/fake.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Runs [onDeactivate] when its state is deactivated and [onDispose] when it
/// is disposed.
class _Life extends StatefulComponent {
  const _Life({
    this.onDeactivate,
    this.onDispose,
    this.child = const Leaf('life'),
  });

  final void Function()? onDeactivate;
  final void Function()? onDispose;
  final Component child;

  @override
  State<_Life> createState() => _LifeState();
}

class _LifeState extends State<_Life> {
  @override
  Component build(BuildContext context) => component.child;

  @override
  void deactivate() => component.onDeactivate?.call();

  @override
  void dispose() => component.onDispose?.call();
}

/// Throws `StateError('bomb')` from `initState`, so no element between it and
/// the one above holds the error.
class _InitBomb extends StatefulComponent {
  const _InitBomb();

  @override
  State<_InitBomb> createState() => _InitBombState();
}

class _InitBombState extends State<_InitBomb> {
  @override
  void initState() => throw StateError('bomb');

  @override
  Component build(BuildContext context) => const Leaf('never');
}

/// Declares three effects, each with a cleanup that throws.
class _ThreeCleanups extends HookComponent {
  const _ThreeCleanups();

  @override
  Component build(HookBuildContext context) {
    for (final name in ['first', 'second', 'third']) {
      context.useEffect(() => _throws(name), const []);
    }
    return const Leaf('hooks');
  }
}

/// Listens to [stream] through a hook.
class _Listening extends HookComponent {
  const _Listening(this.stream);

  final Stream<int> stream;

  @override
  Component build(HookBuildContext context) =>
      Leaf('${context.useStream(stream, initial: 0)}');
}

/// A stream without events, whose subscription calls [onCancel].
class _SilentStream extends Stream<int> {
  _SilentStream(this.onCancel);

  final void Function() onCancel;

  @override
  StreamSubscription<int> listen(
    void Function(int event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _SilentSubscription(onCancel);
}

class _SilentSubscription extends Fake implements StreamSubscription<int> {
  _SilentSubscription(this.onCancel);

  final void Function() onCancel;

  /// Not async: what [onCancel] throws leaves the call, not a future.
  @override
  Future<void> cancel() {
    onCancel();
    return Future.value();
  }
}

/// Calls [onBuild] in each build.
class _OnBuild extends StatelessComponent {
  const _OnBuild(this.onBuild);

  final void Function() onBuild;

  @override
  Component build(BuildContext context) {
    onBuild();
    return const Leaf('built');
  }
}

/// A container that hands out its element, also before its mount returns.
class _Captured extends Node {
  const _Captured(this.onElement, {super.children}) : super('captured');

  final void Function(NodeElement element) onElement;

  @override
  NodeElement createElement() {
    final element = super.createElement();
    onElement(element);
    return element;
  }
}

/// A callback that throws a [StateError] with [message].
void Function() _throws(String message) =>
    () => throw StateError(message);

Matcher _stateError(String message) =>
    isA<StateError>().having((error) => error.message, 'message', message);

/// The report of a [StateError] with [message], met while the tree did
/// [context], whose chain is [elements].
Matcher _report(String message, String context, Object elements) =>
    isA<TreeErrorDetails>()
        .having((report) => report.exception, 'exception', _stateError(message))
        .having((report) => report.stack, 'stack', isNotNull)
        .having((report) => report.context, 'context', context)
        .having((report) => report.elements, 'elements', elements);

/// How a chain names [element].
String _name(Element element) =>
    '${element.component.runtimeType}#${element.elementId}';

List<Element> _all(Element root) => elementsWhere(root, (_) => true);

/// The elements beneath [root] whose component is a [T], in tree order.
List<Element> _of<T extends Component>(Element root) =>
    elementsWhere(root, (e) => e.component is T);

void main() {
  test('three disposals that throw in one flush give three reports', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    late HostState host;
    var quietDisposals = 0;
    final root = owner.mountRoot(
      Host(
        Node(
          'top',
          children: [
            _Life(
              onDispose: _throws('outer'),
              child: _Life(onDispose: _throws('inner')),
            ),
            _Life(onDispose: () => quietDisposals++),
            const Leaf('between'),
            _Life(onDispose: _throws('last')),
          ],
        ),
        (state) => host = state,
      ),
    );
    final dropped = _all(root)..remove(root);
    final [outer, inner, _, last] = _of<_Life>(root);
    final top = _of<Node>(root).single;

    host.show(const Leaf('empty'));
    final rebuilt = owner.flush();

    expect(rebuilt, [root]);
    const context = 'finalizing the tree';
    // The top lost its parent when it was dropped, so each chain ends there.
    expect(owner.takeErrors(), [
      _report('inner', context, [_name(inner), _name(outer), _name(top)]),
      _report('outer', context, [_name(outer), _name(top)]),
      _report('last', context, [_name(last), _name(top)]),
    ]);
    expect(quietDisposals, 1);
    expect(dropped.where((element) => element.mounted), isEmpty);

    owner.flush();
    expect(owner.errors, isEmpty);
  });

  test('three hooks whose disposals throw give three reports in reverse '
      'order', () async {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    late HostState host;
    final root = owner.mountRoot(
      Host(
        const Node('top', children: [_ThreeCleanups()]),
        (state) => host = state,
      ),
    );
    // The effects run, and register their cleanups, in a microtask.
    await pumpEventQueue();
    final top = _of<Node>(root).single;
    final hooks = _of<_ThreeCleanups>(root).single;

    host.show(const Leaf('empty'));
    owner.flush();

    final chain = [_name(hooks), _name(top)];
    expect(owner.errors, [
      for (final name in ['third', 'second', 'first'])
        _report(name, 'finalizing the tree', chain),
    ]);
    expect(hooks.mounted, isFalse);
  });

  test('a deferred callback that throws is reported with no element', () {
    final owner = RecordingBuildOwner();
    final ran = <String>[];
    owner
      ..runAfterFinalize(() => ran.add('first'))
      ..runAfterFinalize(() => ran.add('second'))
      ..runAfterFinalize(_throws('third'))
      ..flush();

    // The last queued runs first.
    expect(ran, ['second', 'first']);
    expect(owner.errors, [_report('third', 'finalizing the tree', isEmpty)]);
    expect(owner.needsFlush, isFalse);
  });

  test('a disposal that throws does not make the take-down throw', () {
    final life = Node(
      'root',
      children: [
        _Life(onDispose: _throws('dispose')),
        const _Life(),
      ],
    );
    void expectDown(RecordingBuildOwner owner, List<Element> elements) {
      final thrower = elements.firstWhere((e) => e.component is _Life);
      expect(owner.takeErrors(), [
        _report('dispose', 'finalizing the tree', contains(_name(thrower))),
      ]);
      expect(elements.where((element) => element.mounted), isEmpty);
      expect(owner.hasRoot, isFalse);
    }

    final bare = RecordingBuildOwner();
    final elements = _all(bare.mountRoot(life));
    bare.unmountRoot();
    expectDown(bare, elements);

    final detachOwner = RecordingBuildOwner();
    final detached = TreeBinding(owner: detachOwner)..attachRoot(life);
    addTearDown(detached.dispose);
    final detachedElements = _all(detached.rootElement!);
    detached.detachRoot();
    expectDown(detachOwner, detachedElements);
    expect(detached.rootElement, isNull);

    final disposeOwner = RecordingBuildOwner();
    final disposed = TreeBinding(owner: disposeOwner)..attachRoot(life);
    final disposedElements = _all(disposed.rootElement!);
    disposed.dispose();
    expectDown(disposeOwner, disposedElements);
    expect(disposeOwner.onNeedsFlush, isNull);
    expect(() => disposed.attachRoot(const Leaf('late')), throwsStateError);
  });

  test('two deactivates that throw in a take-down give two reports', () {
    final owner = RecordingBuildOwner();
    final disposed = <String>[];
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          _Life(
            onDeactivate: _throws('outer'),
            onDispose: () => disposed.add('outer'),
            child: _Life(
              onDeactivate: _throws('inner'),
              onDispose: () => disposed.add('inner'),
            ),
          ),
          _Life(onDispose: () => disposed.add('quiet')),
        ],
      ),
    );
    final all = _all(root);
    final [outer, inner, _] = _of<_Life>(root);

    owner.unmountRoot();

    const context = 'taking the tree down';
    // A subtree is deactivated parent before child.
    expect(owner.errors, [
      _report('outer', context, [_name(outer), _name(root)]),
      _report('inner', context, [_name(inner), _name(outer), _name(root)]),
    ]);
    expect(disposed, ['inner', 'outer', 'quiet']);
    expect(all.where((element) => element.mounted), isEmpty);
  });

  // Two states, one in the other, whose deactivates both throw, and what
  // each disposal logs.
  Component twoThrowing(List<String> disposed) => _Life(
    onDeactivate: _throws('outer'),
    onDispose: () => disposed.add('outer'),
    child: _Life(
      onDeactivate: _throws('inner'),
      onDispose: () => disposed.add('inner'),
    ),
  );

  test('a deactivate that throws beneath a holder is one report', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    final disposed = <String>[];
    late HostState host;
    final root = owner.mountRoot(
      Host(twoThrowing(disposed), (state) => host = state),
    );
    final dropped = _all(root)..remove(root);

    host.show(const Leaf('empty'));
    owner.flush();

    expect(owner.takeErrors(), [
      _report('outer', 'building ${_name(root)}', [_name(root)]),
    ]);
    expect((root as BuildableElement).child!.component, isA<ErrorComponent>());
    expect(dropped.where((element) => element.mounted), isEmpty);
    expect(disposed, ['inner', 'outer']);

    owner.unmountRoot();
    expect(owner.errors, isEmpty);
    expect(disposed, hasLength(2));
  });

  test('a deactivate that throws in a direct update with no holder is thrown '
      'and not reported', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    final disposed = <String>[];
    final root = owner.mountRoot(
      Node('root', children: [twoThrowing(disposed)]),
    );
    final dropped = _all(root)..remove(root);

    expect(
      () => root.update(const Node('root')),
      throwsA(_stateError('outer')),
    );
    expect(dropped.where((element) => element.active), isEmpty);

    owner.flush();
    expect(owner.errors, isEmpty);
    expect(dropped.where((element) => element.mounted), isEmpty);
    expect(disposed, ['inner', 'outer']);
  });

  test('on a plain owner a disposal error reaches the zone', () {
    final events = <Object>[];
    runZonedGuarded(() {
      late HostState host;
      final owner = BuildOwner()
        ..mountRoot(
          Host(_Life(onDispose: _throws('dispose')), (state) => host = state),
        );
      host.show(const Leaf('empty'));
      owner.flush();
      events.add('returned');
      owner.dispose();
    }, (error, _) => events.add(error));

    expect(events, [_stateError('dispose'), 'returned']);
  });

  test('a chain names at most twelve elements', () {
    Component tree = _Life(onDispose: _throws('deep'));
    for (var i = 0; i < 14; i++) {
      tree = Node('$i', children: [tree]);
    }
    final owner = RecordingBuildOwner();
    final root = owner.mountRoot(tree);
    final path = _all(root)..removeWhere((e) => e.component is Leaf);
    expect(path, hasLength(15));

    owner.unmountRoot();

    expect(owner.errors, [
      _report(
        'deep',
        'finalizing the tree',
        path.reversed.take(12).map(_name).toList(),
      ),
    ]);
  });

  test('a failed mount drops the errors of its unwind', () {
    final owner = RecordingBuildOwner();
    final disposed = <String>[];
    void Function() logged(String name) => () {
      disposed.add(name);
      throw StateError(name);
    };
    expect(
      () => owner.mountRoot(
        Node(
          'root',
          children: [
            _Life(onDispose: logged('state')),
            _Listening(_SilentStream(logged('hook'))),
            const _InitBomb(),
          ],
        ),
      ),
      throwsA(_stateError('bomb')),
    );
    expect(disposed, unorderedEquals(['state', 'hook']));
    expect(owner.hasRoot, isFalse);
    expect(owner.errors, isEmpty);
    owner.flush();
    expect(owner.errors, isEmpty);
  });

  test('a mount whose finalize meets a throwing disposal keeps its root', () {
    final owner = RecordingBuildOwner();
    addTearDown(owner.dispose);
    late NodeElement dropping;
    final root = owner.mountRoot(
      Node(
        'root',
        children: [
          _Captured(
            (element) => dropping = element,
            children: [_Life(onDispose: _throws('dispose'))],
          ),
          _OnBuild(() => dropping.update(_Captured((_) {}))),
        ],
      ),
    );

    expect(owner.hasRoot, isTrue);
    expect(root.active, isTrue);
    expect(dropping.children, isEmpty);
    expect(owner.errors, [
      _report('dispose', 'finalizing the tree', hasLength(1)),
    ]);
  });
}
