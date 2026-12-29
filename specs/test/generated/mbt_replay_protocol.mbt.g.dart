// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 01258afb7921f0c1eebc5afb03748d1c4f6927b416f86b84a98a0c79b0eafd7c
import 'package:qntgen_formal_specs/generated/mbt_replay_protocol.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class MbtReplayProtocolReplayDriver
    implements
        qnt_mbt.ReplayDriver<MbtReplayProtocolState, MbtReplayProtocolEvent> {
  const MbtReplayProtocolReplayDriver();
  @override
  String get modelName => 'mbt_replay_protocol';
  @override
  Set<String> get stateKeys => const {
    'phase',
    'tracesRemaining',
    'stepsReplayed',
    'currentStepIndex',
    'mismatches',
    'coveredIncrement',
    'coveredReset',
    'lastOutcome',
    'oracleCount',
    'implCount',
  };
  @override
  MbtReplayProtocolState initial() =>
      const MbtReplayProtocolMachine().initial();
  @override
  MbtReplayProtocolEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'beginCampaign':
        return BeginCampaign(
          nTraces: (() {
            if (action.requirePick('nTraces') case qnt_mbt.ItfInt(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
        );
      case 'initTrace':
        return InitTrace(
          initMatches: (() {
            if (action.requirePick('initMatches') case qnt_mbt.ItfBool(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected boolean.');
          })(),
        );
      case 'replayStep':
        return ReplayStep(
          oracleAccepted: (() {
            if (action.requirePick('oracleAccepted') case qnt_mbt.ItfBool(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected boolean.');
          })(),
          guardHolds: (() {
            if (action.requirePick('guardHolds') case qnt_mbt.ItfBool(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected boolean.');
          })(),
          implDelta: (() {
            if (action.requirePick('implDelta') case qnt_mbt.ItfInt(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
          oracleDelta: (() {
            if (action.requirePick('oracleDelta') case qnt_mbt.ItfInt(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
        );
      case 'finishTrace':
        return const FinishTrace();
      case 'finalizeCampaign':
        return const FinalizeCampaign();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<MbtReplayProtocolState> apply(
    MbtReplayProtocolState previous,
    MbtReplayProtocolEvent event,
  ) {
    switch (const MbtReplayProtocolMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(MbtReplayProtocolState actual) => {
    'phase': _encodeCampaignPhase(actual.phase),
    'tracesRemaining': qnt_mbt.ItfInt(actual.tracesRemaining),
    'stepsReplayed': qnt_mbt.ItfInt(actual.stepsReplayed),
    'currentStepIndex': qnt_mbt.ItfInt(actual.currentStepIndex),
    'mismatches': qnt_mbt.ItfInt(actual.mismatches),
    'coveredIncrement': qnt_mbt.ItfBool(actual.coveredIncrement),
    'coveredReset': qnt_mbt.ItfBool(actual.coveredReset),
    'lastOutcome': _encodeStepOutcome(actual.lastOutcome),
    'oracleCount': qnt_mbt.ItfInt(actual.oracleCount),
    'implCount': qnt_mbt.ItfInt(actual.implCount),
  };
  qnt_mbt.ItfValue _encodeCampaignPhase(CampaignPhase value) => switch (value) {
    Idle() => qnt_mbt.ItfVariant('Idle', const qnt_mbt.ItfUnit()),
    Running() => qnt_mbt.ItfVariant('Running', const qnt_mbt.ItfUnit()),
    Passed() => qnt_mbt.ItfVariant('Passed', const qnt_mbt.ItfUnit()),
    Failed(:final value) => qnt_mbt.ItfVariant(
      'Failed',
      qnt_mbt.ItfString(value),
    ),
  };
  qnt_mbt.ItfValue _encodeStepOutcome(StepOutcome value) => switch (value) {
    OutcomeNone() => qnt_mbt.ItfVariant('OutcomeNone', const qnt_mbt.ItfUnit()),
    OutcomeApplied() => qnt_mbt.ItfVariant(
      'OutcomeApplied',
      const qnt_mbt.ItfUnit(),
    ),
    OutcomeRejected() => qnt_mbt.ItfVariant(
      'OutcomeRejected',
      const qnt_mbt.ItfUnit(),
    ),
    OutcomeProtocolError() => qnt_mbt.ItfVariant(
      'OutcomeProtocolError',
      const qnt_mbt.ItfUnit(),
    ),
  };
}
