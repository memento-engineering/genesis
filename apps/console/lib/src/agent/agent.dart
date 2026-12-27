import 'package:genai_primitives/genai_primitives.dart';

import '../console.dart';
import 'coerce.dart';
import 'llm_client.dart';

/// The outcome of an [Agent.ask] turn.
sealed class AgentOutcome {
  const AgentOutcome();
}

/// The model rendered/updated the surface; [summary] describes what.
class AgentRendered extends AgentOutcome {
  /// Creates a rendered outcome.
  const AgentRendered(this.summary);

  /// A short description of what was rendered.
  final String summary;
}

/// The model replied with text instead of rendering.
class AgentSaid extends AgentOutcome {
  /// Creates a text outcome.
  const AgentSaid(this.text);

  /// The model's text.
  final String text;
}

/// The model could not produce a valid render after [attempts] rounds.
class AgentFailed extends AgentOutcome {
  /// Creates a failure outcome.
  const AgentFailed(this.error, this.attempts);

  /// The last error fed back to the model.
  final String error;

  /// How many rounds were attempted.
  final int attempts;
}

/// Drives a [Console] from natural-language prompts via an [LlmClient].
///
/// Each [ask] runs a bounded self-correction loop: the model is asked to call
/// the `render` tool; its arguments are coerced into a valid `updateComponents`
/// message and applied; any coerce/validate failure, and any error the tree
/// reported while it took the message, is fed back as a tool result so the
/// model can fix it on the next round. An error that was reported before the
/// message was applied is left on the console.
class Agent {
  /// Creates an agent driving [console] via [llm] with the given render [tool].
  Agent({
    required Console console,
    required LlmClient llm,
    required ToolDefinition tool,
    int maxRounds = 3,
  }) : _console = console,
       _llm = llm,
       _tool = tool,
       _maxRounds = maxRounds;

  final Console _console;
  final LlmClient _llm;
  final ToolDefinition _tool;
  final int _maxRounds;

  /// Asks the model to render/update the screen for [prompt].
  Future<AgentOutcome> ask(String prompt) async {
    final messages = <ChatMessage>[ChatMessage.system(_systemPrompt)];
    final mounted = _console.surfaceId != null;
    messages.add(
      ChatMessage.user(
        mounted ? '$prompt\n\nCurrent screen:\n${_console.snapshot()}' : prompt,
      ),
    );

    var lastError = 'the model did not produce a valid render';
    for (var round = 0; round < _maxRounds; round++) {
      final reply = await _llm.chat(messages, tool: _tool);
      if (!reply.hasToolCalls) {
        return AgentSaid(reply.text);
      }
      final call = reply.toolCalls.first;
      if (call.toolName != 'render') {
        // Only one tool is offered; an off-name call is a model error.
        lastError = 'unknown tool "${call.toolName}" — call the "render" tool';
        _feedBack(messages, call, lastError);
      } else {
        String? rendered;
        final errors = <Object>[];
        // What an earlier action left is no error of this render. It stays
        // on the console for whoever takes it next.
        final waiting = _console.errorCount;
        try {
          final message = toUpdateComponents(call.arguments ?? const {});
          await _console.loadOrApply(message);
          final components =
              (message['updateComponents']!
                      as Map<String, Object?>)['components']!
                  as List<Object?>;
          // Subtract the synthesised screen root from the count.
          final n = components.length - 1;
          rendered = 'rendered $n component${n == 1 ? '' : 's'}';
        } on Object catch (error) {
          errors.add(error);
        }
        // The tree reports an error it caught, and the call then returns.
        errors.addAll(
          _console
              .takeErrors(skip: waiting)
              .map((details) => details.exception),
        );
        if (rendered != null && errors.isEmpty) return AgentRendered(rendered);
        final texts = [
          for (final error in errors)
            error is FormatException ? error.message : error.toString(),
        ];
        lastError = texts.join('\n');
        // One result for all of them: a tool call gets one tool result.
        _feedBack(
          messages,
          call,
          '${texts.map((text) => 'ERROR: $text').join('\n')}\n'
          'Fix the arguments and call render again. '
          'Remember: a flat array; integers are JSON numbers; the top '
          'container is a box with id "content".',
        );
      }
    }
    return AgentFailed(lastError, _maxRounds);
  }

  /// Replays the assistant's tool [call] and appends a tool result carrying
  /// [content] — a valid tool-call/tool-result sequence the model can act on
  /// (the assistant call MUST precede its result; an orphan result is invalid).
  void _feedBack(List<ChatMessage> messages, ToolPart call, String content) {
    messages
      ..add(ChatMessage.model('', parts: [call]))
      ..add(
        ChatMessage.user(
          '',
          parts: [
            ToolPart.result(
              callId: call.callId,
              toolName: call.toolName,
              result: content,
            ),
          ],
        ),
      );
  }

  static const String _systemPrompt = '''
You drive a terminal UI by calling the `render` tool. ALWAYS call `render` — never reply with prose.
Emit a FLAT array of components (an adjacency list); a container lists its children by id.
Component types:
- "box": a titled container. Props: title (string), children (array of ids).
- "counter": an interactive counter. Props: label (string), start (integer). Affords the press and set actions.
- "text": a line of text. Props: content (string).
Rules:
- Your top-level container MUST be a box with id "content". Do NOT emit a component with id "root" — the host adds it.
- Every id must be unique and stable; re-emit the same id to update a component in place.
- Integers (e.g. start) MUST be JSON numbers, never strings.
- Emit the WHOLE component tree every time; the client reconciles by id.''';
}
