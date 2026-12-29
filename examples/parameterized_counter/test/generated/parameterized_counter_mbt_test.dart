// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/parameterized_counter/specs/parameterized_counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: fd571cf681936095c7b566149ce09ba240e9cba8422d33fa906bd94c565b40b6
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
