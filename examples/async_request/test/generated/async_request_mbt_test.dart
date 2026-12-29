// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/async_request/specs/async_request.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 046c62843a2ba176d6ebeb406b9279945a64d683269891124815ceb73c009d19
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './async_request.mbt.g.dart';

void main() {
  test('async_request MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_ASYNC_REQUEST'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_ASYNC_REQUEST or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const AsyncRequestReplayDriver(),
      expectedActions: const {
        'startRequest',
        'receiveSuccess',
        'receiveFailure',
        'reset',
      },
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
