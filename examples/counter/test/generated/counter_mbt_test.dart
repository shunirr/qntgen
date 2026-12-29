// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.1.0
// fingerprint: 0eb983aed27d04e888df67f4d2a48bf33265666a8093207f432a6423e655864b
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
