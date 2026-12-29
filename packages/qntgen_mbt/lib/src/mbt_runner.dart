/// The generic MBT replay runner.
///
/// Responsibilities (see docs/DESIGN.md section 7 and ir/SEMANTICS.md):
///
/// 1. Enumerate trace files deterministically and decode them strictly.
/// 2. Initialize the implementation independently per trace and compare its
///    snapshot with `states[0]`.
/// 3. Build the recorded action of each step (`mbt::actionTaken` and `Some`
///    `mbt::nondetPicks`) and hand it to the driver's `decodeEvent`.
/// 4. Apply the event to the previous ACTUAL state and require
///    [ReplayApplied]; a [ReplayRejected] step that Quint accepted is a
///    conformance mismatch.
/// 5. Compare the implementation snapshot with the decoded trace state using
///    the exact `ReplayDriver.stateKeys` and structural equality for every
///    field.
/// 6. Report mismatches with model, trace, step, action, inputs, field,
///    expected, actual and seed, plus aggregate counters and action coverage.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'generated/mbt_campaign.g.dart';
import 'itf_decoder.dart';
import 'itf_value.dart';
import 'mbt_report.dart';
import 'replay_driver.dart';

/// A decoded trace with the display name used in reports (usually the file
/// name).
final class NamedTrace {
  final String name;
  final ItfTrace trace;

  const NamedTrace(this.name, this.trace);

  @override
  String toString() => 'NamedTrace($name)';
}

/// Replays ITF traces through a [ReplayDriver] and reports conformance.
final class MbtRunner {
  const MbtRunner();

  /// Enumerates `*.itf.json` files directly inside [dir] (non-recursive),
  /// sorts them deterministically by path, decodes each one strictly and
  /// replays them.
  ///
  /// Throws [MbtFailureException] when the directory does not exist or does
  /// not contain any `.itf.json` file, and [ItfDecodeException] when a trace
  /// file cannot be decoded (the file name is included in the message).
  MbtRunSummary replayDirectory<S, E>(
    Directory dir,
    ReplayDriver<S, E> driver, {
    Set<String>? expectedActions,
    bool requireCoverage = false,
    bool requireSteps = false,
    String? seed,
  }) {
    if (!dir.existsSync()) {
      throw MbtFailureException('trace directory does not exist: ${dir.path}');
    }
    final files =
        dir
            .listSync(followLinks: false)
            .whereType<File>()
            .where((file) => file.path.endsWith('.itf.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) {
      throw MbtFailureException(
        'no .itf.json trace files found in ${dir.path}',
      );
    }
    final traces = <NamedTrace>[];
    for (final file in files) {
      final name = p.basename(file.path);
      final ItfTrace trace;
      try {
        trace = decodeItfTraceJson(file.readAsStringSync());
      } on ItfDecodeException catch (error) {
        throw ItfDecodeException('trace file "$name": ${error.message}');
      }
      traces.add(NamedTrace(name, trace));
    }
    return replayTraces(
      traces,
      driver,
      expectedActions: expectedActions,
      requireCoverage: requireCoverage,
      requireSteps: requireSteps,
      seed: seed,
    );
  }

  /// Replays [traces] through [driver] and returns the aggregate summary.
  ///
  /// Each trace is replayed independently from [ReplayDriver.initial]. A
  /// failing trace aborts its own remaining steps but the campaign continues
  /// with the other traces.
  ///
  /// Throws [MbtFailureException] when [traces] is empty: a campaign without
  /// traces must not succeed.
  MbtRunSummary replayTraces<S, E>(
    List<NamedTrace> traces,
    ReplayDriver<S, E> driver, {
    Set<String>? expectedActions,
    bool requireCoverage = false,
    bool requireSteps = false,
    String? seed,
  }) {
    if (traces.isEmpty) {
      throw MbtFailureException('no traces to replay: the trace list is empty');
    }
    if (requireCoverage && expectedActions == null) {
      throw ArgumentError.value(
        expectedActions,
        'expectedActions',
        'expectedActions must be provided when requireCoverage is true',
      );
    }

    final mismatches = <MbtMismatch>[];
    final actionCounts = <String, int>{};
    const campaignMachine = MbtCampaignMachine();
    var campaignState = _reduceCampaign(
      campaignMachine,
      campaignMachine.initial(),
      StartCampaign(nTraces: BigInt.from(traces.length)),
    );

    for (final named in traces) {
      final trace = named.trace;
      final effectiveSeed = trace.seed ?? seed;
      campaignState = _reduceCampaign(
        campaignMachine,
        campaignState,
        const BeginTrace(),
      );
      final mismatchesBeforeTrace = mismatches.length;

      if (trace.states.isEmpty) {
        mismatches.add(
          MbtMismatch(
            model: driver.modelName,
            trace: named.name,
            step: 0,
            action: null,
            inputs: const {},
            field: null,
            expected: 'a trace with at least one state',
            actual: 'trace has no states',
            seed: effectiveSeed,
          ),
        );
        campaignState = _reduceCampaign(
          campaignMachine,
          campaignState,
          const RecordMismatch(),
        );
        continue;
      }

      // Initial state: verify actionTaken == 'init', then driver.initial() -> snapshot vs states[0].
      final initState = trace.states[0];
      if (initState.actionTaken != 'init') {
        mismatches.add(
          MbtMismatch(
            model: driver.modelName,
            trace: named.name,
            step: 0,
            action: initState.actionTaken,
            inputs: _somePicks(initState.nondetPicks),
            field: null,
            expected: 'states[0] with actionTaken == "init"',
            actual: 'actionTaken == "${initState.actionTaken}"',
            seed: effectiveSeed,
          ),
        );
        campaignState = _reduceCampaign(
          campaignMachine,
          campaignState,
          const RecordMismatch(),
        );
        continue;
      }

      for (final state in trace.states) {
        actionCounts.update(
          state.actionTaken,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }

      var traceOk = true;
      S? actual;

      final initInputs = _somePicks(initState.nondetPicks);
      try {
        final state = driver.initial();
        final snapshot = driver.snapshot(state);
        final mismatch = _compareState(
          model: driver.modelName,
          stateKeys: driver.stateKeys,
          traceName: named.name,
          step: 0,
          action: initState.actionTaken,
          inputs: initInputs,
          expected: initState.fields,
          actual: snapshot,
          seed: effectiveSeed,
        );
        if (mismatch != null) {
          mismatches.add(mismatch);
          traceOk = false;
        } else {
          actual = state;
        }
      } on Exception catch (error) {
        mismatches.add(
          MbtMismatch(
            model: driver.modelName,
            trace: named.name,
            step: 0,
            action: initState.actionTaken,
            inputs: initInputs,
            field: null,
            expected: 'the initial state comparison to succeed',
            actual: error.toString(),
            seed: effectiveSeed,
          ),
        );
        traceOk = false;
      }

      if (traceOk) {
        for (var i = 1; i < trace.states.length; i++) {
          final state = trace.states[i];
          final inputs = _somePicks(state.nondetPicks);
          try {
            final event = driver.decodeEvent(
              RecordedAction(state.actionTaken, inputs),
            );
            // traceOk implies the initial state was applied successfully.
            final previous = actual;
            if (previous == null) {
              throw StateError(
                'replay invariant violated: no actual state to apply to',
              );
            }
            final result = driver.apply(previous, event);
            switch (result) {
              case ReplayApplied<S>(state: final nextState):
                final snapshot = driver.snapshot(nextState);
                final mismatch = _compareState(
                  model: driver.modelName,
                  stateKeys: driver.stateKeys,
                  traceName: named.name,
                  step: i,
                  action: state.actionTaken,
                  inputs: inputs,
                  expected: state.fields,
                  actual: snapshot,
                  seed: effectiveSeed,
                );
                if (mismatch != null) {
                  mismatches.add(mismatch);
                  traceOk = false;
                } else {
                  campaignState = _reduceCampaign(
                    campaignMachine,
                    campaignState,
                    const RecordStepApplied(),
                  );
                  actual = nextState;
                }
              case ReplayRejected<S>():
                mismatches.add(
                  MbtMismatch(
                    model: driver.modelName,
                    trace: named.name,
                    step: i,
                    action: state.actionTaken,
                    inputs: inputs,
                    field: null,
                    expected:
                        'Applied (the trace records a step Quint accepted)',
                    actual: 'Rejected',
                    seed: effectiveSeed,
                  ),
                );
                traceOk = false;
            }
          } on MbtProtocolException catch (error) {
            mismatches.add(
              MbtMismatch(
                model: driver.modelName,
                trace: named.name,
                step: i,
                action: state.actionTaken,
                inputs: inputs,
                field: error.pickKey,
                expected: error.pickKey != null
                    ? 'Some pick for input "${error.pickKey}"'
                    : 'a decodable event for action "${state.actionTaken}"',
                actual: error.message,
                seed: effectiveSeed,
              ),
            );
            traceOk = false;
          } on Exception catch (error) {
            mismatches.add(
              MbtMismatch(
                model: driver.modelName,
                trace: named.name,
                step: i,
                action: state.actionTaken,
                inputs: inputs,
                field: null,
                expected: 'event decoding and transition to succeed',
                actual: error.toString(),
                seed: effectiveSeed,
              ),
            );
            traceOk = false;
          }
          if (!traceOk) {
            break;
          }
        }
      }
      campaignState = _reduceCampaign(
        campaignMachine,
        campaignState,
        mismatches.length > mismatchesBeforeTrace
            ? const RecordMismatch()
            : const FinishTrace(),
      );
    }

    final missingActions = <String>[];
    if (requireCoverage && expectedActions != null) {
      for (final action in expectedActions) {
        if ((actionCounts[action] ?? 0) == 0) {
          missingActions.add(action);
        }
      }
      missingActions.sort();
    }
    final stepsReplayed = campaignState.stepsReplayed.toInt();
    final stepsRequiredButNone = requireSteps && stepsReplayed == 0;
    campaignState = _reduceCampaign(
      campaignMachine,
      campaignState,
      FinalizeCampaign(
        hasCoverageGaps: missingActions.isNotEmpty,
        requireSteps: requireSteps,
      ),
    );
    final campaignPassed = campaignState.status is CampaignPassed;
    final summaryOk =
        mismatches.isEmpty && missingActions.isEmpty && !stepsRequiredButNone;
    if (campaignPassed != summaryOk ||
        campaignState.mismatches != BigInt.from(mismatches.length)) {
      throw StateError(
        'MbtCampaignMachine state $campaignState disagrees with the summary',
      );
    }

    return MbtRunSummary(
      tracesRun: traces.length,
      stepsReplayed: stepsReplayed,
      actionCounts: actionCounts,
      mismatches: mismatches,
      missingActions: missingActions,
      stepsRequiredButNone: stepsRequiredButNone,
    );
  }
}

/// Replays [traces] and throws [MbtFailureException] with the full formatted
/// report unless the campaign conforms. Returns the summary on success.
MbtRunSummary expectMbtConformance<S, E>(
  List<NamedTrace> traces,
  ReplayDriver<S, E> driver, {
  Set<String>? expectedActions,
  bool requireCoverage = false,
  bool requireSteps = false,
  String? seed,
}) {
  final summary = const MbtRunner().replayTraces(
    traces,
    driver,
    expectedActions: expectedActions,
    requireCoverage: requireCoverage,
    requireSteps: requireSteps,
    seed: seed,
  );
  if (!summary.ok) {
    throw MbtFailureException(summary.format());
  }
  return summary;
}

/// Like [expectMbtConformance] but replays every `.itf.json` file inside
/// [dir] (sorted deterministically by path).
MbtRunSummary expectMbtConformanceInDirectory<S, E>(
  Directory dir,
  ReplayDriver<S, E> driver, {
  Set<String>? expectedActions,
  bool requireCoverage = false,
  bool requireSteps = false,
  String? seed,
}) {
  final summary = const MbtRunner().replayDirectory(
    dir,
    driver,
    expectedActions: expectedActions,
    requireCoverage: requireCoverage,
    requireSteps: requireSteps,
    seed: seed,
  );
  if (!summary.ok) {
    throw MbtFailureException(summary.format());
  }
  return summary;
}

/// Applies a campaign event through the Quint-generated state machine.
MbtCampaignState _reduceCampaign(
  MbtCampaignMachine machine,
  MbtCampaignState state,
  MbtCampaignEvent event,
) {
  switch (machine.reduce(state, event)) {
    case Applied(state: final next):
      return next;
    case Rejected():
      throw StateError('MbtCampaignMachine rejected $event in state $state');
  }
}

/// Extracts the `Some` picks; `None` picks never become event inputs.
Map<String, ItfValue> _somePicks(Map<String, ItfOption> picks) {
  final result = <String, ItfValue>{};
  for (final entry in picks.entries) {
    final option = entry.value;
    if (option is ItfSome) {
      result[entry.key] = option.value;
    }
  }
  return result;
}

/// Compares a decoded trace state with the implementation snapshot.
///
/// Both sides must have exactly [stateKeys] as keys, and every declared field
/// must be structurally equal. Returns the first problem as a mismatch, or
/// null when the state conforms.
MbtMismatch? _compareState({
  required String model,
  required Set<String> stateKeys,
  required String traceName,
  required int step,
  required String action,
  required Map<String, ItfValue> inputs,
  required Map<String, ItfValue> expected,
  required Map<String, ItfValue> actual,
  required String? seed,
}) {
  MbtMismatch mismatch(String field, String expectedDesc, String actualDesc) {
    return MbtMismatch(
      model: model,
      trace: traceName,
      step: step,
      action: action,
      inputs: inputs,
      field: field,
      expected: expectedDesc,
      actual: actualDesc,
      seed: seed,
    );
  }

  // Trace side: exact key match against the declared state keys.
  final missingInTrace =
      stateKeys.where((key) => !expected.containsKey(key)).toList()..sort();
  if (missingInTrace.isNotEmpty) {
    return mismatch(
      missingInTrace.join(', '),
      'state field declared by the model',
      'missing from the trace state',
    );
  }
  final extraInTrace =
      expected.keys.where((key) => !stateKeys.contains(key)).toList()..sort();
  if (extraInTrace.isNotEmpty) {
    return mismatch(
      extraInTrace.join(', '),
      'no such state key declared by the model',
      'unexpected field in the trace state',
    );
  }

  // Implementation side: exact key match against the declared state keys.
  final missingInSnapshot =
      stateKeys.where((key) => !actual.containsKey(key)).toList()..sort();
  if (missingInSnapshot.isNotEmpty) {
    return mismatch(
      missingInSnapshot.join(', '),
      'snapshot value for the state field',
      'missing from the implementation snapshot',
    );
  }
  final extraInSnapshot =
      actual.keys.where((key) => !stateKeys.contains(key)).toList()..sort();
  if (extraInSnapshot.isNotEmpty) {
    return mismatch(
      extraInSnapshot.join(', '),
      'no such state key declared by the model',
      'unexpected field in the implementation snapshot',
    );
  }

  // Structural comparison of every declared field.
  final keys = stateKeys.toList()..sort();
  for (final key in keys) {
    final expectedValue = expected[key]!;
    final actualValue = actual[key]!;
    if (expectedValue != actualValue) {
      return mismatch(key, expectedValue.format(), actualValue.format());
    }
  }
  return null;
}
