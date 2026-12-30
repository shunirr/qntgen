/// Regression and property-based tests for the qntgen_dart code generator.
///
/// The regression half compiles and executes generated Dart in a temporary
/// package (via `Platform.resolvedExecutable`) for the historically fragile
/// constructs: nested `let` shadowing, `let`/parameters named `state` and
/// `event`, state and record fields named `other`, and the compound
/// `implies`/`iff` truth table. The PBT half drives `dart:math` [Random] with
/// the fixed seed `0x51a7`: 200 random strings must sanitize to valid,
/// non-reserved Dart identifiers, 120 random valid IR modules must generate
/// byte-for-byte deterministically and analyze cleanly, and 120 mutated IR
/// documents must always be rejected with [IrValidationException].
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:qntgen_dart/qntgen_dart.dart';
import 'package:test/test.dart';

import '../bin/generate.dart' as cli;

void main() {
  test('CLI rejects misplaced arguments before loading IR', () async {
    for (final arguments in [
      ['unexpected'],
      ['--allow-uncovered'],
      ['--test-out='],
      ['--package-name', 'example'],
    ]) {
      final errors = StringBuffer();
      final status = await cli.runGenerator([
        '--ir',
        'missing.json',
        '--out',
        'out',
        ...arguments,
      ], errors);
      expect(status, 64, reason: arguments.toString());
      expect(errors.toString(), startsWith('Invalid command line:'));
    }
  });

  group('regression: generated Dart compiles, analyzes and evaluates', () {
    test(
      'nested same-ID let and let named state/event compile and evaluate',
      () async {
        await _ensureTempPackage();
        _writeModule(
          const QuintDartGenerator().generate(_letmodIr(), includeMbt: true),
          _regressionDir(),
        );
        await _expectAnalyzerClean(
          'letmod.g.dart',
          'gen_regression/letmod.g.dart',
        );
        await _expectAnalyzerClean(
          'letmod.mbt.g.dart',
          'gen_regression/letmod.mbt.g.dart',
        );
        final stdout = await _runDriver('gen_regression/driver_letmod.dart');
        expect(
          stdout.trim(),
          'letmod OK',
          reason:
              'let shadowing driver must evaluate val x = 1; val x = x + 1 '
              'accurately',
        );
      },
    );

    test('action parameters named state and event compile and preserve '
        'fields', () async {
      await _ensureTempPackage();
      _writeModule(
        const QuintDartGenerator().generate(_statemodIr(), includeMbt: true),
        _regressionDir(),
      );
      await _expectAnalyzerClean(
        'statemod.g.dart',
        'gen_regression/statemod.g.dart',
      );
      await _expectAnalyzerClean(
        'statemod.mbt.g.dart',
        'gen_regression/statemod.mbt.g.dart',
      );
      final stdout = await _runDriver('gen_regression/driver_statemod.dart');
      expect(
        stdout.trim(),
        'statemod OK',
        reason:
            'reduce with state/event parameters must keep the public '
            'SetBoth(state: ..., event: ...) fields and evaluate accurately',
      );
    });

    test('state and record fields named other compare structurally', () async {
      await _ensureTempPackage();
      _writeModule(
        const QuintDartGenerator().generate(_othermodIr(), includeMbt: true),
        _regressionDir(),
      );
      await _expectAnalyzerClean(
        'othermod.g.dart',
        'gen_regression/othermod.g.dart',
      );
      await _expectAnalyzerClean(
        'othermod.mbt.g.dart',
        'gen_regression/othermod.mbt.g.dart',
      );
      final stdout = await _runDriver('gen_regression/driver_othermod.dart');
      expect(
        stdout.trim(),
        'othermod OK',
        reason:
            'operator == must return true for equal and false for '
            'unequal instances when a field is named other',
      );
    });

    test('implies and iff truth table over compound operands evaluates '
        'correctly', () async {
      await _ensureTempPackage();
      _writeModule(
        const QuintDartGenerator().generate(_logicmodIr(), includeMbt: true),
        _regressionDir(),
      );
      await _expectAnalyzerClean(
        'logicmod.g.dart',
        'gen_regression/logicmod.g.dart',
      );
      await _expectAnalyzerClean(
        'logicmod.mbt.g.dart',
        'gen_regression/logicmod.mbt.g.dart',
      );
      final stdout = await _runDriver('gen_regression/driver_logicmod.dart');
      final actual = <String, int>{};
      for (final line in stdout.trim().split('\n')) {
        final parts = line.split(',');
        if (parts.length == 3) {
          actual['${parts[0]},${parts[1]}'] = int.parse(parts[2]);
        }
      }
      final expected = <String, int>{};
      for (final p in [false, true]) {
        for (final q in [false, true]) {
          final left = p && q;
          final right = !p || q;
          final implies = !left || right;
          final iff = left == right;
          expected['$p,$q'] = (implies ? 2 : 0) + (iff ? 1 : 0);
        }
      }
      expect(
        actual,
        expected,
        reason:
            'implies/iff over compound operands must match the reference '
            'truth table across all four (bool, bool) combinations',
      );
    });

    test(
      'E2E variant action parameter decodes through Quint MBT',
      _runVariantActionParameterE2e,
      timeout: const Timeout(Duration(minutes: 15)),
    );

    test(
      'recursive named variant type compiles and runs with includeMbt',
      () async {
        await _ensureTempPackage();
        final treeIr = _baseIr(
          module: 'treemod',
          types: [
            {
              'kind': 'variant',
              'id': 'Tree',
              'name': 'Tree',
              'cases': [
                {'tag': 'Leaf', 'payload': _unitType()},
                {'tag': 'Branch', 'payload': _refType('Tree')},
              ],
            },
          ],
          definitions: [],
          state: [
            {
              'id': 'tree',
              'name': 'tree',
              'type': _refType('Tree'),
              'traceKey': 'tree',
            },
          ],
          initial: [
            _assign('tree', {
              'kind': 'variant',
              'type': _refType('Tree'),
              'tag': 'Leaf',
              'payload': _unitLit(),
            }),
          ],
          actions: [
            {
              'id': 'wrap',
              'name': 'wrap',
              'parameters': [
                {'id': 'sub', 'name': 'sub', 'type': _refType('Tree')},
              ],
              'guard': _boolLit(true),
              'updates': [
                _assign('tree', {
                  'kind': 'variant',
                  'type': _refType('Tree'),
                  'tag': 'Branch',
                  'payload': {
                    'kind': 'paramRef',
                    'type': _refType('Tree'),
                    'id': 'sub',
                  },
                }),
              ],
              'trace': {
                'actionName': 'wrap',
                'inputs': [
                  {'parameterId': 'sub', 'nondetKey': 'sub'},
                ],
              },
            },
          ],
        );
        _writeModule(
          const QuintDartGenerator().generate(treeIr, includeMbt: true),
          _regressionDir(),
        );
        await _expectAnalyzerClean(
          'treemod.g.dart',
          'gen_regression/treemod.g.dart',
        );
        await _expectAnalyzerClean(
          'treemod.mbt.g.dart',
          'gen_regression/treemod.mbt.g.dart',
        );
      },
    );

    test('IrLoader accepts shared nondetKey across action parameters', () {
      final sharedIr = _baseIr(
        module: 'sharedkey',
        types: [],
        definitions: [],
        state: [_intFieldType('total', 'total', 'total')],
        initial: [_assign('total', _intLit('0'))],
        actions: [
          {
            'id': 'addPair',
            'name': 'addPair',
            'parameters': [
              {'id': 'x', 'name': 'x', 'type': _intType()},
              {'id': 'y', 'name': 'y', 'type': _intType()},
            ],
            'guard': _boolLit(true),
            'updates': [
              _assign('total', {
                'kind': 'binary',
                'type': _intType(),
                'op': 'add',
                'left': {'kind': 'paramRef', 'type': _intType(), 'id': 'x'},
                'right': {'kind': 'paramRef', 'type': _intType(), 'id': 'y'},
              }),
            ],
            'trace': {
              'actionName': 'addPair',
              'inputs': [
                {'parameterId': 'x', 'nondetKey': 'a'},
                {'parameterId': 'y', 'nondetKey': 'a'},
              ],
            },
          },
        ],
      );
      expect(
        const IrLoader().loadString(jsonEncode(sharedIr))['module'],
        'sharedkey',
      );
    });

    test(
      'escapes dollar signs and avoids identical/int/bool/state shadowing in generated Dart',
      () async {
        await _ensureTempPackage();
        final coreNameIr = _baseIr(
          module: 'corenames',
          types: [
            {
              'kind': 'variant',
              'id': 'ItfInt',
              'name': 'ItfInt',
              'cases': [
                {'tag': 'Leaf', 'payload': _unitType()},
              ],
            },
          ],
          definitions: [
            {
              'kind': 'val',
              'id': 'd_int',
              'name': 'int',
              'type': _intType(),
              'value': _intLit('7'),
            },
            {
              'kind': 'val',
              'id': 'd_bool',
              'name': 'bool',
              'type': _boolType(),
              'value': _boolLit(true),
            },
            {
              'kind': 'val',
              'id': 'd_state',
              'name': 'state',
              'type': _intType(),
              'value': _intLit('3'),
            },
            {
              'kind': 'val',
              'id': 'd_msg',
              'name': 'dollarMsg',
              'type': _strType(),
              'value': {
                'kind': 'string',
                'type': _strType(),
                'value': r'$100 $state',
              },
            },
          ],
          state: [
            {
              'id': 'identical',
              'name': 'identical',
              'type': _boolType(),
              'traceKey': 'identical',
            },
            _intFieldType('total', 'total', 'total'),
            {
              'id': 'tagval',
              'name': 'tagval',
              'type': _refType('ItfInt'),
              'traceKey': 'tagval',
            },
          ],
          initial: [
            _assign('identical', {
              'kind': 'defRef',
              'type': _boolType(),
              'id': 'd_bool',
            }),
            _assign('total', {
              'kind': 'defRef',
              'type': _intType(),
              'id': 'd_state',
            }),
            _assign('tagval', {
              'kind': 'variant',
              'type': _refType('ItfInt'),
              'tag': 'Leaf',
              'payload': _unitLit(),
            }),
          ],
          actions: [
            _noArgAction(
              id: 'step',
              name: 'step',
              guard: _boolLit(true),
              updates: [
                _assign('identical', _boolLit(false)),
                _assign('total', {
                  'kind': 'binary',
                  'type': _intType(),
                  'op': 'add',
                  'left': {'kind': 'defRef', 'type': _intType(), 'id': 'd_int'},
                  'right': {
                    'kind': 'defRef',
                    'type': _intType(),
                    'id': 'd_state',
                  },
                }),
                _assign('tagval', {
                  'kind': 'variant',
                  'type': _refType('ItfInt'),
                  'tag': 'Leaf',
                  'payload': _unitLit(),
                }),
              ],
            ),
          ],
        );
        _writeModule(
          const QuintDartGenerator().generate(coreNameIr, includeMbt: true),
          _regressionDir(),
        );
        await _expectAnalyzerClean(
          'corenames.g.dart',
          'gen_regression/corenames.g.dart',
        );
        await _expectAnalyzerClean(
          'corenames.mbt.g.dart',
          'gen_regression/corenames.mbt.g.dart',
        );
      },
    );
  });

  group('PBT: identifier sanitizer (seed 0x51a7)', () {
    test('200 random strings sanitize to valid non-reserved identifiers', () {
      final rng = Random(0x51a7);
      const pattern = r'^[A-Za-z_][A-Za-z0-9_]*$';
      final validIdentifier = RegExp(pattern);
      final violations = <String>[];
      for (var iteration = 0; iteration < 200; iteration++) {
        final source = _randomIdentifierSource(rng);
        final className = const IdentifierSanitizer().className(source);
        final memberName = const IdentifierSanitizer().memberName(source);
        for (final (kind, result) in [
          ('className', className),
          ('memberName', memberName),
        ]) {
          if (!validIdentifier.hasMatch(result)) {
            violations.add(
              '[$iteration] $kind($source) -> "$result" is not a valid Dart '
              'identifier (must match $pattern)',
            );
          }
          if (_dartReservedWords.contains(result)) {
            violations.add(
              '[$iteration] $kind($source) -> "$result" is a reserved Dart '
              'keyword',
            );
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason:
            '${violations.length} of 200 random strings produced invalid '
            'identifiers; first violations:\n${violations.take(5).join('\n')}',
      );
    });
  });

  group('PBT: random valid IR (seed 0x51a7)', () {
    test('120 random modules generate byte-for-byte deterministically', () {
      final rng = Random(0x51a7);
      _pbtOutputs.clear();
      for (var iteration = 0; iteration < 120; iteration++) {
        final factory = _IrFactory(rng, 'pbt$iteration');
        final ir = factory.buildIr();
        Map<String, String> first;
        try {
          first = const QuintDartGenerator().generate(ir, includeMbt: true);
        } on IrValidationException catch (error) {
          fail(
            'random module pbt$iteration produced invalid IR: '
            '${error.code} at ${error.path}: ${error.message}\n'
            'ir: ${jsonEncode(ir)}',
          );
        }
        final second = const QuintDartGenerator().generate(
          ir,
          includeMbt: true,
        );
        expect(
          second.keys.toSet(),
          first.keys.toSet(),
          reason: 'module pbt$iteration output file sets differ',
        );
        for (final key in first.keys) {
          expect(
            second[key],
            first[key],
            reason:
                'module pbt$iteration file $key is not byte-for-byte '
                'deterministic',
          );
        }
        _pbtOutputs.add(first);
      }
      // Materialize a representative batch (every 8th module -> 15 modules).
      final target = _pbtDir();
      target.createSync(recursive: true);
      for (var i = 0; i < _pbtOutputs.length; i += 8) {
        _writeModule(_pbtOutputs[i], target);
      }
    });

    test('15 representative random modules analyze clean', () async {
      await _ensureTempPackage();
      if (_pbtOutputs.isEmpty) {
        fail('the determinism test produced no modules to analyze');
      }
      await _expectAnalyzerClean('the random module batch', 'gen_pbt');
    });
  });

  group('PBT: invalid IR fuzzing (seed 0x51a7)', () {
    test('120 mutated IR documents always throw IrValidationException', () {
      final rng = Random(0x51a7);
      final failures = <String>[];
      for (var iteration = 0; iteration < 120; iteration++) {
        final (payload, reason) = _invalidIrPayload(rng, iteration);
        try {
          const IrLoader().loadString(payload);
          failures.add('[$iteration] accepted: $reason');
        } on IrValidationException {
          // Expected: every mutated document must be rejected.
        } catch (error) {
          failures.add(
            '[$iteration] wrong error type ${error.runtimeType}: $reason\n'
            'error: $error',
          );
        }
      }
      expect(
        failures,
        isEmpty,
        reason:
            '${failures.length} of 120 mutated IR documents were not '
            'rejected with IrValidationException; first failures:\n'
            '${failures.take(5).join('\n---\n')}',
      );
    });
  });
}

// ---------------------------------------------------------------------------
// Temporary generated package management
// ---------------------------------------------------------------------------

Directory? _tempPackage;
final List<Map<String, String>> _pbtOutputs = <Map<String, String>>[];

Directory _regressionDir() => Directory('${_tempPackage!.path}/gen_regression');

Directory _pbtDir() => Directory('${_tempPackage!.path}/gen_pbt');

/// Creates the temporary package (with a path dependency on qntgen_mbt) once
/// and resolves its dependencies.
Future<void> _ensureTempPackage() async {
  if (_tempPackage != null) return;
  final dir = Directory.systemTemp.createTempSync('qntgen_dart_pbt_');
  _tempPackage = dir;
  final mbtPath = Directory('../qntgen_mbt').resolveSymbolicLinksSync();
  File('${dir.path}/pubspec.yaml').writeAsStringSync(
    'name: qntgen_dart_pbt_generated\n'
    'environment:\n'
    '  sdk: ^3.9.0\n'
    'dependencies:\n'
    '  qntgen_mbt:\n'
    '    path: $mbtPath\n',
  );
  var result = await Process.run(Platform.resolvedExecutable, [
    'pub',
    'get',
    '--offline',
  ], workingDirectory: dir.path);
  if (result.exitCode != 0) {
    result = await Process.run(Platform.resolvedExecutable, [
      'pub',
      'get',
    ], workingDirectory: dir.path);
  }
  if (result.exitCode != 0) {
    fail(
      'dart pub get failed in ${dir.path}:\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
  _writeDrivers();
}

/// Writes the generated `.g.dart` and `.mbt.g.dart` files (the generated
/// harness test file is intentionally not materialized).
void _writeModule(Map<String, String> outputs, Directory target) {
  if (!target.existsSync()) target.createSync(recursive: true);
  for (final entry in outputs.entries) {
    if (entry.key.endsWith('_mbt_test.dart')) continue;
    File('${target.path}/${entry.key}').writeAsStringSync(entry.value);
  }
}

Future<void> _expectAnalyzerClean(String what, String targetPath) async {
  final result = await Process.run(Platform.resolvedExecutable, [
    'analyze',
    targetPath,
  ], workingDirectory: _tempPackage!.path);
  final output = '${result.stdout}${result.stderr}';
  if (result.exitCode != 0) {
    fail('$what failed dart analyze (exit ${result.exitCode}):\n$output');
  }
  final findings = output
      .split('\n')
      .where(
        (line) =>
            line.contains(' error - ') ||
            line.contains(' warning - ') ||
            line.contains(' info - '),
      )
      .toList();
  expect(findings, isEmpty, reason: '$what has analyzer findings:\n$findings');
}

Future<String> _runDriver(String entryRelativePath) async {
  final result = await Process.run(Platform.resolvedExecutable, [
    'run',
    entryRelativePath,
  ], workingDirectory: _tempPackage!.path);
  if (result.exitCode != 0) {
    fail(
      'dart run $entryRelativePath failed (exit ${result.exitCode}):\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
  return result.stdout as String;
}

Future<void> _runVariantActionParameterE2e() async {
  final repoRoot = Directory.current.parent.parent;
  final temporary = Directory.systemTemp.createTempSync(
    'qntgen_variant_param_e2e_',
  );
  try {
    final spec = File('${temporary.path}/variant_param.qnt')
      ..writeAsStringSync('''module variant_param {
  type Input = { tag: int }
  type Pair = { tag: str, value: int }
  type Choice = Idle | Amount(int)
  var choice: Choice

  action init = choice' = Idle

  action applyChoice(c: Choice, input: Input, pair: Pair): bool = all {
    input.tag == pair.value,
    choice' = c,
  }

  action reset = choice' = Idle

  action step = any {
    {
      nondet c = oneOf(Set(Idle, Amount(1), Amount(2)))
      nondet input = oneOf(Set({ tag: 1 }))
      nondet pair = oneOf(Set({ tag: "Some", value: 1 }))
      applyChoice(c, input, pair)
    },
    reset,
  }
}
''');
    final ir = '${temporary.path}/variant_param.ir.json';
    final traceDirectory = Directory('${temporary.path}/traces')
      ..createSync(recursive: true);
    final outputDirectory = '${temporary.path}/lib/generated';
    final testDirectory = '${temporary.path}/test/generated';
    final mbtPackage = Directory('${repoRoot.path}/packages/qntgen_mbt');
    const packageName = 'variant_param_e2e';

    await _runExternal('pnpm', ['--filter', 'qntgen', 'build'], repoRoot.path);
    await _runExternal('node', [
      '${repoRoot.path}/packages/qntgen/dist/cli/index.js',
      'compile',
      spec.path,
      '--main',
      'variant_param',
      '--out',
      ir,
    ], repoRoot.path);
    await _runExternal('pnpm', [
      'exec',
      'quint',
      'run',
      spec.path,
      '--main',
      'variant_param',
      '--mbt',
      '--seed=0x51a7',
      '--max-steps=8',
      '--n-traces=8',
      '--max-samples=100',
      '--out-itf=${traceDirectory.path}/variant_{seq}.itf.json',
    ], repoRoot.path);

    await _runExternal(Platform.resolvedExecutable, [
      'run',
      'bin/generate.dart',
      '--ir',
      ir,
      '--out',
      outputDirectory,
      '--test-out',
      testDirectory,
      '--package-name',
      packageName,
    ], '${repoRoot.path}/packages/qntgen_dart');

    File('${temporary.path}/pubspec.yaml').writeAsStringSync(
      '''name: $packageName
environment:
  sdk: ^3.9.0
dependencies:
  qntgen_mbt:
    path: ${mbtPackage.resolveSymbolicLinksSync()}
dev_dependencies:
  test: ^1.34.0
''',
    );
    var pubGet = await Process.run(Platform.resolvedExecutable, [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: temporary.path);
    if (pubGet.exitCode != 0) {
      pubGet = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: temporary.path);
    }
    _expectProcessSuccess('dart pub get', pubGet);

    final testResult = await Process.run(
      Platform.resolvedExecutable,
      ['test', 'test/generated/variant_param_mbt_test.dart'],
      workingDirectory: temporary.path,
      environment: {
        ...Platform.environment,
        'QUINT_MBT_TRACE_DIR': traceDirectory.path,
      },
    );
    _expectProcessSuccess('generated variant MBT test', testResult);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync(recursive: true);
  }
}

Future<void> _runExternal(
  String executable,
  List<String> arguments,
  String workingDirectory,
) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: workingDirectory,
  );
  _expectProcessSuccess('$executable ${arguments.join(' ')}', result);
}

void _expectProcessSuccess(String description, ProcessResult result) {
  if (result.exitCode != 0) {
    fail(
      '$description failed (exit ${result.exitCode}):\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
}

// ---------------------------------------------------------------------------
// Shared IR building blocks
// ---------------------------------------------------------------------------

typedef IrType = Map<String, Object?>;

IrType _intType() => const {'kind': 'int'};
IrType _boolType() => const {'kind': 'bool'};
IrType _strType() => const {'kind': 'str'};
IrType _unitType() => const {'kind': 'unit'};
IrType _refType(String id) => {'kind': 'typeRef', 'id': id};

String _typeKey(Object? type) =>
    type is! Map ? '?' : '${type['kind']}:${type['id'] ?? ''}';

IrObject _src() => {
  'quintVersion': '0.35.1',
  'generatorVersion': '0.1.0',
  'fingerprint':
      '839bac5b5ce2a0002c2216221228213c3d762163e2f58800963d52e1ecfc1d95',
  'mainFile': 'gen/generated.qnt',
};

IrObject _intLit(String value) => {
  'kind': 'integer',
  'type': _intType(),
  'value': value,
};
IrObject _boolLit(bool value) => {
  'kind': 'boolean',
  'type': _boolType(),
  'value': value,
};
IrObject _strLit(String value) => {
  'kind': 'string',
  'type': _strType(),
  'value': value,
};
IrObject _unitLit() => {'kind': 'unit', 'type': _unitType()};
IrObject _stateRef(String id, {IrType? type}) => {
  'kind': 'stateRef',
  'type': type ?? _intType(),
  'id': id,
};
IrObject _paramRef(String id, {IrType? type}) => {
  'kind': 'paramRef',
  'type': type ?? _intType(),
  'id': id,
};
IrObject _localRef(String id, {IrType? type}) => {
  'kind': 'localRef',
  'type': type ?? _intType(),
  'id': id,
};
IrObject _bin(
  String op,
  IrObject left,
  IrObject right, {
  required IrType type,
}) => {'kind': 'binary', 'type': type, 'op': op, 'left': left, 'right': right};
IrObject _add(IrObject left, IrObject right) =>
    _bin('add', left, right, type: _intType());
IrObject _unary(String op, IrObject operand, {required IrType type}) => {
  'kind': 'unary',
  'type': type,
  'op': op,
  'operand': operand,
};
IrObject _if(
  IrObject condition,
  IrObject then,
  IrObject otherwise, {
  required IrType type,
}) => {
  'kind': 'if',
  'type': type,
  'condition': condition,
  'then': then,
  'else': otherwise,
};
IrObject _let(
  String id,
  IrObject value,
  IrObject body, {
  required IrType type,
}) => {'kind': 'let', 'type': type, 'id': id, 'value': value, 'body': body};
IrObject _field(IrObject record, String name, {required IrType type}) => {
  'kind': 'field',
  'type': type,
  'record': record,
  'name': name,
};
IrObject _assign(String fieldId, IrObject value) => {
  'fieldId': fieldId,
  'value': value,
};
IrType _intFieldType(String id, String name, String traceKey) => {
  'id': id,
  'name': name,
  'type': _intType(),
  'traceKey': traceKey,
};
IrObject _noArgAction({
  required String id,
  required String name,
  required IrObject guard,
  required List<Object?> updates,
  List<Object?> parameters = const [],
  List<Object?> inputs = const [],
}) => {
  'id': id,
  'name': name,
  'parameters': parameters,
  'guard': guard,
  'updates': updates,
  'trace': {'actionName': name, 'inputs': inputs},
};

IrObject _baseIr({
  required String module,
  required List<Object?> types,
  required List<Object?> definitions,
  required List<Object?> state,
  required List<Object?> initial,
  required List<Object?> actions,
}) => {
  'irVersion': '0.2',
  'module': module,
  'source': _src(),
  'types': types,
  'definitions': definitions,
  'state': state,
  'initial': initial,
  'actions': actions,
};

// ---------------------------------------------------------------------------
// Regression modules
// ---------------------------------------------------------------------------

/// `let` shadowing: `val x = 1; val x = x + 1; x` plus lets whose IR ID is
/// `state` / `event` inside an action that also reads the real state.
IrObject _letmodIr() => _baseIr(
  module: 'letmod',
  types: [],
  definitions: [],
  state: [_intFieldType('count', 'count', 'count')],
  initial: [_assign('count', _intLit('10'))],
  actions: [
    _noArgAction(
      id: 'shadow',
      name: 'shadow',
      guard: _boolLit(true),
      updates: [
        _assign(
          'count',
          _let(
            'x',
            _intLit('1'),
            _let(
              'x',
              _add(_localRef('x'), _intLit('1')),
              _localRef('x'),
              type: _intType(),
            ),
            type: _intType(),
          ),
        ),
      ],
    ),
    _noArgAction(
      id: 'stateLet',
      name: 'stateLet',
      guard: _boolLit(true),
      updates: [
        _assign(
          'count',
          _let(
            'state',
            _intLit('5'),
            _add(_localRef('state'), _stateRef('count')),
            type: _intType(),
          ),
        ),
      ],
    ),
    _noArgAction(
      id: 'eventLet',
      name: 'eventLet',
      guard: _boolLit(true),
      updates: [
        _assign(
          'count',
          _let(
            'event',
            _intLit('3'),
            _add(_localRef('event'), _stateRef('count')),
            type: _intType(),
          ),
        ),
      ],
    ),
  ],
);

/// An action whose parameters are named `state` and `event`; `reduce` must
/// still compile and the event must keep its public fields.
IrObject _statemodIr() => _baseIr(
  module: 'statemod',
  types: [],
  definitions: [],
  state: [_intFieldType('count', 'count', 'count')],
  initial: [_assign('count', _intLit('10'))],
  actions: [
    _noArgAction(
      id: 'setBoth',
      name: 'setBoth',
      guard: _boolLit(true),
      parameters: [
        {'id': 'state', 'name': 'state', 'type': _intType()},
        {'id': 'event', 'name': 'event', 'type': _intType()},
      ],
      inputs: [
        {'parameterId': 'state', 'nondetKey': 's'},
        {'parameterId': 'event', 'nondetKey': 'e'},
      ],
      updates: [
        _assign(
          'count',
          _add(
            _add(_stateRef('count'), _paramRef('state')),
            _paramRef('event'),
          ),
        ),
      ],
    ),
  ],
);

/// State and record fields named `other`; `operator ==` must compare
/// structurally in both directions.
IrObject _othermodIr() => _baseIr(
  module: 'othermod',
  types: [
    {
      'kind': 'record',
      'id': 'Box',
      'name': 'box',
      'fields': [
        {'name': 'other', 'type': _intType()},
        {'name': 'plain', 'type': _boolType()},
      ],
    },
  ],
  definitions: [],
  state: [
    _intFieldType('other', 'other', 'other'),
    {'id': 'box', 'name': 'box', 'type': _refType('Box'), 'traceKey': 'box'},
  ],
  initial: [
    _assign('other', _intLit('0')),
    _assign('box', {
      'kind': 'record',
      'type': _refType('Box'),
      'fields': [
        {'name': 'other', 'value': _intLit('7')},
        {'name': 'plain', 'value': _boolLit(true)},
      ],
    }),
  ],
  actions: [
    _noArgAction(
      id: 'bump',
      name: 'bump',
      guard: _boolLit(true),
      updates: [
        _assign('other', _add(_stateRef('other'), _intLit('1'))),
        _assign('box', _stateRef('box', type: _refType('Box'))),
      ],
    ),
    _noArgAction(
      id: 'copyField',
      name: 'copyField',
      guard: _boolLit(true),
      updates: [
        _assign(
          'other',
          _field(
            _stateRef('box', type: _refType('Box')),
            'other',
            type: _intType(),
          ),
        ),
        _assign('box', _stateRef('box', type: _refType('Box'))),
      ],
    ),
  ],
);

/// `implies` and `iff` over compound operands: L = p && q, R = !p || q.
IrObject _logicmodIr() {
  IrObject left() => _bin(
    'and',
    _paramRef('p', type: _boolType()),
    _paramRef('q', type: _boolType()),
    type: _boolType(),
  );
  IrObject right() => _bin(
    'or',
    _unary('not', _paramRef('p', type: _boolType()), type: _boolType()),
    _paramRef('q', type: _boolType()),
    type: _boolType(),
  );
  return _baseIr(
    module: 'logicmod',
    types: [],
    definitions: [],
    state: [_intFieldType('count', 'count', 'count')],
    initial: [_assign('count', _intLit('0'))],
    actions: [
      _noArgAction(
        id: 'probe',
        name: 'probe',
        guard: _boolLit(true),
        parameters: [
          {'id': 'p', 'name': 'p', 'type': _boolType()},
          {'id': 'q', 'name': 'q', 'type': _boolType()},
        ],
        inputs: [
          {'parameterId': 'p', 'nondetKey': 'p'},
          {'parameterId': 'q', 'nondetKey': 'q'},
        ],
        updates: [
          _assign(
            'count',
            _add(
              _if(
                _bin('implies', left(), right(), type: _boolType()),
                _intLit('2'),
                _intLit('0'),
                type: _intType(),
              ),
              _if(
                _bin('iff', left(), right(), type: _boolType()),
                _intLit('1'),
                _intLit('0'),
                type: _intType(),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Regression drivers
// ---------------------------------------------------------------------------

const _driverLetmod = '''
import 'letmod.g.dart';

void main() {
  const machine = LetmodMachine();
  final initial = machine.initial();
  void check(String label, Object actual, Object expected) {
    if (actual != expected) {
      throw StateError('\$label: expected \$expected, got \$actual');
    }
  }

  final shadow = machine.reduce(initial, const Shadow());
  if (shadow is! Applied) throw StateError('shadow was rejected');
  check('val x = 1; val x = x + 1; x', shadow.state.count, BigInt.two);

  final stateLet = machine.reduce(initial, const StateLet());
  if (stateLet is! Applied) throw StateError('stateLet was rejected');
  check('let state = 5 in state + count', stateLet.state.count, BigInt.from(15));

  final eventLet = machine.reduce(initial, const EventLet());
  if (eventLet is! Applied) throw StateError('eventLet was rejected');
  check('let event = 3 in event + count', eventLet.state.count, BigInt.from(13));
  print('letmod OK');
}
''';

const _driverStatemod = '''
import 'statemod.g.dart';

void main() {
  const machine = StatemodMachine();
  final initial = machine.initial();
  if (initial.count != BigInt.from(10)) {
    throw StateError('initial count: \${initial.count}');
  }
  final event = SetBoth(state: BigInt.from(3), event: BigInt.from(4));  if (event.state != BigInt.from(3) || event.event != BigInt.from(4)) {
    throw StateError('public fields state/event were not preserved');
  }
  final result = machine.reduce(initial, event);
  if (result is! Applied) throw StateError('setBoth was rejected');
  if (result.state.count != BigInt.from(17)) {
    throw StateError('count = 10 + 3 + 4 evaluated to \${result.state.count}');
  }
  print('statemod OK');
}
''';

const _driverOthermod = '''
import 'othermod.g.dart';

void main() {
  const machine = OthermodMachine();
  final initial = machine.initial();
  if (initial.box.other != BigInt.from(7) || !initial.box.plain) {
    throw StateError('unexpected initial record');
  }

  final a = OthermodState(
    other: BigInt.from(5),
    box: Box(other: BigInt.one, plain: true),
  );
  final b = OthermodState(
    other: BigInt.from(5),
    box: Box(other: BigInt.one, plain: true),
  );
  final c = OthermodState(
    other: BigInt.from(6),
    box: Box(other: BigInt.one, plain: true),
  );
  if (a != b) throw StateError('state == must be true for equal instances');
  if (a == c) throw StateError('state == must be false for unequal instances');
  if (a.hashCode != b.hashCode) throw StateError('state hashCode contract');

  final r1 = Box(other: BigInt.one, plain: true);
  final r2 = Box(other: BigInt.one, plain: true);
  final r3 = Box(other: BigInt.two, plain: true);
  if (r1 != r2) throw StateError('record == must be true for equal instances');
  if (r1 == r3) {
    throw StateError('record == must be false for unequal instances');
  }
  if (r1.hashCode != r2.hashCode) throw StateError('record hashCode contract');
  if (r1.other != BigInt.one) throw StateError('record field access');

  final bumped = machine.reduce(initial, const Bump());
  if (bumped is! Applied) throw StateError('bump was rejected');
  if (bumped.state.other != BigInt.one) {
    throw StateError('bump other: \${bumped.state.other}');
  }
  if (bumped.state.box != Box(other: BigInt.from(7), plain: true)) {
    throw StateError('bump box: \${bumped.state.box}');
  }

  final copied = machine.reduce(initial, const CopyField());
  if (copied is! Applied) throw StateError('copyField was rejected');
  if (copied.state.other != BigInt.from(7)) {
    throw StateError('copyField other: \${copied.state.other}');
  }
  print('othermod OK');
}
''';

const _driverLogicmod = '''
import 'logicmod.g.dart';

void main() {
  const machine = LogicmodMachine();
  for (final p in [false, true]) {
    for (final q in [false, true]) {
      final result = machine.reduce(machine.initial(), Probe(p: p, q: q));
      if (result is! Applied) throw StateError('probe(\$p, \$q) was rejected');
      print('\$p,\$q,\${result.state.count}');
    }
  }
  print('logicmod OK');
}
''';

void _writeDrivers() {
  final target = _regressionDir()..createSync(recursive: true);
  File('${target.path}/driver_letmod.dart').writeAsStringSync(_driverLetmod);
  File(
    '${target.path}/driver_statemod.dart',
  ).writeAsStringSync(_driverStatemod);
  File(
    '${target.path}/driver_othermod.dart',
  ).writeAsStringSync(_driverOthermod);
  File(
    '${target.path}/driver_logicmod.dart',
  ).writeAsStringSync(_driverLogicmod);
}

// ---------------------------------------------------------------------------
// Identifier sanitizer PBT
// ---------------------------------------------------------------------------

const _keywordSources = <String>[
  'assert',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'is',
  'new',
  'null',
  'rethrow',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
  'abstract',
  'as',
  'covariant',
  'deferred',
  'dynamic',
  'export',
  'extension',
  'external',
  'factory',
  'get',
  'hide',
  'implements',
  'import',
  'interface',
  'late',
  'library',
  'mixin',
  'of',
  'operator',
  'part',
  'required',
  'set',
  'show',
  'static',
  'typedef',
  'when',
  'yield',
  'async',
  'await',
  'augment',
  'macro',
  'base',
  'sealed',
  'Function',
];

const _objectMethodSources = <String>[
  'toString',
  'hashCode',
  'runtimeType',
  'noSuchMethod',
  'copyWith',
  '==',
  'state',
  'event',
  'other',
  'value',
  'tag',
];

const _caseSources = <String>[
  'fooBar',
  'HTTPServerError',
  'id2name',
  'XMLHttpRequest',
  'aB',
  'snake_case',
  'SCREAMING_SNAKE',
  'kebab-case',
  'dot.name',
  'sp ace',
  '0',
  '123',
  '9lives',
  '1a',
  '',
  '__',
  '_',
  'x',
  'X',
  'Öl',
  '日本語',
  '🦕',
];

/// Dart words that may never be used as identifiers at all.
const _dartReservedWords = <String>{
  'assert',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'is',
  'new',
  'null',
  'rethrow',
  'return',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
  'async',
  'await',
  'yield',
};

String _randomIdentifierSource(Random rng) {
  switch (rng.nextInt(6)) {
    case 0:
      return _keywordSources[rng.nextInt(_keywordSources.length)];
    case 1:
      return _objectMethodSources[rng.nextInt(_objectMethodSources.length)];
    case 2:
      return _caseSources[rng.nextInt(_caseSources.length)];
    case 3:
      return '';
    case 4:
      const punctuation = r'!@#$%^&*()-+=[{}];:,.<>?/|~`" \t';
      final length = 1 + rng.nextInt(12);
      return List.generate(
        length,
        (_) => punctuation[rng.nextInt(punctuation.length)],
      ).join();
    default:
      const alphanumeric = 'abcXYZ019_';
      final length = 1 + rng.nextInt(10);
      return List.generate(
        length,
        (_) => alphanumeric[rng.nextInt(alphanumeric.length)],
      ).join();
  }
}

// ---------------------------------------------------------------------------
// Random valid IR generation
// ---------------------------------------------------------------------------

class _Scope {
  _Scope({
    required this.stateAllowed,
    this.params = const <String, IrType>{},
    this.locals = const <String, IrType>{},
  });

  final bool stateAllowed;
  final Map<String, IrType> params;
  final Map<String, IrType> locals;

  _Scope withLocal(String id, IrType type) {
    final next = Map<String, IrType>.of(locals)..[id] = type;
    return _Scope(stateAllowed: stateAllowed, params: params, locals: next);
  }
}

class _IrFactory {
  _IrFactory(this.rng, this.moduleName);

  final Random rng;
  final String moduleName;
  final List<IrObject> _types = <IrObject>[];
  final List<IrObject> _vals = <IrObject>[];
  final List<IrObject> _defs = <IrObject>[];
  Map<String, List<String>> _stateIdsByTypeKey = <String, List<String>>{};
  var _letCounter = 0;

  IrObject buildIr() {
    _buildTypes();
    _buildDefinitions();
    final state = _buildState();
    final initial = <Object?>[
      for (final field in state)
        _assign(
          field['id'] as String,
          _genExpr(field['type'] as IrType, _Scope(stateAllowed: false), 2),
        ),
    ];
    final actions = _buildActions(state);
    return _baseIr(
      module: moduleName,
      types: List<Object?>.of(_types),
      definitions: List<Object?>.of([..._vals, ..._defs]),
      state: List<Object?>.of(state),
      initial: initial,
      actions: actions,
    );
  }

  // -- types ---------------------------------------------------------------

  IrType _pickType({int? declaredUpTo}) {
    final candidates = declaredUpTo == null
        ? _types
        : _types.sublist(0, declaredUpTo);
    if (candidates.isNotEmpty && rng.nextInt(10) < 3) {
      return _refType(
        candidates[rng.nextInt(candidates.length)]['id'] as String,
      );
    }
    return [_intType(), _boolType(), _strType(), _unitType()][rng.nextInt(4)];
  }

  void _buildTypes() {
    final count = rng.nextInt(3);
    for (var i = 0; i < count; i++) {
      final id = 'T$i';
      final fieldNames = const ['a', 'b', 'other', 'inner'];
      if (rng.nextBool()) {
        final fieldCount = 1 + rng.nextInt(3);
        final used = <String>{};
        final fields = <Object?>[];
        var attempts = 0;
        while (fields.length < fieldCount && attempts++ < 40) {
          final name = fieldNames[rng.nextInt(fieldNames.length)];
          if (!used.add(name)) continue;
          fields.add({'name': name, 'type': _pickType(declaredUpTo: i)});
        }
        _types.add({
          'kind': 'record',
          'id': id,
          'name': 'rec$i',
          'fields': fields,
        });
      } else {
        final caseCount = 1 + rng.nextInt(3);
        final cases = <Object?>[
          for (var c = 0; c < caseCount; c++)
            {'tag': 'Tag${i}_$c', 'payload': _pickType(declaredUpTo: i)},
        ];
        _types.add({
          'kind': 'variant',
          'id': id,
          'name': 'var$i',
          'cases': cases,
        });
      }
    }
  }

  // -- definitions ----------------------------------------------------------

  void _buildDefinitions() {
    final valCount = rng.nextInt(2);
    for (var i = 0; i < valCount; i++) {
      final type = _pickType();
      _vals.add({
        'kind': 'val',
        'id': 'val$i',
        'name': 'val$i',
        'type': type,
        'value': _genExpr(type, _Scope(stateAllowed: false), 2),
      });
    }
    final defCount = rng.nextInt(2);
    for (var i = 0; i < defCount; i++) {
      final paramCount = rng.nextInt(3);
      final parameters = <Map<String, Object?>>[
        for (var p = 0; p < paramCount; p++)
          {'id': 'p$p', 'name': 'p$p', 'type': _pickType()},
      ];
      final paramTypes = <String, IrType>{
        for (final parameter in parameters)
          parameter['id'] as String: parameter['type'] as IrType,
      };
      final returnType = _pickType();
      _defs.add({
        'kind': 'def',
        'id': 'def$i',
        'name': 'def$i',
        'parameters': parameters,
        'returnType': returnType,
        'body': _genExpr(
          returnType,
          _Scope(stateAllowed: false, params: paramTypes),
          2,
        ),
      });
    }
  }

  // -- state and actions ----------------------------------------------------

  List<IrObject> _buildState() {
    final names = ['count', 'other', 'flag', 'label', 'box']..shuffle(rng);
    final fieldCount = 2 + rng.nextInt(3);
    final fields = <IrObject>[
      for (var i = 0; i < fieldCount; i++)
        {
          'id': 's$i',
          'name': names[i],
          'type': _pickType(),
          'traceKey': names[i],
        },
    ];
    _stateIdsByTypeKey = <String, List<String>>{};
    for (final field in fields) {
      _stateIdsByTypeKey
          .putIfAbsent(_typeKey(field['type']), () => <String>[])
          .add(field['id'] as String);
    }
    return fields;
  }

  List<Object?> _buildActions(List<IrObject> state) {
    final actionCount = 1 + rng.nextInt(3);
    final actions = <Object?>[];
    for (var i = 0; i < actionCount; i++) {
      final paramCount = rng.nextInt(3);
      final parameters = <Map<String, Object?>>[
        for (var p = 0; p < paramCount; p++)
          {'id': 'p$p', 'name': 'p$p', 'type': _pickType()},
      ];
      final paramTypes = <String, IrType>{
        for (final parameter in parameters)
          parameter['id'] as String: parameter['type'] as IrType,
      };
      final scope = _Scope(stateAllowed: true, params: paramTypes);
      actions.add({
        'id': 'act$i',
        'name': 'act$i',
        'parameters': parameters,
        'guard': _genExpr(_boolType(), scope, 2),
        'updates': <Object?>[
          for (final field in state)
            _assign(
              field['id'] as String,
              _genExpr(field['type'] as IrType, scope, 2),
            ),
        ],
        'trace': {
          'actionName': 'act$i',
          'inputs': <Object?>[
            for (final parameter in parameters)
              {'parameterId': parameter['id'], 'nondetKey': parameter['id']},
          ],
        },
      });
    }
    return actions;
  }

  // -- expressions ----------------------------------------------------------

  IrObject _genExpr(IrType type, _Scope scope, int depth) {
    final key = _typeKey(type);
    final recordDecl = _typedDecl(type, 'record');
    final variantDecl = _typedDecl(type, 'variant');
    final choices = <int>[];
    void allow(int choice) => choices.add(choice);

    // Leaves always terminate.
    if (key == 'int:' || key == 'bool:' || key == 'str:' || key == 'unit:') {
      allow(0);
      allow(0); // literals are common
    }
    if (scope.stateAllowed &&
        (_stateIdsByTypeKey[key] ?? const <String>[]).isNotEmpty) {
      allow(1);
    }
    if (scope.params.values.any((t) => _typeKey(t) == key)) allow(2);
    if (scope.locals.values.any((t) => _typeKey(t) == key)) allow(3);
    if (_vals.any((v) => _typeKey(v['type']) == key)) allow(4);

    // Compound expressions recurse with depth - 1 and are gated on depth so
    // generation always terminates.
    final inner = depth - 1;
    if (depth >= 1) {
      if (recordDecl != null) allow(5);
      if (variantDecl != null) allow(6);
      if (_defs.any((d) => _typeKey(d['returnType']) == key)) allow(7);
      if (key == 'int:' || key == 'bool:') {
        allow(8);
        allow(9); // binary operators always yield int or bool
      }
      allow(10);
      allow(11);
    } else if (choices.isEmpty) {
      // A named type without any available leaf: construct a value directly.
      // Types only reference earlier types, so this terminates.
      if (recordDecl != null) {
        return _constructRecord(recordDecl, type, scope, 0);
      }
      return _constructVariant(variantDecl!, type, scope, 0);
    }
    switch (choices[rng.nextInt(choices.length)]) {
      case 0:
        return _literal(type, key);
      case 1:
        final ids = _stateIdsByTypeKey[key]!;
        return {
          'kind': 'stateRef',
          'type': type,
          'id': ids[rng.nextInt(ids.length)],
        };
      case 2:
        final ids = scope.params.entries
            .where((entry) => _typeKey(entry.value) == key)
            .map((entry) => entry.key)
            .toList();
        return {
          'kind': 'paramRef',
          'type': type,
          'id': ids[rng.nextInt(ids.length)],
        };
      case 3:
        final ids = scope.locals.entries
            .where((entry) => _typeKey(entry.value) == key)
            .map((entry) => entry.key)
            .toList();
        return {
          'kind': 'localRef',
          'type': type,
          'id': ids[rng.nextInt(ids.length)],
        };
      case 4:
        final candidates = _vals
            .where((v) => _typeKey(v['type']) == key)
            .toList();
        final selected = candidates[rng.nextInt(candidates.length)];
        return {'kind': 'defRef', 'type': type, 'id': selected['id']};
      case 5:
        return _constructRecord(recordDecl!, type, scope, inner);
      case 6:
        return _constructVariant(variantDecl!, type, scope, inner);
      case 7:
        final candidates = _defs
            .where((d) => _typeKey(d['returnType']) == key)
            .toList();
        final selected = candidates[rng.nextInt(candidates.length)];
        return {
          'kind': 'call',
          'type': type,
          'definitionId': selected['id'],
          'arguments': <Object?>[
            for (final parameter in selected['parameters'] as List<Object?>)
              _genExpr((parameter as IrObject)['type'] as IrType, scope, inner),
          ],
        };
      case 8:
        return key == 'int:'
            ? _unary(
                'neg',
                _genExpr(_intType(), scope, inner),
                type: _intType(),
              )
            : _unary(
                'not',
                _genExpr(_boolType(), scope, inner),
                type: _boolType(),
              );
      case 9:
        return _binary(type, key, scope, inner);
      case 10:
        return {
          'kind': 'if',
          'type': type,
          'condition': _genExpr(_boolType(), scope, inner),
          'then': _genExpr(type, scope, inner),
          'else': _genExpr(type, scope, inner),
        };
      case 11:
        final localId = 'x${_letCounter++}';
        final valueType = _pickType();
        return {
          'kind': 'let',
          'type': type,
          'id': localId,
          'value': _genExpr(valueType, scope, inner),
          'body': _genExpr(type, scope.withLocal(localId, valueType), inner),
        };
      default:
        // Unreachable for well-formed choice sets; fall back to a value of
        // the requested type.
        if (recordDecl != null) {
          return _constructRecord(recordDecl, type, scope, inner);
        }
        if (variantDecl != null) {
          return _constructVariant(variantDecl, type, scope, inner);
        }
        return _literal(type, key);
    }
  }

  IrObject _binary(IrType type, String key, _Scope scope, int inner) {
    if (key == 'int:') {
      const ops = ['add', 'sub', 'mul'];
      final op = ops[rng.nextInt(ops.length)];
      return _bin(
        op,
        _genExpr(_intType(), scope, inner),
        _genExpr(_intType(), scope, inner),
        type: _intType(),
      );
    }
    final roll = rng.nextInt(3);
    if (roll == 0) {
      const ops = ['and', 'or', 'implies', 'iff'];
      final op = ops[rng.nextInt(ops.length)];
      return _bin(
        op,
        _genExpr(_boolType(), scope, inner),
        _genExpr(_boolType(), scope, inner),
        type: _boolType(),
      );
    }
    if (roll == 1) {
      const ops = ['lt', 'lte', 'gt', 'gte'];
      final op = ops[rng.nextInt(ops.length)];
      return _bin(
        op,
        _genExpr(_intType(), scope, inner),
        _genExpr(_intType(), scope, inner),
        type: _boolType(),
      );
    }
    // Equality works on every supported operand type; sometimes operands are
    // record field accesses, which exercise the `field` expression kind.
    const ops = ['eq', 'neq'];
    final op = ops[rng.nextInt(ops.length)];
    final recordDecls = _types
        .where((declared) => declared['kind'] == 'record')
        .toList();
    if (recordDecls.isNotEmpty && rng.nextBool()) {
      final decl = recordDecls[rng.nextInt(recordDecls.length)];
      final fields = decl['fields'] as List<Object?>;
      final target = fields[rng.nextInt(fields.length)] as IrObject;
      IrObject access() => {
        'kind': 'field',
        'type': target['type'],
        'record': _genExpr(_refType(decl['id'] as String), scope, inner),
        'name': target['name'],
      };
      return _bin(op, access(), access(), type: _boolType());
    }
    final operandTypes = <IrType>[
      _intType(),
      _boolType(),
      _strType(),
      _unitType(),
      for (final declared in _types) _refType(declared['id'] as String),
    ];
    final operandType = operandTypes[rng.nextInt(operandTypes.length)];
    return _bin(
      op,
      _genExpr(operandType, scope, inner),
      _genExpr(operandType, scope, inner),
      type: _boolType(),
    );
  }

  IrObject _literal(IrType type, String key) {
    switch (key) {
      case 'int:':
        return _intLit(_randomIntLiteral(rng));
      case 'bool:':
        return _boolLit(rng.nextBool());
      case 'str:':
        const pool = [
          'x',
          '',
          'hello world',
          'üñï — 🦕',
          'line\nbreak',
          '"quoted"',
          'mbt::x',
          'tab\there',
        ];
        return _strLit(pool[rng.nextInt(pool.length)]);
      default:
        return _unitLit();
    }
  }

  IrObject _constructRecord(
    IrObject decl,
    IrType type,
    _Scope scope,
    int inner,
  ) {
    final fields = <Object?>[
      for (final field in decl['fields'] as List<Object?>)
        {
          'name': (field as IrObject)['name'],
          'value': _genExpr(field['type'] as IrType, scope, inner),
        },
    ];
    return {'kind': 'record', 'type': type, 'fields': fields};
  }

  IrObject _constructVariant(
    IrObject decl,
    IrType type,
    _Scope scope,
    int inner,
  ) {
    final cases = decl['cases'] as List<Object?>;
    final selected = cases[rng.nextInt(cases.length)] as IrObject;
    return {
      'kind': 'variant',
      'type': type,
      'tag': selected['tag'],
      'payload': _genExpr(selected['payload'] as IrType, scope, inner),
    };
  }

  IrObject? _typedDecl(IrType type, String kind) {
    if (type['kind'] != 'typeRef') return null;
    final id = type['id'];
    for (final candidate in _types) {
      if (candidate['id'] == id && candidate['kind'] == kind) return candidate;
    }
    return null;
  }
}

String _randomIntLiteral(Random rng) {
  if (rng.nextInt(10) == 0) return '0';
  final digits = 1 + rng.nextInt(20);
  final buffer = StringBuffer();
  if (digits == 1) {
    buffer.write(rng.nextInt(10));
  } else {
    buffer.write(1 + rng.nextInt(9));
    for (var digit = 1; digit < digits; digit++) {
      buffer.write(rng.nextInt(10));
    }
  }
  final magnitude = buffer.toString();
  // The IR rejects "-0"; zero is always rendered without a sign.
  return magnitude == '0' ? '0' : (rng.nextBool() ? magnitude : '-$magnitude');
}

// ---------------------------------------------------------------------------
// Invalid IR fuzzing
// ---------------------------------------------------------------------------

final String _counterFixtureText = File(
  '../../ir/examples/counter.ir.json',
).readAsStringSync();

Map<String, Object?> _counterCopy() =>
    jsonDecode(_counterFixtureText) as Map<String, Object?>;

(String, String) _mutatedCounter(
  void Function(Map<String, Object?>) mutate,
  String reason,
) {
  final copy = _counterCopy();
  mutate(copy);
  return (jsonEncode(copy), reason);
}

IrObject _twoFieldIr({
  List<Object?>? types,
  List<Object?>? definitions,
  List<Object?>? state,
  List<Object?>? initial,
  List<Object?>? actions,
}) => _baseIr(
  module: 'twofield',
  types: types ?? [],
  definitions: definitions ?? [],
  state:
      state ??
      [
        _intFieldType('alpha', 'alpha', 'alpha'),
        _intFieldType('beta', 'beta', 'beta'),
      ],
  initial:
      initial ??
      [_assign('alpha', _intLit('0')), _assign('beta', _intLit('0'))],
  actions:
      actions ??
      [
        _noArgAction(
          id: 'set',
          name: 'set',
          guard: _boolLit(true),
          updates: [
            _assign('alpha', _intLit('1')),
            _assign('beta', _intLit('2')),
          ],
        ),
      ],
);

IrObject _recordIr() {
  IrObject recordValue(List<Object?> fields) => {
    'kind': 'record',
    'type': _refType('Box'),
    'fields': fields,
  };
  return _baseIr(
    module: 'recordmod',
    types: [
      {
        'kind': 'record',
        'id': 'Box',
        'name': 'box',
        'fields': [
          {'name': 'a', 'type': _intType()},
          {'name': 'b', 'type': _boolType()},
        ],
      },
    ],
    definitions: [],
    state: [
      {'id': 'box', 'name': 'box', 'type': _refType('Box'), 'traceKey': 'box'},
    ],
    initial: [
      _assign(
        'box',
        recordValue([
          {'name': 'a', 'value': _intLit('0')},
          {'name': 'b', 'value': _boolLit(false)},
        ]),
      ),
    ],
    actions: [
      _noArgAction(
        id: 'set',
        name: 'set',
        guard: _boolLit(true),
        updates: [
          _assign(
            'box',
            recordValue([
              {'name': 'a', 'value': _intLit('1')},
              {'name': 'b', 'value': _boolLit(true)},
            ]),
          ),
        ],
      ),
    ],
  );
}

IrObject _variantIr({List<Object?>? cases}) => _baseIr(
  module: 'variantmod',
  types: [
    {
      'kind': 'variant',
      'id': 'V',
      'name': 'v',
      'cases':
          cases ??
          [
            {'tag': 'Idle', 'payload': _unitType()},
            {'tag': 'Loaded', 'payload': _intType()},
          ],
    },
  ],
  definitions: [],
  state: [
    {'id': 'v', 'name': 'v', 'type': _refType('V'), 'traceKey': 'v'},
  ],
  initial: [
    _assign('v', {
      'kind': 'variant',
      'type': _refType('V'),
      'tag': 'Idle',
      'payload': _unitLit(),
    }),
  ],
  actions: [
    _noArgAction(
      id: 'load',
      name: 'load',
      guard: _boolLit(true),
      updates: [
        _assign('v', {
          'kind': 'variant',
          'type': _refType('V'),
          'tag': 'Loaded',
          'payload': _intLit('1'),
        }),
      ],
    ),
  ],
);

IrObject _defsIr({List<Object?>? arguments, Object? callTarget}) {
  final call = {
    'kind': 'call',
    'type': _intType(),
    'definitionId': callTarget ?? 'def0',
    'arguments': arguments ?? [_intLit('2')],
  };
  return _baseIr(
    module: 'defmod',
    types: [],
    definitions: [
      {
        'kind': 'val',
        'id': 'val0',
        'name': 'val0',
        'type': _intType(),
        'value': _intLit('1'),
      },
      {
        'kind': 'def',
        'id': 'def0',
        'name': 'def0',
        'parameters': [
          {'id': 'p0', 'name': 'p0', 'type': _intType()},
        ],
        'returnType': _intType(),
        'body': _paramRef('p0'),
      },
    ],
    state: [_intFieldType('count', 'count', 'count')],
    initial: [_assign('count', _intLit('0'))],
    actions: [
      _noArgAction(
        id: 'bump',
        name: 'bump',
        guard: _boolLit(true),
        updates: [_assign('count', call)],
      ),
    ],
  );
}

IrObject _cycleIr() => _baseIr(
  module: 'cyclemod',
  types: [],
  definitions: [
    {
      'kind': 'val',
      'id': 'a',
      'name': 'a',
      'type': _intType(),
      'value': {'kind': 'defRef', 'type': _intType(), 'id': 'b'},
    },
    {
      'kind': 'val',
      'id': 'b',
      'name': 'b',
      'type': _intType(),
      'value': {'kind': 'defRef', 'type': _intType(), 'id': 'a'},
    },
  ],
  state: [_intFieldType('count', 'count', 'count')],
  initial: [_assign('count', _intLit('0'))],
  actions: [
    _noArgAction(
      id: 'bump',
      name: 'bump',
      guard: _boolLit(true),
      updates: [
        _assign('count', {'kind': 'defRef', 'type': _intType(), 'id': 'a'}),
      ],
    ),
  ],
);

/// Produces a mutated but always-invalid IR document together with a
/// description of the injected defect.
(String, String) _invalidIrPayload(Random rng, int iteration) {
  switch (rng.nextInt(16)) {
    case 0: // duplicate JSON object keys
      switch (rng.nextInt(4)) {
        case 0:
          return (
            _counterFixtureText.replaceFirst(
              '"irVersion": "0.2"',
              '"irVersion": "0.2", "irVersion": "0.2"',
            ),
            'duplicate "irVersion" key at the root',
          );
        case 1:
          return (
            _counterFixtureText.replaceFirst(
              '"id": "count",',
              '"id": "count", "id": "count",',
            ),
            'duplicate "id" key inside state[0]',
          );
        case 2:
          return (
            '{"irVersion": "0.2", "module": "m", "source": {}, '
                '"source": {}, "types": [], "definitions": [], "state": [], '
                '"initial": [], "actions": []}',
            'duplicate "source" key at the root',
          );
        default:
          return (
            _counterFixtureText.replaceFirst(
              '"actionName": "increment"',
              '"actionName": "increment", "actionName": "increment"',
            ),
            'duplicate "actionName" key inside a trace object',
          );
      }
    case 1: // invalid mainFile
      const bad = [
        '',
        '/abs/path.qnt',
        'C:/x/qnt',
        'a/../b.qnt',
        './rel.qnt',
        'a//b.qnt',
        'a\\b.qnt',
        'col:on.qnt',
      ];
      final mainFile = bad[rng.nextInt(bad.length)];
      return _mutatedCounter(
        (ir) => (ir['source'] as Map<String, Object?>)['mainFile'] = mainFile,
        'invalid source.mainFile "$mainFile"',
      );
    case 2: // invalid fingerprint
      final bad = <String>['', 'zz', 'A' * 64, 'a' * 63, 'a' * 65, 'g' * 64];
      final fingerprint = bad[rng.nextInt(bad.length)];
      return _mutatedCounter(
        (ir) =>
            (ir['source'] as Map<String, Object?>)['fingerprint'] = fingerprint,
        'invalid source.fingerprint "$fingerprint"',
      );
    case 3:
      return _mutatedCounter(
        (ir) => ir['irVersion'] = rng.nextBool() ? '0.3' : 42,
        'unsupported irVersion',
      );
    case 4:
      return _mutatedCounter(
        (ir) =>
            ((ir['initial'] as List<Object?>).first
                as Map<String, Object?>)['value'] = _boolLit(
              true,
            ),
        'type mismatch: bool assigned to the int state field',
      );
    case 5:
      return _mutatedCounter(
        (ir) =>
            (((ir['actions'] as List<Object?>).first
                        as Map<String, Object?>)['updates']
                    as List<Object?>)
                .first = _assign(
              'count',
              _strLit('nope'),
            ),
        'type mismatch: str assigned to the int state field',
      );
    case 6:
      return _mutatedCounter(
        (ir) => (ir['actions'] as List<Object?>).first = _noArgAction(
          id: 'increment',
          name: 'increment',
          guard: _intLit('1'),
          updates: [_assign('count', _intLit('0'))],
        ),
        'type mismatch: int guard expression',
      );
    case 7:
      return _mutatedCounter(
        (ir) =>
            (((ir['actions'] as List<Object?>).first
                        as Map<String, Object?>)['updates']
                    as List<Object?>)
                .clear(),
        'missing updates for the state field',
      );
    case 8:
      return _mutatedCounter(
        (ir) => ir['initial'] = <Object?>[
          _assign('count', _intLit('0')),
          _assign('count', _intLit('1')),
        ],
        'duplicate assignment to the same state field',
      );
    case 9:
      return _mutatedCounter(
        (ir) =>
            ((ir['initial'] as List<Object?>).first
                as Map<String, Object?>)['value'] = _stateRef(
              'count',
            ),
        'stateRef used inside initial',
      );
    case 10:
      return _mutatedCounter(
        (ir) => ir['state'] = <Object?>[
          {
            'id': 'count',
            'name': 'count',
            'type': _refType('Nope'),
            'traceKey': 'count',
          },
        ],
        'unknown typeRef ID in a state field type',
      );
    case 11:
      switch (rng.nextInt(3)) {
        case 0:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    updates: [
                      _assign('alpha', _intLit('1')),
                      _assign('beta', _intLit('2')),
                    ],
                  ),
                  _noArgAction(
                    id: 'set',
                    name: 'set2',
                    guard: _boolLit(true),
                    updates: [
                      _assign('alpha', _intLit('3')),
                      _assign('beta', _intLit('4')),
                    ],
                  ),
                ],
              ),
            ),
            'duplicate action ID',
          );
        case 1:
          return (
            jsonEncode(
              _twoFieldIr(
                state: [
                  _intFieldType('alpha', 'alpha', 'same'),
                  _intFieldType('beta', 'beta', 'same'),
                ],
              ),
            ),
            'duplicate traceKey',
          );
        default:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'go',
                    guard: _boolLit(true),
                    updates: [
                      _assign('alpha', _intLit('1')),
                      _assign('beta', _intLit('2')),
                    ],
                  ),
                  _noArgAction(
                    id: 'set2',
                    name: 'go',
                    guard: _boolLit(true),
                    updates: [
                      _assign('alpha', _intLit('3')),
                      _assign('beta', _intLit('4')),
                    ],
                  ),
                ],
              ),
            ),
            'duplicate trace actionName',
          );
      }
    case 12:
      switch (rng.nextInt(4)) {
        case 0:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    parameters: [
                      {'id': 'p0', 'name': 'p0', 'type': _intType()},
                      {'id': 'p1', 'name': 'p1', 'type': _intType()},
                    ],
                    inputs: [
                      {'parameterId': 'p0', 'nondetKey': 'k'},
                      {'parameterId': 'p1', 'nondetKey': 'k'},
                    ],
                    updates: [
                      _assign('alpha', _paramRef('p0')),
                      _assign('beta', _paramRef('p1')),
                    ],
                  ),
                ],
              ),
            ),
            'duplicate nondet key',
          );
        case 1:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    parameters: [
                      {'id': 'p0', 'name': 'p0', 'type': _intType()},
                    ],
                    inputs: const [],
                    updates: [
                      _assign('alpha', _paramRef('p0')),
                      _assign('beta', _intLit('2')),
                    ],
                  ),
                ],
              ),
            ),
            'incomplete trace binding',
          );
        case 2:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    inputs: [
                      {'parameterId': 'nope', 'nondetKey': 'k'},
                    ],
                    updates: [
                      _assign('alpha', _intLit('1')),
                      _assign('beta', _intLit('2')),
                    ],
                  ),
                ],
              ),
            ),
            'unknown trace parameter ID',
          );
        default:
          return (
            jsonEncode(
              _twoFieldIr(
                actions: [
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    parameters: [
                      {'id': 'p0', 'name': 'p0', 'type': _intType()},
                      {'id': 'p0', 'name': 'p0b', 'type': _intType()},
                    ],
                    inputs: [
                      {'parameterId': 'p0', 'nondetKey': 'k0'},
                    ],
                    updates: [
                      _assign('alpha', _paramRef('p0')),
                      _assign('beta', _intLit('2')),
                    ],
                  ),
                ],
              ),
            ),
            'duplicate parameter ID',
          );
      }
    case 13:
      switch (rng.nextInt(5)) {
        case 0:
          return (
            jsonEncode(
              _recordIr()
                ..['types'] = <Object?>[
                  {
                    'kind': 'record',
                    'id': 'Box',
                    'name': 'box',
                    'fields': [
                      {'name': 'a', 'type': _intType()},
                      {'name': 'a', 'type': _boolType()},
                    ],
                  },
                ],
            ),
            'duplicate record field name',
          );
        case 1:
          return (
            jsonEncode(
              _variantIr(
                cases: [
                  {'tag': 'Idle', 'payload': _unitType()},
                  {'tag': 'Idle', 'payload': _intType()},
                ],
              ),
            ),
            'duplicate variant tag',
          );
        case 2:
          return (jsonEncode(_variantIr(cases: [])), 'empty variant cases');
        case 3:
          return (
            jsonEncode(
              _variantIr()
                ..['actions'] = <Object?>[
                  _noArgAction(
                    id: 'load',
                    name: 'load',
                    guard: _boolLit(true),
                    updates: [
                      _assign('v', {
                        'kind': 'variant',
                        'type': _refType('V'),
                        'tag': 'Nope',
                        'payload': _intLit('1'),
                      }),
                    ],
                  ),
                ],
            ),
            'unknown variant tag in an update',
          );
        default:
          return (
            jsonEncode(
              _recordIr()
                ..['actions'] = <Object?>[
                  _noArgAction(
                    id: 'set',
                    name: 'set',
                    guard: _boolLit(true),
                    updates: [
                      _assign('box', {
                        'kind': 'record',
                        'type': _refType('Box'),
                        'fields': [
                          {'name': 'a', 'value': _intLit('1')},
                          {'name': 'zzz', 'value': _boolLit(true)},
                        ],
                      }),
                    ],
                  ),
                ],
            ),
            'unknown record value field',
          );
      }
    case 14:
      switch (rng.nextInt(4)) {
        case 0:
          return (jsonEncode(_cycleIr()), 'cyclic val definitions');
        case 1:
          return (
            jsonEncode(_defsIr(arguments: const [])),
            'call arity mismatch',
          );
        case 2:
          return (
            jsonEncode(_defsIr(callTarget: 'val0')),
            'call targeting a val definition',
          );
        default:
          return (
            jsonEncode(
              _defsIr()
                ..['actions'] = <Object?>[
                  _noArgAction(
                    id: 'bump',
                    name: 'bump',
                    guard: {'kind': 'defRef', 'type': _intType(), 'id': 'def0'},
                    updates: [_assign('count', _intLit('1'))],
                  ),
                ],
            ),
            'defRef targeting a def definition',
          );
      }
    default:
      switch (rng.nextInt(6)) {
        case 0:
          return _mutatedCounter(
            (ir) =>
                (((ir['actions'] as List<Object?>).first
                            as Map<String, Object?>)['updates']
                        as List<Object?>)
                    .first = _assign('count', {
                  'kind': 'integer',
                  'type': _intType(),
                  'value': ['01', '-0', '+1'][rng.nextInt(3)],
                }),
            'non-canonical integer literal',
          );
        case 1:
          return _mutatedCounter(
            (ir) => ir['extraField'] = true,
            'unknown field at the document root',
          );
        case 2:
          return _mutatedCounter(
            (ir) => ir.remove('state'),
            'missing required state field',
          );
        case 3:
          return _mutatedCounter(
            (ir) => ir['module'] = rng.nextBool() ? '' : 5,
            'invalid module name',
          );
        case 4:
          const garbage = ['{', '{"irVersion": ', '{"a": [1, 2'];
          return (
            garbage[rng.nextInt(garbage.length)],
            'syntactically invalid JSON',
          );
        default:
          return (
            _counterFixtureText.substring(
              0,
              _counterFixtureText.length - 1 - rng.nextInt(20),
            ),
            'truncated IR JSON document',
          );
      }
  }
}
