// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/turnstile/specs/turnstile.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 44d769bcad915dee840eded5617a3a7916cceb2b04e022679f0601f9c35eebce
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import './turnstile.mbt.g.dart';

void main() {
  test('turnstile MBT conformance', () {
    final traceDirectory =
        Platform.environment['QUINT_MBT_TRACE_DIR_TURNSTILE'] ??
        Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError(
        'QUINT_MBT_TRACE_DIR_TURNSTILE or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.',
      );
    }
    final allowUncovered =
        false || Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const TurnstileReplayDriver(),
      expectedActions: const {'coin', 'push', 'noop'},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
