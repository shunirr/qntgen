// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 40d25beb808a0a53852aa4e04c14ea9185a147033b6ae9503090b4b741dfd2d5
// ignore_for_file: dead_code

final class QuintUnit {
  const QuintUnit();
  @override
  bool operator ==(Object other) => other is QuintUnit;
  @override
  int get hashCode => 0;
  @override
  String toString() => '()';
}

sealed class CampaignPhase {
  const CampaignPhase();
}

final class Idle extends CampaignPhase {
  const Idle();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Idle;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Idle()';
}

final class Running extends CampaignPhase {
  const Running();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Running;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Running()';
}

final class Passed extends CampaignPhase {
  const Passed();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Passed;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Passed()';
}

final class Failed extends CampaignPhase {
  const Failed(this.value);
  final String value;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Failed && other.value == this.value;
  @override
  int get hashCode => Object.hashAll([value]);
  @override
  String toString() => 'Failed(value: $value)';
}

sealed class StepOutcome {
  const StepOutcome();
}

final class OutcomeNone extends StepOutcome {
  const OutcomeNone();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is OutcomeNone;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'OutcomeNone()';
}

final class OutcomeApplied extends StepOutcome {
  const OutcomeApplied();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is OutcomeApplied;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'OutcomeApplied()';
}

final class OutcomeRejected extends StepOutcome {
  const OutcomeRejected();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is OutcomeRejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'OutcomeRejected()';
}

final class OutcomeProtocolError extends StepOutcome {
  const OutcomeProtocolError();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is OutcomeProtocolError;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'OutcomeProtocolError()';
}

final class StepObservation {
  const StepObservation({
    required this.oracleAccepted,
    required this.guardHolds,
    required this.implDelta,
    required this.oracleDelta,
  });
  final bool oracleAccepted;
  final bool guardHolds;
  final BigInt implDelta;
  final BigInt oracleDelta;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepObservation &&
          other.oracleAccepted == this.oracleAccepted &&
          other.guardHolds == this.guardHolds &&
          other.implDelta == this.implDelta &&
          other.oracleDelta == this.oracleDelta;
  @override
  int get hashCode =>
      Object.hashAll([oracleAccepted, guardHolds, implDelta, oracleDelta]);
  @override
  String toString() =>
      'StepObservation(oracleAccepted: $oracleAccepted, guardHolds: $guardHolds, implDelta: $implDelta, oracleDelta: $oracleDelta)';
}

bool stepMatches(
  StepObservation observation,
  BigInt priorOracleCount,
  BigInt priorImplCount,
) =>
    ((observation.oracleAccepted && observation.guardHolds) &&
    ((priorOracleCount + observation.oracleDelta) ==
        (priorImplCount + observation.implDelta)));

bool stepIsIncrement(
  StepObservation observation,
  BigInt priorOracleCount,
  BigInt priorImplCount,
) =>
    (stepMatches(observation, priorOracleCount, priorImplCount) &&
    (observation.oracleDelta > BigInt.zero));

bool stepIsReset(
  StepObservation observation,
  BigInt priorOracleCount,
  BigInt priorImplCount,
) =>
    ((((stepMatches(observation, priorOracleCount, priorImplCount) &&
                (priorOracleCount != BigInt.zero)) &&
            (priorImplCount != BigInt.zero)) &&
        ((priorOracleCount + observation.oracleDelta) == BigInt.zero)) &&
    ((priorImplCount + observation.implDelta) == BigInt.zero));

final class MbtReplayProtocolState {
  const MbtReplayProtocolState({
    required this.phase,
    required this.tracesRemaining,
    required this.stepsReplayed,
    required this.currentStepIndex,
    required this.mismatches,
    required this.coveredIncrement,
    required this.coveredReset,
    required this.lastOutcome,
    required this.oracleCount,
    required this.implCount,
  });
  final CampaignPhase phase;
  final BigInt tracesRemaining;
  final BigInt stepsReplayed;
  final BigInt currentStepIndex;
  final BigInt mismatches;
  final bool coveredIncrement;
  final bool coveredReset;
  final StepOutcome lastOutcome;
  final BigInt oracleCount;
  final BigInt implCount;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MbtReplayProtocolState &&
          other.phase == this.phase &&
          other.tracesRemaining == this.tracesRemaining &&
          other.stepsReplayed == this.stepsReplayed &&
          other.currentStepIndex == this.currentStepIndex &&
          other.mismatches == this.mismatches &&
          other.coveredIncrement == this.coveredIncrement &&
          other.coveredReset == this.coveredReset &&
          other.lastOutcome == this.lastOutcome &&
          other.oracleCount == this.oracleCount &&
          other.implCount == this.implCount;
  @override
  int get hashCode => Object.hashAll([
    phase,
    tracesRemaining,
    stepsReplayed,
    currentStepIndex,
    mismatches,
    coveredIncrement,
    coveredReset,
    lastOutcome,
    oracleCount,
    implCount,
  ]);
  @override
  String toString() =>
      'MbtReplayProtocolState(phase: $phase, tracesRemaining: $tracesRemaining, stepsReplayed: $stepsReplayed, currentStepIndex: $currentStepIndex, mismatches: $mismatches, coveredIncrement: $coveredIncrement, coveredReset: $coveredReset, lastOutcome: $lastOutcome, oracleCount: $oracleCount, implCount: $implCount)';
}

sealed class MbtReplayProtocolEvent {
  const MbtReplayProtocolEvent();
}

final class BeginCampaign extends MbtReplayProtocolEvent {
  const BeginCampaign({required this.nTraces});
  final BigInt nTraces;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BeginCampaign && other.nTraces == this.nTraces;
  @override
  int get hashCode => Object.hashAll([nTraces]);
  @override
  String toString() => 'BeginCampaign(nTraces: $nTraces)';
}

final class InitTrace extends MbtReplayProtocolEvent {
  const InitTrace({required this.initMatches});
  final bool initMatches;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InitTrace && other.initMatches == this.initMatches;
  @override
  int get hashCode => Object.hashAll([initMatches]);
  @override
  String toString() => 'InitTrace(initMatches: $initMatches)';
}

final class ReplayStep extends MbtReplayProtocolEvent {
  const ReplayStep({
    required this.oracleAccepted,
    required this.guardHolds,
    required this.implDelta,
    required this.oracleDelta,
  });
  final bool oracleAccepted;
  final bool guardHolds;
  final BigInt implDelta;
  final BigInt oracleDelta;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReplayStep &&
          other.oracleAccepted == this.oracleAccepted &&
          other.guardHolds == this.guardHolds &&
          other.implDelta == this.implDelta &&
          other.oracleDelta == this.oracleDelta;
  @override
  int get hashCode =>
      Object.hashAll([oracleAccepted, guardHolds, implDelta, oracleDelta]);
  @override
  String toString() =>
      'ReplayStep(oracleAccepted: $oracleAccepted, guardHolds: $guardHolds, implDelta: $implDelta, oracleDelta: $oracleDelta)';
}

final class FinishTrace extends MbtReplayProtocolEvent {
  const FinishTrace();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is FinishTrace;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'FinishTrace()';
}

final class FinalizeCampaign extends MbtReplayProtocolEvent {
  const FinalizeCampaign();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is FinalizeCampaign;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'FinalizeCampaign()';
}

sealed class MbtReplayProtocolTransition {
  const MbtReplayProtocolTransition();
}

final class Applied extends MbtReplayProtocolTransition {
  const Applied(this.state);
  final MbtReplayProtocolState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == this.state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends MbtReplayProtocolTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class MbtReplayProtocolMachine {
  const MbtReplayProtocolMachine();
  MbtReplayProtocolState initial() => MbtReplayProtocolState(
    phase: const Idle(),
    tracesRemaining: BigInt.zero,
    stepsReplayed: BigInt.zero,
    currentStepIndex: BigInt.zero,
    mismatches: BigInt.zero,
    coveredIncrement: false,
    coveredReset: false,
    lastOutcome: const OutcomeNone(),
    oracleCount: BigInt.zero,
    implCount: BigInt.zero,
  );
  MbtReplayProtocolTransition reduce(
    MbtReplayProtocolState state,
    MbtReplayProtocolEvent event,
  ) {
    switch (event) {
      case BeginCampaign(nTraces: final _p0):
        if (!(((state.phase == const Idle()) && (_p0 > BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtReplayProtocolState(
            phase: const Running(),
            tracesRemaining: _p0,
            stepsReplayed: BigInt.zero,
            currentStepIndex: BigInt.zero,
            mismatches: BigInt.zero,
            coveredIncrement: false,
            coveredReset: false,
            lastOutcome: const OutcomeNone(),
            oracleCount: BigInt.zero,
            implCount: BigInt.zero,
          ),
        );
      case InitTrace(initMatches: final _p0):
        if (!((((state.phase == const Running()) &&
                (state.currentStepIndex == BigInt.zero)) &&
            (state.tracesRemaining > BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtReplayProtocolState(
            phase: state.phase,
            tracesRemaining: state.tracesRemaining,
            stepsReplayed: state.stepsReplayed,
            currentStepIndex: BigInt.one,
            mismatches: (_p0
                ? state.mismatches
                : (state.mismatches + BigInt.one)),
            coveredIncrement: state.coveredIncrement,
            coveredReset: state.coveredReset,
            lastOutcome: (_p0
                ? const OutcomeNone()
                : const OutcomeProtocolError()),
            oracleCount: BigInt.zero,
            implCount: BigInt.zero,
          ),
        );
      case ReplayStep(
        oracleAccepted: final _p0,
        guardHolds: final _p1,
        implDelta: final _p2,
        oracleDelta: final _p3,
      ):
        if (!((((state.phase == const Running()) &&
                (state.currentStepIndex > BigInt.zero)) &&
            (state.tracesRemaining > BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtReplayProtocolState(
            phase: state.phase,
            tracesRemaining: state.tracesRemaining,
            stepsReplayed:
                (state.stepsReplayed +
                (stepMatches(
                      StepObservation(
                        oracleAccepted: _p0,
                        guardHolds: _p1,
                        implDelta: _p2,
                        oracleDelta: _p3,
                      ),
                      state.oracleCount,
                      state.implCount,
                    )
                    ? BigInt.one
                    : BigInt.zero)),
            currentStepIndex: (state.currentStepIndex + BigInt.one),
            mismatches:
                (state.mismatches +
                (stepMatches(
                      StepObservation(
                        oracleAccepted: _p0,
                        guardHolds: _p1,
                        implDelta: _p2,
                        oracleDelta: _p3,
                      ),
                      state.oracleCount,
                      state.implCount,
                    )
                    ? BigInt.zero
                    : BigInt.one)),
            coveredIncrement: (state.coveredIncrement
                ? true
                : stepIsIncrement(
                    StepObservation(
                      oracleAccepted: _p0,
                      guardHolds: _p1,
                      implDelta: _p2,
                      oracleDelta: _p3,
                    ),
                    state.oracleCount,
                    state.implCount,
                  )),
            coveredReset: (state.coveredReset
                ? true
                : stepIsReset(
                    StepObservation(
                      oracleAccepted: _p0,
                      guardHolds: _p1,
                      implDelta: _p2,
                      oracleDelta: _p3,
                    ),
                    state.oracleCount,
                    state.implCount,
                  )),
            lastOutcome: (!(_p0)
                ? const OutcomeProtocolError()
                : (!(_p1)
                      ? const OutcomeRejected()
                      : (stepMatches(
                              StepObservation(
                                oracleAccepted: _p0,
                                guardHolds: _p1,
                                implDelta: _p2,
                                oracleDelta: _p3,
                              ),
                              state.oracleCount,
                              state.implCount,
                            )
                            ? const OutcomeApplied()
                            : const OutcomeProtocolError()))),
            oracleCount: (_p0 ? (state.oracleCount + _p3) : state.oracleCount),
            implCount: (_p1 ? (state.implCount + _p2) : state.implCount),
          ),
        );
      case FinishTrace():
        if (!((((state.phase == const Running()) &&
                (state.currentStepIndex > BigInt.zero)) &&
            (state.tracesRemaining > BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtReplayProtocolState(
            phase: state.phase,
            tracesRemaining: (state.tracesRemaining - BigInt.one),
            stepsReplayed: state.stepsReplayed,
            currentStepIndex: BigInt.zero,
            mismatches: state.mismatches,
            coveredIncrement: state.coveredIncrement,
            coveredReset: state.coveredReset,
            lastOutcome: state.lastOutcome,
            oracleCount: state.oracleCount,
            implCount: state.implCount,
          ),
        );
      case FinalizeCampaign():
        if (!((((state.phase == const Running()) &&
                (state.currentStepIndex == BigInt.zero)) &&
            (state.tracesRemaining == BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtReplayProtocolState(
            phase:
                (((((state.mismatches == BigInt.zero) &&
                            (state.stepsReplayed > BigInt.zero)) &&
                        state.coveredIncrement) &&
                    state.coveredReset)
                ? const Passed()
                : Failed("replay campaign failed")),
            tracesRemaining: state.tracesRemaining,
            stepsReplayed: state.stepsReplayed,
            currentStepIndex: state.currentStepIndex,
            mismatches:
                (((((state.mismatches == BigInt.zero) &&
                            (state.stepsReplayed > BigInt.zero)) &&
                        state.coveredIncrement) &&
                    state.coveredReset)
                ? state.mismatches
                : ((state.mismatches == BigInt.zero)
                      ? BigInt.one
                      : state.mismatches)),
            coveredIncrement: state.coveredIncrement,
            coveredReset: state.coveredReset,
            lastOutcome: state.lastOutcome,
            oracleCount: state.oracleCount,
            implCount: state.implCount,
          ),
        );
    }
  }
}
