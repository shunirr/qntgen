// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 01258afb7921f0c1eebc5afb03748d1c4f6927b416f86b84a98a0c79b0eafd7c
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
