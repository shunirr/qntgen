import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

/// Phase 0 fixtures live in the repository, two levels above this package.
final String phase0FixtureDir = p.join(
  '..',
  '..',
  'tests',
  'fixtures',
  'phase0',
);

/// Decodes a Phase 0 ITF fixture by file name.
ItfTrace decodePhase0Fixture(String fileName) => decodeItfTraceJson(
  File(p.join(phase0FixtureDir, fileName)).readAsStringSync(),
);

/// Creates a temporary directory that is removed when the test ends.
Directory tempTraceDirectory() {
  final dir = Directory.systemTemp.createTempSync('qntgen_mbt_test_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

/// Builds a raw JSON state with the Quint MBT metadata keys.
Map<String, Object?> stateJson(
  int index,
  String action,
  Map<String, Object?> fields, {
  Map<String, Object?>? picks,
  int? metaIndex,
}) {
  return {
    '#meta': {'index': metaIndex ?? index},
    'mbt::actionTaken': action,
    'mbt::nondetPicks': picks ?? <String, Object?>{},
    ...fields,
  };
}

/// Builds a minimal valid raw ITF trace JSON object.
///
/// The `vars` and `states` parameters accept untyped values so negative tests
/// can inject malformed entries.
Map<String, Object?> traceJson({
  Map<String, Object?>? meta,
  List<Object?>? vars,
  List<Object?>? states,
}) {
  return {
    '#meta': meta ?? {'format': 'ITF'},
    'vars': vars ?? ['count'],
    'states':
        states ??
        [
          stateJson(0, 'init', {
            'count': {'#bigint': '0'},
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
  };
}
