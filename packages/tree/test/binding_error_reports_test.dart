// When a binding delivers the errors filed with its owner, and what an
// override of reportError may do in a frame. The owner's side is in
// error_reports_test.dart.
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import 'src/recording_build_owner.dart';
import 'src/recording_painter.dart';

/// Shows a field of the value it was last given, and calls [onBuild] in each
/// build.
class _Value extends StatefulComponent {
  const _Value(this.scene);

  final _Scene scene;

  @override
  State<_Value> createState() => _ValueState();
}

class _ValueState extends State<_Value> {
  int _value = 0;

  @override
  void initState() => component.scene._state = this;

  @override
  Component build(BuildContext context) {
    component.scene
      ..builds += 1
      ..onBuild?.call();
    return Field('value', _value);
  }

  @override
  void dispose() => component.scene.onDispose?.call();
}

/// One document under a binding, on an owner that records and then calls
/// [onReport].
class _Scene extends RecordingBuildOwner {
  _Scene() {
    addTearDown(() {
      onReport = onDispose = null;
      binding.dispose();
    });
  }

  late final TreeBinding binding = TreeBinding(owner: this);
  final events = <String>[];
  int builds = 0;
  void Function()? onBuild;
  void Function()? onPaint;
  void Function()? onDispose;
  void Function()? onReport;
  late _ValueState _state;

  late final Component root = Document(
    painter: RecordingPainter((_) {
      events.add('paint');
      onPaint?.call();
    }),
    child: _Value(this),
  );

  /// Mounts [root], runs its first frame and forgets what was recorded.
  void attach() {
    binding.attachRoot(root);
    events.clear();
    builds = 0;
  }

  /// Changes the value that is shown, which asks for a frame.
  void change() => _state.setState(() => _state._value++);

  /// Files a report that is told apart by [name].
  void file(String name) => fileError(TreeErrorDetails(exception: name));

  /// The exceptions reported since the last call.
  List<Object> takeExceptions() => [
    for (final report in takeErrors()) report.exception,
  ];

  @override
  void reportError(TreeErrorDetails details) {
    super.reportError(details);
    events.add('report');
    onReport?.call();
  }
}

/// Builds what [builder] returns.
class _Build extends StatelessComponent {
  const _Build(this.builder);

  final Component Function(BuildContext context) builder;

  @override
  Component build(BuildContext context) => builder(context);
}

class _Count extends StateNotifier<int> {
  _Count() : super(0);

  void add() => state++;
}

Matcher _stateError(String message) => isA<StateError>().having(
  (error) => error.message,
  'message',
  contains(message),
);

/// What [call] throws, or null.
Object? _errorOf(void Function() call) {
  try {
    call();
  } catch (error) {
    return error;
  }
  return null;
}

void main() {
  group('a pump', () {
    test('delivers what its build step filed after its paint step', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.events.add('build');
          scene.file('filed');
        }
        ..change()
        ..binding.pump();
      expect(scene.events, ['build', 'paint', 'report']);
      expect(scene.takeExceptions(), ['filed']);
    });

    for (final overrideThrows in [false, true]) {
      test(
        'whose painter throws delivers once and throws the error of the '
        'painter${overrideThrows ? ', and not that of an override' : ''}',
        () {
          final scene = _Scene()..attach();
          scene
            ..onBuild = (() => scene.file('filed'))
            ..onPaint = (() => throw StateError('painter'))
            ..change();
          if (overrideThrows) {
            scene.onReport = () => throw StateError('override');
          }
          expect(scene.binding.pump, throwsA(_stateError('painter')));
          expect(scene.events, ['paint', 'report']);
          expect(scene.takeExceptions(), ['filed']);
        },
      );
    }

    test('whose build throws delivers once, when the frame is over', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.file('filed');
          // Runs in the frame, after the flush that throws.
          scene.binding.deferMark(() => scene.events.add('after the flush'));
          throw StateError('build');
        }
        ..change();
      expect(scene.binding.pump, throwsA(_stateError('build')));
      expect(scene.events, ['after the flush', 'report']);
      expect(scene.takeExceptions(), ['filed']);

      scene
        ..onBuild = null
        ..binding.pump();
      expect(scene.errors, isEmpty);
    });

    test('that a build is refused leaves the reports in place', () {
      final scene = _Scene()..attach();
      scene
        ..onBuild = () {
          scene.file('filed');
          expect(scene.binding.pump, throwsStateError);
          expect(scene.binding.detachRoot, throwsStateError);
          expect(scene.flush, throwsStateError);
          expect(scene.errors, isEmpty);
        }
        ..change()
        ..binding.pump();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('delivers again on its own in the frame a mark schedules', () async {
      final scene = _Scene()..attach();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..change();
      await pumpEventQueue();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('leaves the owner free to deliver outside a frame', () {
      final scene = _Scene()
        ..attach()
        ..file('filed')
        ..finalizeTree();
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  group('an override in a pump', () {
    test('that calls setState and returns gets one further frame', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = scene.change
        ..file('filed')
        ..binding.pump();
      expect(scene.builds, 0);
      await pumpEventQueue();
      expect(scene.builds, 1);
      expect(scene.events, ['report', 'paint']);
    });

    test('that calls setState and throws gets none, and the next pump builds '
        'the element', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          scene.change();
          throw StateError('override');
        }
        ..file('filed');
      expect(scene.binding.pump, throwsA(_stateError('override')));
      await pumpEventQueue();
      expect(scene.builds, 0);

      scene.binding.pump();
      expect(scene.builds, 1);
    });

    test('that threw leaves the next setState to schedule a frame', () async {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          scene.change();
          throw StateError('override');
        }
        ..file('filed');
      expect(scene.binding.pump, throwsA(_stateError('override')));

      scene.change();
      await pumpEventQueue();
      expect(scene.builds, 1);
    });

    for (final throws in [false, true]) {
      test(
        'that writes a notifier and ${throws ? 'throws gets no frame, and '
                  'the next pump builds what it marked' : 'returns gets one '
                  'further frame'}',
        () async {
          final count = _Count();
          var builds = 0;
          final scene = _Scene();
          scene.binding.attachRoot(
            StateNotifierProvider<_Count, int>.value(
              value: count,
              child: _Build((context) {
                builds++;
                context.watch<int>();
                return scene.root;
              }),
            ),
          );
          builds = 0;
          scene
            ..onReport = () {
              count.add();
              if (throws) throw StateError('override');
            }
            ..file('filed');
          if (throws) {
            expect(scene.binding.pump, throwsA(_stateError('override')));
          } else {
            scene.binding.pump();
          }
          await pumpEventQueue();
          expect(builds, throws ? 0 : 1);
          scene.binding.pump();
          expect(builds, 1);
        },
      );
    }

    test('may not call pump in a delivery outside a frame either', () {
      final scene = _Scene()..attach();
      Object? refusal;
      scene
        ..onReport = (() => refusal = _errorOf(scene.binding.pump))
        ..file('filed')
        ..finalizeTree();
      expect(refusal, _stateError('a caught error is being reported'));
    });

    test('may call neither pump nor flush', () {
      final scene = _Scene()..attach();
      scene
        ..onReport = () {
          expect(scene.binding.pump, throwsA(_stateError('a frame is')));
          expect(scene.binding.dispose, throwsA(_stateError('a frame is')));
          expect(scene.flush, throwsA(_stateError('a frame is')));
        }
        ..file('filed')
        ..binding.pump();
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  group('attachRoot', () {
    test('delivers what the mount filed once, after the first paint', () {
      final scene = _Scene();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..binding.attachRoot(scene.root);
      expect(scene.events, ['paint', 'report']);
      expect(scene.takeExceptions(), ['filed']);
      scene.binding.pump();
      expect(scene.errors, isEmpty);
    });

    test('whose mount throws delivers nothing, then or later', () {
      final scene = _Scene();
      scene.onBuild = () {
        scene.file('filed');
        throw StateError('build');
      };
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('build')),
      );
      expect(scene.binding.rootElement, isNull);
      scene
        ..onBuild = null
        ..binding.attachRoot(scene.root);
      expect(scene.errors, isEmpty);
    });

    test('whose mount throws leaves the owner free to deliver', () {
      final scene = _Scene()..onBuild = (() => throw StateError('build'));
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('build')),
      );
      scene
        ..file('filed')
        ..flush();
      expect(scene.takeExceptions(), ['filed']);
    });

    test('whose override throws keeps the root attached', () {
      final scene = _Scene();
      scene
        ..onBuild = (() => scene.file('filed'))
        ..onReport = (() => throw StateError('override'));
      expect(
        () => scene.binding.attachRoot(scene.root),
        throwsA(_stateError('override')),
      );
      expect(scene.binding.rootElement, isNotNull);
      expect(scene.takeExceptions(), ['filed']);
    });
  });

  for (final (name, call) in <(String, void Function(TreeBinding))>[
    ('detachRoot', (binding) => binding.detachRoot()),
    ('dispose', (binding) => binding.dispose()),
  ]) {
    group(name, () {
      for (final (throws, overrideThrows) in [
        (false, false),
        (true, false),
        (true, true),
      ]) {
        test('delivers once, when the tree is down'
            '${throws ? ', with the error of a disposal' : ''}'
            '${overrideThrows ? ', and throws that of an override' : ''}', () {
          final scene = _Scene()..attach();
          // Checked outside the override, whose errors may be dropped.
          final seen = <Object?>[];
          scene
            ..onDispose = () {
              scene.file('filed');
              if (throws) throw StateError('dispose');
            }
            ..onReport = () {
              seen
                ..add(scene.binding.rootElement)
                ..add(scene.hasRoot)
                ..add(_errorOf(scene.binding.pump))
                ..add(_errorOf(scene.flush));
              if (overrideThrows) throw StateError('override');
            };
          if (overrideThrows) {
            expect(() => call(scene.binding), throwsA(_stateError('override')));
          } else {
            call(scene.binding);
          }
          expect(seen, [
            for (var reports = throws ? 2 : 1; reports > 0; reports--) ...[
              isNull,
              isFalse,
              isStateError,
              _stateError('the tree is being taken down'),
            ],
          ]);
          expect(scene.takeExceptions(), [
            'filed',
            if (throws) _stateError('dispose'),
          ]);
          call(scene.binding);
          expect(scene.errors, isEmpty);
        });
      }

      test('delivers what the owner holds when no root is attached', () {
        final scene = _Scene();
        call(scene.binding..owner.fileError(_filed));
        expect(scene.takeExceptions(), ['filed']);
      });

      test('throws the error of an override, and the owner can be driven '
          'again', () {
        final scene = _Scene()..attach();
        scene
          ..onReport = (() => throw StateError('override'))
          ..file('one')
          ..file('two');
        expect(() => call(scene.binding), throwsA(_stateError('override')));
        expect(scene.takeExceptions(), ['one', 'two']);

        scene
          ..onReport = null
          ..file('three')
          ..flush();
        expect(scene.takeExceptions(), ['three']);
      });
    });
  }

  test('dispose has given the callback back when it delivers', () {
    final scene = _Scene()..attach();
    scene
      ..onReport = (() => expect(scene.onNeedsFlush, isNull))
      ..file('filed')
      ..binding.dispose();
    expect(scene.takeExceptions(), ['filed']);
  });

  test('a disposed binding leaves the reports of the next one alone', () {
    final scene = _Scene()..attach();
    final first = scene.binding..dispose();
    final second = TreeBinding(owner: scene);
    addTearDown(second.dispose);
    scene.onPaint = () {
      scene.file('filed');
      first.detachRoot();
      expect(scene.errors, isEmpty);
    };
    second.attachRoot(scene.root);
    expect(scene.takeExceptions(), ['filed']);
  });
}

const _filed = TreeErrorDetails(exception: 'filed');
