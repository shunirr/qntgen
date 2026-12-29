// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/swap/specs/swap.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 308eb92deafd515b9a2fdf25366cd6b688a62e64621fa77d981d7448806a80ca
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './swap.mbt.g.dart';

void main() {
  test('swap MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_SWAP'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_SWAP or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const SwapReplayDriver(),
      expectedActions: const {'swapValues', 'bumpLeft'},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
