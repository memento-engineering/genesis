// An error the tree reports to the console's owner reaches the model as a
// thrown one does, and the REPL prints it the same way.
import 'dart:async';
import 'dart:io';

import 'package:genai_primitives/genai_primitives.dart';
import 'package:genesis_console/genesis_console.dart';
import 'package:genesis_tree/genesis_tree.dart';
import 'package:test/test.dart';

import '../bin/console.dart' as repl;

/// Answers each round with the next of [_replies] and records what it was
/// sent.
class _FakeLlmClient implements LlmClient {
  _FakeLlmClient(this._replies);

  final List<ChatMessage> _replies;
  final List<List<ChatMessage>> received = [];

  @override
  Future<ChatMessage> chat(
    List<ChatMessage> messages, {
    required ToolDefinition tool,
  }) async {
    received.add(List.of(messages));
    return _replies[received.length - 1];
  }
}

/// Runs [onFrame] when a frame is painted into it.
class _FrameSink implements Sink<List<int>> {
  void Function()? onFrame;

  @override
  void add(List<int> data) => onFrame?.call();

  @override
  void close() {}
}

/// Throws [throwOnce] at the end of the next finalize, so that the error
/// leaves the frame.
class _ThrowingOwner extends ConsoleBuildOwner {
  Object? throwOnce;

  @override
  void finalizeTree() {
    super.finalizeTree();
    final error = throwOnce;
    throwOnce = null;
    if (error != null) throw error;
  }
}

/// Keeps the lines written to it.
class _FakeStdout implements Stdout {
  final StringBuffer written = StringBuffer();

  @override
  void writeln([Object? object = '']) => written.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What follows the errors in a tool result.
const _advice =
    'Fix the arguments and call render again. Remember: a flat array; '
    'integers are JSON numbers; the top container is a box with id "content".';

ChatMessage _render(String label) => ChatMessage.model(
  '',
  parts: [
    ToolPart.call(
      callId: 'call_0',
      toolName: 'render',
      arguments: {
        'components': [
          {
            'id': 'content',
            'component': 'box',
            'title': 'Demo',
            'children': ['c1'],
          },
          {'id': 'c1', 'component': 'counter', 'label': label, 'start': 3},
        ],
      },
    ),
  ],
);

/// The text of every tool result in [messages], in order.
List<Object?> _results(List<ChatMessage> messages) => [
  for (final message in messages)
    for (final result in message.toolResults) result.result,
];

void main() {
  late _FrameSink sink;
  late _ThrowingOwner owner;
  late Console console;

  setUp(() async {
    sink = _FrameSink();
    owner = _ThrowingOwner();
    console = await Console.create(sink: sink, owner: owner);
  });

  Agent agentWith(_FakeLlmClient llm, {int maxRounds = 3}) => Agent(
    console: console,
    llm: llm,
    tool: ToolDefinition(name: 'render', description: 'render tool'),
    maxRounds: maxRounds,
  );

  /// Has the next frame report [exceptions], and only that one.
  void reportInNextFrame(List<Object> exceptions, {Object? thenThrow}) {
    sink.onFrame = () {
      sink.onFrame = null;
      for (final exception in exceptions) {
        owner.reportError(TreeErrorDetails(exception: exception));
      }
      if (thenThrow != null) throw thenThrow;
    };
  }

  test('a report in a mount is fed back to the model', () async {
    final llm = _FakeLlmClient([_render('Apples'), _render('Pears')]);
    reportInNextFrame([StateError('in the mount')]);

    expect(await agentWith(llm).ask('show'), isA<AgentRendered>());
    expect(_results(llm.received[1]), [
      'ERROR: Bad state: in the mount\n$_advice',
    ]);
    expect(console.snapshot(), contains('Pears: 3'));
  });

  test('a report in an apply is fed back to the model', () async {
    final llm = _FakeLlmClient([
      _render('Apples'),
      _render('Pears'),
      _render('Plums'),
    ]);
    final agent = agentWith(llm);
    expect(await agent.ask('show'), isA<AgentRendered>());

    reportInNextFrame([const FormatException('in the apply')]);
    expect(await agent.ask('relabel'), isA<AgentRendered>());
    expect(llm.received, hasLength(3));
    expect(_results(llm.received[1]), isEmpty);
    expect(_results(llm.received[2]), ['ERROR: in the apply\n$_advice']);
    expect(console.snapshot(), contains('Plums: 3'));
  });

  test('a sink that throws in the mount feeds back both reports, in the order '
      'they were filed', () async {
    final llm = _FakeLlmClient([
      _render('Apples'),
      ChatMessage.model('I give up.'),
    ]);
    reportInNextFrame(['reported'], thenThrow: StateError('thrown'));

    expect(await agentWith(llm).ask('show'), isA<AgentSaid>());
    expect(_results(llm.received[1]), [
      'ERROR: reported\nERROR: Bad state: thrown\n$_advice',
    ]);
  });

  test('an apply that throws feeds back its error and then the report of the '
      'frames that follow it, in one result', () async {
    final llm = _FakeLlmClient([
      _render('Apples'),
      _render('Pears'),
      ChatMessage.model('I give up.'),
    ]);
    final agent = agentWith(llm);
    expect(await agent.ask('show'), isA<AgentRendered>());

    sink.onFrame = () {
      // The press asks for a second frame. The error has left the apply by then.
      reportInNextFrame(['reported']);
      unawaited(
        console.route(
          ActionEvent(
            name: 'press',
            surfaceId: console.surfaceId!,
            sourceComponentId: 'c1',
            payload: const {},
          ),
        ),
      );
    };
    owner.throwOnce = StateError('thrown');
    expect(await agent.ask('relabel'), isA<AgentSaid>());
    expect(_results(llm.received[2]), [
      'ERROR: Bad state: thrown\nERROR: reported\n$_advice',
    ]);
    expect(console.takeErrors(), isEmpty);
  });

  test('a report that waited before a render is no error of it, and still '
      'waits after it', () async {
    final llm = _FakeLlmClient([_render('Apples')]);
    owner.reportError(const TreeErrorDetails(exception: 'earlier'));

    expect(await agentWith(llm).ask('show'), isA<AgentRendered>());
    expect(llm.received, hasLength(1));
    expect(console.takeErrors().single.exception, 'earlier');
  });

  test('a round feeds back its own report and leaves an earlier one', () async {
    final llm = _FakeLlmClient([_render('Apples'), _render('Pears')]);
    owner.reportError(const TreeErrorDetails(exception: 'earlier'));
    reportInNextFrame(['own']);

    expect(await agentWith(llm).ask('show'), isA<AgentRendered>());
    expect(_results(llm.received[1]), ['ERROR: own\n$_advice']);
    expect(console.takeErrors().single.exception, 'earlier');
  });

  test('two reports in one round are fed back in one result', () async {
    final llm = _FakeLlmClient([_render('Apples'), _render('Pears')]);
    reportInNextFrame(['one', 'two']);

    expect(await agentWith(llm).ask('show'), isA<AgentRendered>());
    expect(_results(llm.received[1]), ['ERROR: one\nERROR: two\n$_advice']);
  });

  test('a round without a report renders', () async {
    final llm = _FakeLlmClient([_render('Apples')]);
    expect(
      await agentWith(llm).ask('show'),
      isA<AgentRendered>().having(
        (outcome) => outcome.summary,
        'summary',
        'rendered 2 components',
      ),
    );
    expect(llm.received, hasLength(1));
  });

  test('a report in the last round is the error of a failed ask', () async {
    final llm = _FakeLlmClient([_render('Apples')]);
    reportInNextFrame(['one', 'two']);
    expect(
      await agentWith(llm, maxRounds: 1).ask('show'),
      isA<AgentFailed>().having(
        (outcome) => outcome.error,
        'error',
        'one\ntwo',
      ),
    );
    expect(console.takeErrors(), isEmpty);
  });

  test('takeErrors returns each report once', () {
    owner.reportError(const TreeErrorDetails(exception: 'one'));
    expect(console.takeErrors().single.exception, 'one');
    expect(console.takeErrors(), isEmpty);
  });

  test('writeErrorsTo writes a line for each report, as for a thrown error, '
      'and takes them', () {
    owner
      ..reportError(
        TreeErrorDetails(
          exception: StateError('one'),
          stack: StackTrace.current,
          context: 'building Counter',
        ),
      )
      ..reportError(
        TreeErrorDetails(
          exception: 'two',
          stack: StackTrace.current,
          context: 'building Panel',
          elements: const ['Panel#2'],
        ),
      );
    final out = StringBuffer();
    console.writeErrorsTo(out);
    expect(out.toString(), 'error: Bad state: one\nerror: two\n');

    final again = StringBuffer();
    console.writeErrorsTo(again);
    expect(again.toString(), isEmpty);
  });

  test(
    'the REPL prints what waits on the owner after a command, once',
    () async {
      final directory = Directory.systemTemp.createTempSync('genesis_console');
      addTearDown(() => directory.deleteSync(recursive: true));
      final script = File('${directory.path}/script')
        ..writeAsStringSync('tree\ntree\n');
      // The REPL makes a console of its own, and an owner has one.
      final owner = ConsoleBuildOwner()
        ..reportError(TreeErrorDetails(exception: StateError('reported')));
      final out = _FakeStdout();

      await IOOverrides.runZoned(
        () => repl.main(['--script', script.path], owner: owner),
        stdout: () => out,
      );
      expect(
        out.written.toString(),
        '\n\$ tree\n(nothing mounted)\nerror: Bad state: reported\n'
        '\n\$ tree\n(nothing mounted)\n',
      );
    },
  );
}
