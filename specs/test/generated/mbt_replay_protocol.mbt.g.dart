// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 40d25beb808a0a53852aa4e04c14ea9185a147033b6ae9503090b4b741dfd2d5
import 'package:qntgen_formal_specs/generated/mbt_replay_protocol.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class MbtReplayProtocolReplayDriver
    implements ReplayDriver<MbtReplayProtocolState, MbtReplayProtocolEvent> {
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
  MbtReplayProtocolEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'beginCampaign':
        return BeginCampaign(
          nTraces: (() {
            if (action.requirePick('nTraces') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
        );
      case 'initTrace':
        return InitTrace(
          initMatches: (() {
            if (action.requirePick('initMatches') case ItfBool(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected boolean.');
          })(),
        );
      case 'replayStep':
        return ReplayStep(
          oracleAccepted: (() {
            if (action.requirePick('oracleAccepted') case ItfBool(
              :final value,
            )) {
              return value;
            }
            throw MbtProtocolException('Expected boolean.');
          })(),
          guardHolds: (() {
            if (action.requirePick('guardHolds') case ItfBool(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected boolean.');
          })(),
          implDelta: (() {
            if (action.requirePick('implDelta') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
          oracleDelta: (() {
            if (action.requirePick('oracleDelta') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
        );
      case 'finishTrace':
        return const FinishTrace();
      case 'finalizeCampaign':
        return const FinalizeCampaign();
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<MbtReplayProtocolState> apply(
    MbtReplayProtocolState previous,
    MbtReplayProtocolEvent event,
  ) {
    switch (const MbtReplayProtocolMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(MbtReplayProtocolState actual) => {
    'phase': switch (actual.phase) {
      Idle() => ItfVariant('Idle', const ItfUnit()),
      Running() => ItfVariant('Running', const ItfUnit()),
      Passed() => ItfVariant('Passed', const ItfUnit()),
      Failed(:final value) => ItfVariant('Failed', ItfString(value)),
    },
    'tracesRemaining': ItfInt(actual.tracesRemaining),
    'stepsReplayed': ItfInt(actual.stepsReplayed),
    'currentStepIndex': ItfInt(actual.currentStepIndex),
    'mismatches': ItfInt(actual.mismatches),
    'coveredIncrement': ItfBool(actual.coveredIncrement),
    'coveredReset': ItfBool(actual.coveredReset),
    'lastOutcome': switch (actual.lastOutcome) {
      OutcomeNone() => ItfVariant('OutcomeNone', const ItfUnit()),
      OutcomeApplied() => ItfVariant('OutcomeApplied', const ItfUnit()),
      OutcomeRejected() => ItfVariant('OutcomeRejected', const ItfUnit()),
      OutcomeProtocolError() => ItfVariant(
        'OutcomeProtocolError',
        const ItfUnit(),
      ),
    },
    'oracleCount': ItfInt(actual.oracleCount),
    'implCount': ItfInt(actual.implCount),
  };
}
