// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 18d965627d8ea4814d2314295e8b6ba702a6058e73eaa44bacb7c5cf8268c506
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './mbt_replay_protocol.mbt.g.dart';

void main() {
  test('mbt_replay_protocol MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_MBT_REPLAY_PROTOCOL'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_MBT_REPLAY_PROTOCOL or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const MbtReplayProtocolReplayDriver(),
      expectedActions: const {
        'beginCampaign',
        'initTrace',
        'replayStep',
        'finishTrace',
        'finalizeCampaign',
      },
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
