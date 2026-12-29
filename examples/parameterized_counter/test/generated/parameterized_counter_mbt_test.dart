// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/parameterized_counter/specs/parameterized_counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.2
// fingerprint: 26d34e9c0ec9c159e14c5fb830525e3cb3d3a84f00ad8f7af78b095a2eaf8b06
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './parameterized_counter.mbt.g.dart';

void main() {
  test('parameterized_counter MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_PARAMETERIZED_COUNTER'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_PARAMETERIZED_COUNTER or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const ParameterizedCounterReplayDriver(),
      expectedActions: const {'addAmount', 'reset'},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
