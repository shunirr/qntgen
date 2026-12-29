// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: specs/mbt_replay_protocol.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.1.0
// fingerprint: 3af40f0f0f842590fd84e4d0ab0c327e0a245ab911867f562260e0059060e477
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
