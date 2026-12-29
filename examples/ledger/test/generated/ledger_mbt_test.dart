// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/ledger/specs/ledger.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 53378f835cd73f3fc492430a74094d271ba287328166b8dbe56f8e87d93fc51b
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './ledger.mbt.g.dart';

void main() {
  test('ledger MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_LEDGER'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_LEDGER or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const LedgerReplayDriver(),
      expectedActions: const {'guardedApply', 'reset'},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
