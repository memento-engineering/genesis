// Test fixtures for the consent action router.
//
// Tests take the real Node/Field of genesis_tree's data renderer rather than
// inventing a vocabulary. The one thing it does not ship is a *stateful,
// actionable* component, so this file adds [Counter] — a StatefulComponent
// whose [CounterState] implements genesis_consent's
// [Actionable] seam (the spike-5 CounterButton, productionized against the
// as-built packages). It is the target the enforce/reject hit-test acts on.
//
// consent_fixture.g.dart (generated) binds `counter` -> [Counter] here, and
// `node`/`field` -> the data components.
import 'package:genesis_consent/genesis_consent.dart';
import 'package:genesis_tree/data.dart';
import 'package:genesis_tree/genesis_tree.dart';

/// Build-invocation counts keyed by counter label — the proof that ENFORCE
/// invalidates exactly the target subtree (ADR-0005 Decision 4). Reset per
/// test; incremented once per [CounterState.build].
final Map<String, int> consentFixtureBuildCounts = {};

/// A stateful integer counter leaf bound to catalog type `counter`.
///
/// A wire leaf (the catalog declares no children) that internally builds a
/// `Field` reflecting its live count — so the rendered projection
/// shows the count and a re-render is observable.
class Counter extends StatefulComponent {
  /// Creates a counter labelled [label], counting from [start].
  const Counter(this.label, {this.start = 0, super.key});

  /// Display label; also the build-count key.
  final String label;

  /// Initial count at mount.
  final int start;

  @override
  CounterState createState() => CounterState();

  @override
  CounterElement createElement() => CounterElement(this);
}

/// The actionable element — the spike-5 "seam on elements": it implements
/// [Actionable] and forwards to its [CounterState], so consent reaches the
/// action seam via `element is Actionable` and never touches `.state` (which is
/// `@protected`). The element is a `StatefulElement` subclass, so its
/// own `state` access is legitimate.
class CounterElement extends StatefulElement implements Actionable {
  /// Creates the actionable element for [component].
  CounterElement(Counter super.component);

  CounterState get _state => state as CounterState;

  @override
  void validateAction(String name, Map<String, Object?> payload) =>
      _state.validateAction(name, payload);

  @override
  ActionChange applyAction(String name, Map<String, Object?> payload) =>
      _state.applyAction(name, payload);
}

/// Live state for a [Counter]: holds the count, re-renders it as a `Field`,
/// and honors the `press` / `set` affordances through [Actionable].
class CounterState extends State<Counter> implements Actionable {
  int _count = 0;

  /// The current live count. Exposed so tests can read live state directly.
  int get count => _count;

  @override
  void initState() {
    super.initState();
    _count = component.start;
  }

  @override
  Component build(BuildContext context) {
    consentFixtureBuildCounts.update(
      component.label,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    // Render the live count as a data leaf.
    return Field(component.label, '$_count');
  }

  // --- Actionable (ADR-0005 Decisions 2 gate 3 and 4) ---

  @override
  void validateAction(String name, Map<String, Object?> payload) {
    switch (name) {
      case 'press':
        final amount = payload['amount'];
        if (amount != null && amount is! int) {
          throw const ActionPayloadException(
            '"amount" must be an integer when present',
          );
        }
      case 'set':
        final value = payload['value'];
        if (value is! int) {
          throw const ActionPayloadException(
            '"value" is required and must be an integer',
          );
        }
      default:
        // Gate 2 guarantees only catalog-declared actions reach here.
        throw StateError('counter received undeclared action "$name"');
    }
  }

  @override
  ActionChange applyAction(String name, Map<String, Object?> payload) {
    final from = _count;
    switch (name) {
      case 'press':
        final amount = (payload['amount'] as int?) ?? 1;
        setState(() => _count += amount);
      case 'set':
        final value = payload['value']! as int;
        setState(() => _count = value);
      default:
        throw StateError('counter received undeclared action "$name"');
    }
    return ActionChange(from: from, to: _count);
  }
}
