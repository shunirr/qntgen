// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.2
// fingerprint: e7b878e2f564fcd91a7783ebc6e81dc10b4a88aab8b9b757765e3062227b29d4
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './counter.mbt.g.dart';

void main() {
  test('counter MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_COUNTER'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_COUNTER or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const CounterReplayDriver(),
      expectedActions: const {'increment', 'reset'},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
