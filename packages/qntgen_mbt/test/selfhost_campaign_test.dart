import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:qntgen_mbt/src/generated/mbt_campaign.g.dart';
import 'package:test/test.dart';

/// Replay driver backed by the Quint-compiled `MbtCampaignMachine`.
final class MbtCampaignReplayDriver
    implements ReplayDriver<MbtCampaignState, MbtCampaignEvent> {
  const MbtCampaignReplayDriver();

  @override
  String get modelName => 'mbt_campaign';

  @override
  Set<String> get stateKeys => const {
    'status',
    'tracesTotal',
    'tracesCompleted',
    'inTrace',
    'stepsReplayed',
    'mismatches',
    'stepsRequired',
  };

  @override
  MbtCampaignState initial() => const MbtCampaignMachine().initial();

  @override
  MbtCampaignEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'startCampaign':
        final pick = action.requirePick('nTraces');
        if (pick is ItfInt) {
          return StartCampaign(nTraces: pick.value);
        }
        throw MbtProtocolException(
          'nondet pick "nTraces" of action "startCampaign" must be an int, '
          'got ${pick.format()}',
        );
      case 'beginTrace':
        return const BeginTrace();
      case 'recordStepApplied':
        return const RecordStepApplied();
      case 'recordMismatch':
        return const RecordMismatch();
      case 'finishTrace':
        return const FinishTrace();
      case 'finalizeCampaign':
        return FinalizeCampaign(
          hasCoverageGaps: _requireBool(action, 'hasCoverageGaps'),
          requireSteps: _requireBool(action, 'requireSteps'),
        );
      default:
        throw MbtProtocolException(
          'unknown action "${action.name}" for model mbt_campaign',
        );
    }
  }

  @override
  ReplayResult<MbtCampaignState> apply(
    MbtCampaignState previous,
    MbtCampaignEvent event,
  ) {
    switch (const MbtCampaignMachine().reduce(previous, event)) {
      case Applied(state: final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(MbtCampaignState actual) => {
    'status': switch (actual.status) {
      CampaignIdle() => ItfVariant('CampaignIdle', const ItfUnit()),
      CampaignRunning() => ItfVariant('CampaignRunning', const ItfUnit()),
      CampaignPassed() => ItfVariant('CampaignPassed', const ItfUnit()),
      CampaignFailed() => ItfVariant('CampaignFailed', const ItfUnit()),
    },
    'tracesTotal': ItfInt(actual.tracesTotal),
    'tracesCompleted': ItfInt(actual.tracesCompleted),
    'inTrace': ItfBool(actual.inTrace),
    'stepsReplayed': ItfInt(actual.stepsReplayed),
    'mismatches': ItfInt(actual.mismatches),
    'stepsRequired': ItfBool(actual.stepsRequired),
  };
}

bool _requireBool(RecordedAction action, String key) {
  final pick = action.requirePick(key);
  if (pick is ItfBool) {
    return pick.value;
  }
  throw MbtProtocolException(
    'nondet pick "$key" of action "${action.name}" must be a bool, '
    'got ${pick.format()}',
  );
}

void main() {
  test('replays official Quint MBT traces of specs/mbt_campaign.qnt', () {
    final override = Platform.environment['QUINT_MBT_CAMPAIGN_TRACE_DIR'];
    final traceDirectory = override != null && override.trim().isNotEmpty
        ? override
        : p.join('test', 'fixtures', 'mbt_campaign');
    final summary = expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const MbtCampaignReplayDriver(),
      expectedActions: const {
        'startCampaign',
        'beginTrace',
        'recordStepApplied',
        'recordMismatch',
        'finishTrace',
        'finalizeCampaign',
      },
      requireCoverage: true,
      requireSteps: true,
    );
    expect(summary.tracesRun, 20);
    expect(summary.stepsReplayed, greaterThan(0));
  });
}
