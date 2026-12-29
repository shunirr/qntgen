// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/ledger/specs/ledger.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 44905f98d40a40f1c05de882d515956eb9a84fd93bcd74026222aada25df37da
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
