/// Conformance reports: detailed mismatches, aggregate summaries and the
/// exception thrown by the `expectMbtConformance` helpers.
library;

import 'itf_value.dart';

/// A single conformance mismatch with full context for failure reports.
///
/// `expected` refers to the independently decoded Quint trace value and
/// `actual` to the implementation's own snapshot or outcome.
final class MbtMismatch {
  /// Model name from the driver.
  final String model;

  /// Display name of the failing trace (usually the file name).
  final String trace;

  /// `0` for an initial state mismatch; `i` for a mismatch on the transition
  /// producing `states[i]`.
  final int step;

  /// The recorded action of the failing state (`"init"` for step 0).
  final String? action;

  /// The `Some` nondet picks recorded for the failing step.
  final Map<String, ItfValue> inputs;

  /// The mismatched state field or nondet pick key, when applicable.
  final String? field;

  /// Rendered expected value or failure description.
  final String? expected;

  /// Rendered actual value or failure description.
  final String? actual;

  /// Trace seed from `"#meta".seed` or the runner's `seed` argument.
  final String? seed;

  MbtMismatch({
    required this.model,
    required this.trace,
    required this.step,
    required this.action,
    Map<String, ItfValue> inputs = const {},
    required this.field,
    required this.expected,
    required this.actual,
    required this.seed,
  }) : inputs = Map.unmodifiable(Map<String, ItfValue>.of(inputs));

  /// Human-readable report block in the documented layout.
  String format() {
    final buffer = StringBuffer()
      ..writeln('Conformance mismatch')
      ..writeln('  model: $model')
      ..writeln('  trace: $trace')
      ..writeln('  step: $step')
      ..writeln('  action: ${action ?? '<unknown>'}')
      ..writeln('  inputs: ${_formatInputs(inputs)}')
      ..writeln('  field: ${field ?? '<none>'}')
      ..writeln('  expected: ${expected ?? '<none>'}')
      ..writeln('  actual: ${actual ?? '<none>'}');
    if (seed != null) {
      buffer.writeln('  seed: $seed');
    }
    return buffer.toString().trimRight();
  }

  @override
  String toString() => format();
}

/// Thrown by the `expectMbtConformance` helpers when a replay campaign did
/// not conform. The message is the full formatted report.
class MbtFailureException implements Exception {
  final String message;

  MbtFailureException(this.message);

  @override
  String toString() => message;
}

/// Aggregate result of a replay campaign.
final class MbtRunSummary {
  /// Number of traces processed.
  final int tracesRun;

  /// Number of transition steps applied and compared successfully.
  final int stepsReplayed;

  /// Recorded action occurrences across all processed trace states,
  /// including `"init"` (the recorded actions of the traces, not only the
  /// successfully replayed ones). Unmodifiable, insertion order.
  final Map<String, int> actionCounts;

  /// One mismatch per failed trace (a failed trace aborts its remaining
  /// steps). Unmodifiable.
  final List<MbtMismatch> mismatches;

  /// Expected actions with zero recorded executions, when coverage was
  /// required. Unmodifiable, sorted.
  final List<String> missingActions;

  /// Whether `requireSteps` was set and no transition step was replayed.
  final bool stepsRequiredButNone;

  MbtRunSummary({
    required this.tracesRun,
    required this.stepsReplayed,
    Map<String, int> actionCounts = const {},
    List<MbtMismatch> mismatches = const [],
    List<String> missingActions = const [],
    this.stepsRequiredButNone = false,
  }) : actionCounts = Map.unmodifiable(Map<String, int>.of(actionCounts)),
       mismatches = List.unmodifiable(List<MbtMismatch>.of(mismatches)),
       missingActions = List.unmodifiable(List<String>.of(missingActions));

  /// Whether the campaign conforms: no mismatches, no missing coverage and
  /// no missing required steps.
  bool get ok =>
      mismatches.isEmpty && missingActions.isEmpty && !stepsRequiredButNone;

  /// Human-readable report with the aggregate counters and all mismatches.
  String format() {
    final buffer = StringBuffer()
      ..writeln('MBT conformance report')
      ..writeln('  traces run: $tracesRun')
      ..writeln('  steps replayed: $stepsReplayed')
      ..writeln('  action counts: ${_formatCounts(actionCounts)}');
    if (mismatches.isEmpty) {
      buffer.writeln('  mismatches: 0');
    } else {
      buffer.writeln('  mismatches: ${mismatches.length}');
      for (final mismatch in mismatches) {
        buffer
          ..writeln(mismatch.format())
          ..writeln();
      }
    }
    if (missingActions.isNotEmpty) {
      buffer.writeln('  missing action coverage: ${missingActions.join(', ')}');
    }
    if (stepsRequiredButNone) {
      buffer.writeln('  0 steps were replayed although steps are required');
    }
    return buffer.toString().trimRight();
  }

  @override
  String toString() => format();
}

String _formatInputs(Map<String, ItfValue> inputs) {
  final body = inputs.entries
      .map((entry) => '${entry.key}: ${entry.value.format()}')
      .join(', ');
  return '{$body}';
}

String _formatCounts(Map<String, int> counts) {
  final entries = counts.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final body = entries.map((entry) => '${entry.key}=${entry.value}').join(', ');
  return '{$body}';
}
