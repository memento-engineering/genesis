import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../tree_types.dart';

/// Rejects storing the result of a provider read where it outlives the
/// function.
///
/// A provider read is `read` on a `BuildContext`, the `read` that
/// `LocatorMixin` of `state_notifier` gives a notifier, or
/// `Provider.of(context, listen: false)`.
///
/// `read` is for a call made now. A handle that is kept is taken with `watch`,
/// so that it is replaced when its provider changes; one stored from `read`
/// stays the first handle for as long as it is kept. Every `??=` is left to
/// `no_cached_dependency`, which reports one whose read is called on an
/// explicit context or is handed one. Neither rule reports a `??=` from a bare
/// `read<T>()` inside an extension on `BuildContext`, or from a locator read.
class NoStoredReadRule extends AnalysisRule {
  /// The diagnostic reported for a stored `read`.
  static const LintCode code = LintCode(
    'no_stored_read',
    "A value from read is stored in '{0}'.",
    correctionMessage:
        'Take a handle that is kept with watch in didChangeDependencies, or '
        'in the update of a notifier, so that it is replaced when its '
        'provider changes.',
    uniqueName: 'LintCode.no_stored_read',
    severity: DiagnosticSeverity.WARNING,
  );

  /// Creates the rule.
  NoStoredReadRule()
    : super(
        name: 'no_stored_read',
        description: 'Rejects storing a value from the provider read.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    if (context.isInTestDirectory) return;
    final visitor = _StoredReadVisitor(this);
    registry
      ..addAssignmentExpression(this, visitor)
      ..addVariableDeclaration(this, visitor)
      ..addConstructorFieldInitializer(this, visitor);
  }
}

final class _StoredReadVisitor extends SimpleAstVisitor<void> {
  _StoredReadVisitor(this.rule);

  final NoStoredReadRule rule;

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.operator.type != TokenType.EQ) return;
    if (!isDurableWrite(node.leftHandSide, node.writeElement)) return;
    _report(node.rightHandSide, node.leftHandSide.toSource());
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.declaredFragment?.element is! PropertyInducingElement) return;
    _report(node.initializer, node.name.lexeme);
  }

  @override
  void visitConstructorFieldInitializer(ConstructorFieldInitializer node) =>
      _report(node.expression, node.fieldName.name);

  void _report(Expression? value, String target) {
    final read = _storedRead(value);
    if (read == null) return;
    rule.reportAtNode(read, arguments: [target]);
  }
}

/// The name of the provider read whose result [value] is, seen through
/// parentheses, a cast and a null assertion, or null when [value] is anything
/// else.
SimpleIdentifier? _storedRead(Expression? value) => switch (value) {
  MethodInvocation() => providerReadName(value),
  FunctionExpressionInvocation() => providerReadName(value),
  ParenthesizedExpression(:final expression) ||
  AsExpression(:final expression) => _storedRead(expression),
  PostfixExpression(:final operand, :final operator)
      when operator.type == TokenType.BANG =>
    _storedRead(operand),
  _ => null,
};
