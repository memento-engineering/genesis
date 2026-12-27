// When a bare build owner delivers the errors filed with it, and what an
// override of reportError may do. The binding's side is in
// binding_error_reports_test.dart.
import 'dart:async';

import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/fixtures.dart';
import 'src/recording_build_owner.dart';

/// Records each report, then runs [onReport] with it.
class _CallbackOwner extends RecordingBuildOwner {
  _CallbackOwner([this.onReport]);

  void Function(TreeErrorDetails details)? onReport;

  @override
  void reportError(TreeErrorDetails details) {
    super.reportError(details);
    onReport?.call(details);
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

/// Calls [onBuild] in each build, and holds [child].
class _Above extends StatelessComponent {
  const _Above(this.onBuild, this.child);

  final void Function(BuildContext context) onBuild;
  final Component child;

  @override
  Component build(BuildContext context) {
    onBuild(context);
    return child;
  }
}

/// Calls [onDispose] when its state is disposed.
class _OnDispose extends StatefulComponent {
  const _OnDispose(this.onDispose, {super.key});

  final void Function() onDispose;

  @override
  State<_OnDispose> createState() => _OnDisposeState();
}

class _OnDisposeState extends State<_OnDispose> {
  @override
  Component build(BuildContext context) => const Leaf('kept');

  @override
  void dispose() => component.onDispose();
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

/// A mounted tree whose flushes a driver runs, one microtask after each
/// announcement. Each flush drops an element, whose disposal files a report
/// when [reports] says so for the number of that flush, from 1, and marks the
/// host when [marks] says so. The next flush then drops the next element.
class _Driven {
  _Driven({this.reports = _always, this.marks = _always}) {
    addTearDown(owner.dispose);
    owner
      ..mountRoot(Host(_next(), (state) => _host = state))
      ..onNeedsFlush = () {
        announced++;
        // Bounded, so that a fault fails the test and does not hang it.
        if (flushes < 10) scheduleMicrotask(flush);
      };
  }

  static bool _always(int flush) => true;

  final bool Function(int flush) reports;
  final bool Function(int flush) marks;
  final owner = RecordingBuildOwner();
  late HostState _host;
  int announced = 0;
  int flushes = 0;
  int _made = 0;

  Component _next() => _OnDispose(key: ValueKey(_made++), () {
    if (reports(flushes)) owner.fileError(_report('flush $flushes'));
    if (marks(flushes)) mark();
  });

  void mark() => _host.show(_next());

  void flush() {
    flushes++;
    owner.flush();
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

/// A report that is told apart by [name].
TreeErrorDetails _report(String name) => TreeErrorDetails(exception: name);

List<Object> _exceptions(List<TreeErrorDetails> reports) => [
  for (final report in reports) report.exception,
];

Matcher _stateError(String message) => isA<StateError>().having(
  (error) => error.message,
  'message',
  contains(message),
);

void main() {
  group('the default reportError', () {
    test('hands the error to the zone when the flush has done its work, and '
        'the flush returns', () {
      final events = <String>[];
      final stack = StackTrace.fromString('where it was thrown');
      StackTrace? received;
      final owner = BuildOwner();
      late HostState host;
      owner.mountRoot(Host(const Leaf('first'), (state) => host = state));

      runZonedGuarded(
        () {
          host.show(
            _OnBuild(() {
              owner.fileError(
                TreeErrorDetails(exception: 'broken', stack: stack),
              );
              events.add('build');
            }),
          );
          owner.flush();
          events.add('returned');
        },
        (error, stackTrace) {
          events.add('error $error');
          received = stackTrace;
        },
      );

      expect(events, ['build', 'error broken', 'returned']);
      expect(received.toString(), 'where it was thrown');
      owner.dispose();
    });

    test('gives an empty stack trace for a report without one', () {
      StackTrace? received;
      runZonedGuarded(
        () => BuildOwner()
          ..fileError(_report('broken'))
          ..flush(),
        (_, stackTrace) => received = stackTrace,
      );
      expect(received, StackTrace.empty);
    });
  });

  group('a flush', () {
    test('delivers its reports in the order filed, once each, after its last '
        'build', () {
      final events = <String>[];
      final owner = _CallbackOwner(
        (details) => events.add('report ${details.exception}'),
      );
      addTearDown(owner.dispose);
      final hosts = <HostState>[];
      owner.mountRoot(
        Node(
          'root',
          children: [
            Host(const Leaf('a'), hosts.add),
            Host(const Leaf('b'), hosts.add),
          ],
        ),
      );
      for (final (index, host) in hosts.indexed) {
        host.show(
          _OnBuild(() {
            owner.fileError(_report('$index'));
            events.add('build $index');
          }),
        );
      }

      owner.flush();
      expect(events, ['build 0', 'build 1', 'report 0', 'report 1']);
      owner.flush();
      expect(_exceptions(owner.takeErrors()), ['0', '1']);
    });

    test('in which a build throws delivers what was filed and the error of '
        'the build, once each', () {
      final owner = _CallbackOwner();
      addTearDown(owner.dispose);
      late HostState host;
      owner.mountRoot(Host(const Leaf('first'), (state) => host = state));
      host.show(
        Node(
          'broken',
          children: [
            _OnBuild(() => owner.fileError(_report('filed'))),
            const Bomb(),
          ],
        ),
      );

      owner.flush();
      expect(_exceptions(owner.takeErrors()), ['filed', _stateError('bomb')]);

      host.show(const Leaf('good'));
      owner.flush();
      expect(owner.errors, isEmpty);
    });

    test('in which a build throws hands its error to an override that throws, '
        'whose own error leaves the call', () {
      final owner = _CallbackOwner((_) => throw StateError('override'));
      addTearDown(owner.dispose);
      late HostState host;
      owner.mountRoot(Host(const Leaf('first'), (state) => host = state));
      owner.fileError(_report('filed'));
      host.show(const Bomb());

      expect(owner.flush, throwsA(_stateError('override')));
      expect(_exceptions(owner.errors), ['filed', _stateError('bomb')]);
    });

    test('that a build is refused leaves the reports of the running flush in '
        'place', () {
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      late HostState host;
      owner.mountRoot(Host(const Leaf('first'), (state) => host = state));
      host.show(
        _OnBuild(() {
          owner.fileError(_report('filed'));
          expect(owner.flush, throwsStateError);
          expect(owner.unmountRoot, throwsStateError);
          expect(owner.finalizeTree, throwsStateError);
          expect(owner.errors, isEmpty);
        }),
      );

      owner.flush();
      expect(_exceptions(owner.errors), ['filed']);
    });
  });

  group('a flush that filed a report', () {
    test('a driver that flushes at every announcement flushes twice when every '
        'flush reports and marks', () async {
      final driven = _Driven()..mark();
      await pumpEventQueue();
      expect(driven.flushes, 2);
      expect(_exceptions(driven.owner.takeErrors()), ['flush 1', 'flush 2']);
      expect(driven.owner.needsFlush, isTrue);
    });

    test('what a second reporting flush held back is announced with the next '
        'mark outside a flush', () async {
      final driven = _Driven()..mark();
      await pumpEventQueue();
      expect(driven.owner.needsFlush, isTrue);
      driven.announced = 0;

      driven.mark();
      expect(driven.announced, 1);
      // The bound starts over with that mark.
      await pumpEventQueue();
      expect(driven.flushes, 4);
    });

    test('a second flush that reports nothing announces what was marked during '
        'it', () async {
      final driven = _Driven(
        reports: (flush) => flush == 1,
        marks: (flush) => flush < 3,
      )..mark();
      await pumpEventQueue();
      expect(driven.flushes, 3);
      expect(driven.owner.needsFlush, isFalse);
    });

    test('a flush that reports, also the error of a build, leaves the next '
        'mark to be announced', () {
      var announced = 0;
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      late HostState host;
      owner
        ..mountRoot(Host(const Leaf('first'), (state) => host = state))
        ..onNeedsFlush = () => announced++;
      host.show(
        Node(
          'broken',
          children: [
            _OnBuild(() => owner.fileError(_report('filed'))),
            const Bomb(),
          ],
        ),
      );
      owner.flush();
      expect(_exceptions(owner.errors), ['filed', _stateError('bomb')]);
      announced = 0;
      host.show(const Leaf('good'));
      expect(announced, 1);
      owner.flush();
      expect(owner.needsFlush, isFalse);
    });

    test('a callback assigned after it starts over', () {
      final driven = _Driven()
        ..mark()
        ..flush();
      var announced = 0;
      driven.owner.onNeedsFlush = () => announced++;
      driven.flush();
      expect(announced, 1);
    });

    test('a second one holds back the call for a mark in its build pass, and '
        'one that reports nothing makes it', () {
      var announced = 0;
      var reports = true;
      HostState? beneath;
      late BuildContext above;
      final owner = _CallbackOwner((_) => above.markNeedsRebuild());
      addTearDown(owner.dispose);
      owner
        ..mountRoot(
          _Above((context) {
            above = context;
            if (beneath == null) return;
            // The dirty set is empty here, so this is announced on its edge.
            beneath!.show(const Leaf('next'));
            if (reports) owner.fileError(_report('filed'));
          }, Host(const Leaf('first'), (state) => beneath = state)),
        )
        ..onNeedsFlush = () => announced++;
      int announcedBy(void Function() call) {
        announced = 0;
        call();
        return announced;
      }

      expect(announcedBy(above.markNeedsRebuild), 1);
      // Once in the build pass, and once for what the override marked.
      expect(announcedBy(owner.flush), 2);
      expect(announcedBy(owner.flush), 0);
      expect(owner.needsFlush, isTrue);
      reports = false;
      expect(announcedBy(owner.flush), 1);
      expect(owner.needsFlush, isFalse);
    });

    test('a second flush that throws announces what was marked during it, and '
        'its own error leaves the call, not that of the callback', () {
      var announced = 0;
      var failing = false;
      late HostState host;
      final owner = _CallbackOwner();
      addTearDown(owner.dispose);
      owner
        ..mountRoot(Host(const Leaf('first'), (state) => host = state))
        ..onNeedsFlush = () {
          announced++;
          if (failing) throw StateError('callback');
        };
      Component filing(String name) =>
          _OnBuild(() => owner.fileError(_report(name)));

      host.show(filing('one'));
      owner
        ..onReport = ((_) => host.show(filing('two')))
        ..flush()
        ..onReport = (_) {
          host.show(const Leaf('good'));
          throw StateError('override');
        };
      announced = 0;
      failing = true;
      expect(owner.flush, throwsA(_stateError('override')));
      expect(announced, 1);
      expect(_exceptions(owner.errors), ['one', 'two']);

      // The callback scheduled nothing, so the next mark calls it again.
      failing = false;
      host.show(const Leaf('better'));
      expect(announced, 2);
    });
  });

  group('an override', () {
    test('that throws on the first of two reports receives the second, and '
        'its error leaves the call', () {
      final owner = _CallbackOwner(
        (details) => throw StateError('override ${details.exception}'),
      );
      owner
        ..fileError(_report('one'))
        ..fileError(_report('two'));

      expect(owner.flush, throwsA(_stateError('override one')));
      expect(_exceptions(owner.takeErrors()), ['one', 'two']);
      owner.flush();
      expect(owner.errors, isEmpty);
    });

    test('may call setState, which the next flush builds', () {
      var builds = 0;
      late HostState host;
      final owner = _CallbackOwner((_) => host.show(_OnBuild(() => builds++)));
      addTearDown(owner.dispose);
      owner
        ..mountRoot(Host(const Leaf('first'), (state) => host = state))
        ..fileError(_report('filed'))
        ..flush();

      expect(builds, 0);
      expect(owner.needsFlush, isTrue);
      owner.flush();
      expect(builds, 1);
    });

    test('is announced to the driver when it marks', () {
      var announced = 0;
      late HostState host;
      final owner = _CallbackOwner((_) => host.show(const Leaf('second')));
      addTearDown(owner.dispose);
      owner
        ..mountRoot(Host(const Leaf('first'), (state) => host = state))
        ..onNeedsFlush = (() => announced++)
        ..fileError(_report('filed'))
        ..flush();
      expect(announced, 1);
    });

    // What each entry point says it is doing while it delivers.
    for (final (name, call, running)
        in <(String, void Function(BuildOwner), String)>[
          ('flush', (owner) => owner.flush(), 'a flush is running'),
          (
            'mountRoot',
            (owner) => owner.mountRoot(const Leaf('root')),
            'the root is being mounted',
          ),
          (
            'finalizeTree',
            (owner) => owner.finalizeTree(),
            'dropped elements are being unmounted',
          ),
          (
            'unmountRoot',
            (owner) => owner.unmountRoot(),
            'the tree is being taken down',
          ),
        ]) {
      test('may call neither flush nor unmountRoot in the delivery of $name, '
          'and may call finalizeTree', () {
        late _CallbackOwner owner;
        owner = _CallbackOwner((_) {
          expect(owner.flush, throwsA(_stateError(running)));
          expect(owner.unmountRoot, throwsA(_stateError(running)));
          owner.finalizeTree();
        });
        addTearDown(owner.dispose);
        owner
          ..fileError(_report('one'))
          ..fileError(_report('two'));

        call(owner);
        expect(_exceptions(owner.errors), ['one', 'two']);
      });
    }

    test('receives in the same delivery what is filed during it', () {
      late _CallbackOwner owner;
      owner = _CallbackOwner((details) {
        if (details.exception == 'one') owner.fileError(_report('three'));
      });
      owner
        ..fileError(_report('one'))
        ..fileError(_report('two'))
        ..flush();
      expect(_exceptions(owner.errors), ['one', 'two', 'three']);
    });
  });

  group('finalizeTree', () {
    test('that finds a duplicate GlobalKey reports it once, after what was '
        'filed before', () {
      const key = GlobalValueKey('held');
      const kept = Node('kept', children: [Leaf('a', key: key)]);
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      final root = owner.mountRoot(
        const Node('root', children: [kept, Node('other')]),
      );
      // `kept` is the same instance, so it is not rebuilt and still declares
      // the key that `other` now takes.
      root.update(
        const Node(
          'root',
          children: [
            kept,
            Node('other', children: [Leaf('b', key: key)]),
          ],
        ),
      );
      owner.fileError(_report('filed'));

      owner.finalizeTree();
      expect(_exceptions(owner.takeErrors()), [
        'filed',
        _stateError('Duplicate GlobalKey'),
      ]);
      owner.finalizeTree();
      expect(owner.errors, isEmpty);
    });

    test('that returns early because a build is owed delivers', () {
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      late HostState host;
      owner.mountRoot(Host(const Leaf('first'), (state) => host = state));
      host.show(const Leaf('second'));
      owner
        ..fileError(_report('filed'))
        ..finalizeTree();

      expect(_exceptions(owner.errors), ['filed']);
      expect(owner.needsFlush, isTrue);
    });
  });

  group('unmountRoot', () {
    test('delivers when the tree is down', () {
      final events = <String>[];
      late _CallbackOwner owner;
      owner = _CallbackOwner((_) => events.add('report ${owner.hasRoot}'));
      owner
        ..mountRoot(
          _OnDispose(() {
            owner.fileError(_report('filed'));
            events.add('dispose');
          }),
        )
        ..unmountRoot();
      expect(events, ['dispose', 'report false']);
    });

    test('delivers the error of a disposal and returns', () {
      final owner = RecordingBuildOwner();
      owner.mountRoot(
        _OnDispose(() {
          owner.fileError(_report('filed'));
          throw StateError('dispose');
        }),
      );
      owner.unmountRoot();
      expect(_exceptions(owner.errors), ['filed', _stateError('dispose')]);
      expect(owner.hasRoot, isFalse);
    });
  });

  group('mountRoot', () {
    test('that succeeds delivers when the root is mounted', () {
      final events = <String>[];
      late _CallbackOwner owner;
      owner = _CallbackOwner((_) => events.add('report ${owner.hasRoot}'));
      addTearDown(owner.dispose);
      owner.mountRoot(
        _OnBuild(() {
          owner.fileError(_report('filed'));
          events.add('build');
        }),
      );
      expect(events, ['build', 'report true']);
    });

    test('that throws delivers nothing, then or later', () {
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      expect(
        () => owner.mountRoot(
          Node(
            'root',
            children: [
              _OnBuild(() => owner.fileError(_report('build'))),
              _OnDispose(() => owner.fileError(_report('unwind'))),
              const _InitBomb(),
            ],
          ),
        ),
        throwsA(_stateError('bomb')),
      );
      expect(owner.errors, isEmpty);

      owner
        ..mountRoot(const Leaf('good'))
        ..flush();
      expect(owner.errors, isEmpty);
    });

    test('that unmounts what it dropped keeps its root when a disposal '
        'throws, and delivers the error', () {
      final owner = RecordingBuildOwner();
      addTearDown(owner.dispose);
      late NodeElement dropping;
      final root = owner.mountRoot(
        Node(
          'root',
          children: [
            _Captured(
              (element) => dropping = element,
              children: [
                _OnDispose(() {
                  owner.fileError(_report('filed'));
                  throw StateError('dispose');
                }),
              ],
            ),
            _OnBuild(() => dropping.update(_Captured((_) {}))),
          ],
        ),
      );
      expect(owner.hasRoot, isTrue);
      expect(root.mounted, isTrue);
      expect(_exceptions(owner.takeErrors()), [
        'filed',
        _stateError('dispose'),
      ]);
      owner.flush();
      expect(owner.errors, isEmpty);
    });

    test('that throws keeps what was filed before it', () {
      final owner = RecordingBuildOwner()..fileError(_report('before'));
      expect(
        () => owner.mountRoot(const _InitBomb()),
        throwsA(_stateError('bomb')),
      );
      expect(owner.errors, isEmpty);
      owner.flush();
      expect(_exceptions(owner.errors), ['before']);
    });

    test('whose override throws delivers the reports that are left, takes '
        'the tree down and accepts another root', () {
      final thrownAt = StackTrace.fromString('in the override');
      final error = StateError('override');
      final events = <String>[];
      final owner = _CallbackOwner((details) {
        events.add('report ${details.exception}');
        if (details.exception == 'one') {
          Error.throwWithStackTrace(error, thrownAt);
        }
      });
      addTearDown(owner.dispose);

      Object? caught;
      StackTrace? caughtAt;
      try {
        owner.mountRoot(
          Node(
            'root',
            children: [
              _OnBuild(
                () => owner
                  ..fileError(_report('one'))
                  ..fileError(_report('two')),
              ),
              _OnDispose(() => events.add('dispose')),
            ],
          ),
        );
      } catch (thrown, stackTrace) {
        caught = thrown;
        caughtAt = stackTrace;
      }

      expect(caught, same(error));
      expect(caughtAt.toString(), contains('in the override'));
      expect(events, ['report one', 'report two', 'dispose']);
      expect(owner.hasRoot, isFalse);
      expect(owner.needsFlush, isFalse);

      final root = owner.mountRoot(const Leaf('second'));
      expect(root.mounted, isTrue);
      expect(events, hasLength(3));
    });

    test('whose override throws drops what the take-down throws and '
        'reports', () {
      var disposals = 0;
      final owner = _CallbackOwner((_) => throw StateError('override'));
      expect(
        () => owner.mountRoot(
          Node(
            'root',
            children: [
              _OnBuild(() => owner.fileError(_report('mount'))),
              _OnDispose(() {
                disposals++;
                owner.fileError(_report('take-down'));
                throw StateError('dispose');
              }),
            ],
          ),
        ),
        throwsA(_stateError('override')),
      );
      expect(disposals, 1);
      expect(owner.hasRoot, isFalse);

      owner.flush();
      expect(_exceptions(owner.errors), ['mount']);
    });

    test('whose override mounts more and marks before it throws leaves '
        'nothing mounted', () {
      var disposals = 0;
      late NodeElement root;
      final owner = _CallbackOwner((_) {
        root
          ..update(_Captured((_) {}, children: [_OnDispose(() => disposals++)]))
          ..markNeedsRebuild();
        throw StateError('override');
      })..fileError(_report('filed'));

      expect(
        () => owner.mountRoot(_Captured((element) => root = element)),
        throwsA(_stateError('override')),
      );
      expect(disposals, 1);
      expect(root.mounted, isFalse);
      expect(owner.needsFlush, isFalse);
    });
  });
}
