// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_campaign.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: cdb25bf75c38b8b40703fb7b2c9c87c7ccd5eb61b71199541254cf352cec26b9
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

final class QuintUnit {
  const QuintUnit();
  @override
  bool operator ==(Object other) => other is QuintUnit;
  @override
  int get hashCode => 0;
  @override
  String toString() => '()';
}

sealed class CampaignStatus {
  const CampaignStatus();
}

final class CampaignIdle extends CampaignStatus {
  const CampaignIdle();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CampaignIdle;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'CampaignIdle()';
}

final class CampaignRunning extends CampaignStatus {
  const CampaignRunning();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CampaignRunning;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'CampaignRunning()';
}

final class CampaignPassed extends CampaignStatus {
  const CampaignPassed();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CampaignPassed;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'CampaignPassed()';
}

final class CampaignFailed extends CampaignStatus {
  const CampaignFailed();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CampaignFailed;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'CampaignFailed()';
}

final class MbtCampaignState {
  const MbtCampaignState({
    required this.status,
    required this.tracesTotal,
    required this.tracesCompleted,
    required this.inTrace,
    required this.stepsReplayed,
    required this.mismatches,
    required this.stepsRequired,
  });
  final CampaignStatus status;
  final BigInt tracesTotal;
  final BigInt tracesCompleted;
  final bool inTrace;
  final BigInt stepsReplayed;
  final BigInt mismatches;
  final bool stepsRequired;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MbtCampaignState &&
          other.status == status &&
          other.tracesTotal == tracesTotal &&
          other.tracesCompleted == tracesCompleted &&
          other.inTrace == inTrace &&
          other.stepsReplayed == stepsReplayed &&
          other.mismatches == mismatches &&
          other.stepsRequired == stepsRequired;
  @override
  int get hashCode => Object.hashAll([
    status,
    tracesTotal,
    tracesCompleted,
    inTrace,
    stepsReplayed,
    mismatches,
    stepsRequired,
  ]);
  @override
  String toString() =>
      'MbtCampaignState(status: $status, tracesTotal: $tracesTotal, tracesCompleted: $tracesCompleted, inTrace: $inTrace, stepsReplayed: $stepsReplayed, mismatches: $mismatches, stepsRequired: $stepsRequired)';
}

sealed class MbtCampaignEvent {
  const MbtCampaignEvent();
}

final class StartCampaign extends MbtCampaignEvent {
  const StartCampaign({required this.nTraces});
  final BigInt nTraces;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StartCampaign && other.nTraces == nTraces;
  @override
  int get hashCode => Object.hashAll([nTraces]);
  @override
  String toString() => 'StartCampaign(nTraces: $nTraces)';
}

final class BeginTrace extends MbtCampaignEvent {
  const BeginTrace();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is BeginTrace;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'BeginTrace()';
}

final class RecordStepApplied extends MbtCampaignEvent {
  const RecordStepApplied();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is RecordStepApplied;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'RecordStepApplied()';
}

final class RecordMismatch extends MbtCampaignEvent {
  const RecordMismatch();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is RecordMismatch;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'RecordMismatch()';
}

final class FinishTrace extends MbtCampaignEvent {
  const FinishTrace();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is FinishTrace;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'FinishTrace()';
}

final class FinalizeCampaign extends MbtCampaignEvent {
  const FinalizeCampaign({
    required this.hasCoverageGaps,
    required this.requireSteps,
  });
  final bool hasCoverageGaps;
  final bool requireSteps;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FinalizeCampaign &&
          other.hasCoverageGaps == hasCoverageGaps &&
          other.requireSteps == requireSteps;
  @override
  int get hashCode => Object.hashAll([hasCoverageGaps, requireSteps]);
  @override
  String toString() =>
      'FinalizeCampaign(hasCoverageGaps: $hasCoverageGaps, requireSteps: $requireSteps)';
}

sealed class MbtCampaignTransition {
  const MbtCampaignTransition();
}

final class Applied extends MbtCampaignTransition {
  const Applied(this.state);
  final MbtCampaignState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends MbtCampaignTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class MbtCampaignMachine {
  const MbtCampaignMachine();
  MbtCampaignState initial() => MbtCampaignState(
    status: const CampaignIdle(),
    tracesTotal: BigInt.zero,
    tracesCompleted: BigInt.zero,
    inTrace: false,
    stepsReplayed: BigInt.zero,
    mismatches: BigInt.zero,
    stepsRequired: false,
  );
  MbtCampaignTransition reduce(MbtCampaignState state, MbtCampaignEvent event) {
    switch (event) {
      case StartCampaign(nTraces: final _p0):
        if (!(((state.status == const CampaignIdle()) &&
            (_p0 > BigInt.zero)))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status: const CampaignRunning(),
            tracesTotal: _p0,
            tracesCompleted: BigInt.zero,
            inTrace: false,
            stepsReplayed: BigInt.zero,
            mismatches: BigInt.zero,
            stepsRequired: false,
          ),
        );
      case BeginTrace():
        if (!((((state.status == const CampaignRunning()) &&
                !(state.inTrace)) &&
            (state.tracesCompleted < state.tracesTotal)))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status: state.status,
            tracesTotal: state.tracesTotal,
            tracesCompleted: state.tracesCompleted,
            inTrace: true,
            stepsReplayed: state.stepsReplayed,
            mismatches: state.mismatches,
            stepsRequired: state.stepsRequired,
          ),
        );
      case RecordStepApplied():
        if (!(((state.status == const CampaignRunning()) && state.inTrace))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status: state.status,
            tracesTotal: state.tracesTotal,
            tracesCompleted: state.tracesCompleted,
            inTrace: state.inTrace,
            stepsReplayed: (state.stepsReplayed + BigInt.one),
            mismatches: state.mismatches,
            stepsRequired: state.stepsRequired,
          ),
        );
      case RecordMismatch():
        if (!(((state.status == const CampaignRunning()) && state.inTrace))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status: state.status,
            tracesTotal: state.tracesTotal,
            tracesCompleted: (state.tracesCompleted + BigInt.one),
            inTrace: false,
            stepsReplayed: state.stepsReplayed,
            mismatches: (state.mismatches + BigInt.one),
            stepsRequired: state.stepsRequired,
          ),
        );
      case FinishTrace():
        if (!(((state.status == const CampaignRunning()) && state.inTrace))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status: state.status,
            tracesTotal: state.tracesTotal,
            tracesCompleted: (state.tracesCompleted + BigInt.one),
            inTrace: false,
            stepsReplayed: state.stepsReplayed,
            mismatches: state.mismatches,
            stepsRequired: state.stepsRequired,
          ),
        );
      case FinalizeCampaign(
        hasCoverageGaps: final _p0,
        requireSteps: final _p1,
      ):
        if (!((((state.status == const CampaignRunning()) &&
                !(state.inTrace)) &&
            (state.tracesCompleted == state.tracesTotal)))) {
          return const Rejected();
        }
        return Applied(
          MbtCampaignState(
            status:
                ((((state.mismatches == BigInt.zero) && !(_p0)) &&
                    (!(_p1) || (state.stepsReplayed > BigInt.zero)))
                ? const CampaignPassed()
                : const CampaignFailed()),
            tracesTotal: state.tracesTotal,
            tracesCompleted: state.tracesCompleted,
            inTrace: state.inTrace,
            stepsReplayed: state.stepsReplayed,
            mismatches: state.mismatches,
            stepsRequired: _p1,
          ),
        );
    }
  }
}
