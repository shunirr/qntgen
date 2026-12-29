import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:qntgen_dart/qntgen_dart.dart';
import 'package:test/test.dart';

void main() {
  late Directory repoRoot;
  late Directory workspace;
  late Directory generatedProject;
  late Map<String, Directory> traceDirectories;

  setUpAll(() async {
    repoRoot = Directory.current.parent.parent;
    workspace = await Directory.systemTemp.createTemp(
      'quint-conformance-tests-',
    );
    generatedProject = Directory(p.join(workspace.path, 'generated_project'));
    await generatedProject.create();
    traceDirectories = {};

    await _checkedProcess('pnpm', [
      '--filter',
      'qntgen',
      'build',
    ], workingDirectory: repoRoot.path);

    final specs = <String, String>{
      'turnstile': 'tests/conformance/fixtures/turnstile.qnt',
      'swap': 'tests/conformance/fixtures/swap.qnt',
      'parameterized_counter':
          'tests/conformance/fixtures/parameterized_counter.qnt',
      'turnstile_guard_oracle':
          'tests/conformance/fixtures/turnstile_guard_oracle.qnt',
    };
    for (final entry in specs.entries) {
      await _generateDart(
        repoRoot,
        generatedProject,
        entry.key,
        File(p.join(repoRoot.path, entry.value)),
        includeMbtTest: entry.key != 'turnstile_guard_oracle',
      );
      traceDirectories[entry.key] = await _generateTraces(
        repoRoot,
        workspace,
        entry.key,
        File(p.join(repoRoot.path, entry.value)),
      );
    }

    await _writeGeneratedProjectPubspec(generatedProject, repoRoot);
    await _writeConformanceControls(generatedProject);
    await _dartPubGet(generatedProject.path);
    await _checkedProcess(Platform.resolvedExecutable, [
      'analyze',
    ], workingDirectory: generatedProject.path);
  });

  tearDownAll(() async {
    if (await workspace.exists()) await workspace.delete(recursive: true);
  });

  test('generated models replay official Quint MBT traces', () async {
    for (final module in ['turnstile', 'swap', 'parameterized_counter']) {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['test', 'test/${module}_mbt_test.dart'],
        workingDirectory: generatedProject.path,
        environment: {
          ...Platform.environment,
          'QUINT_MBT_TRACE_DIR': traceDirectories[module]!.path,
        },
      );
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    }
  });

  test(
    'disabled guards, no-ops, simultaneous updates and trace coverage',
    () async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['test', 'test/conformance_controls_test.dart'],
        workingDirectory: generatedProject.path,
        environment: {
          ...Platform.environment,
          'TURNSTILE_TRACE_DIR': traceDirectories['turnstile']!.path,
          'TURNSTILE_DISABLED_TRACE_DIR':
              traceDirectories['turnstile_guard_oracle']!.path,
          'SWAP_TRACE_DIR': traceDirectories['swap']!.path,
          'PARAMETERIZED_COUNTER_TRACE_DIR':
              traceDirectories['parameterized_counter']!.path,
        },
      );
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    },
  );
}

Future<void> _generateDart(
  Directory repoRoot,
  Directory project,
  String module,
  File spec, {
  required bool includeMbtTest,
}) async {
  final irFile = File(p.join(project.path, '$module.ir.json'));
  await _checkedProcess('node', [
    p.join(repoRoot.path, 'packages/qntgen/dist/cli/index.js'),
    'compile',
    spec.path,
    '--main',
    module,
    '--out',
    irFile.path,
  ], workingDirectory: repoRoot.path);

  final ir = const IrLoader().loadFile(irFile.path);
  final outputDir = Directory(p.join(project.path, 'lib'));
  final testDir = Directory(p.join(project.path, 'test'));
  await outputDir.create(recursive: true);
  await testDir.create(recursive: true);
  final generated = const QuintDartGenerator().generate(
    ir,
    includeMbt: true,
    productionImport: '../lib/$module.g.dart',
  );
  for (final entry in generated.entries) {
    final isTestOutput =
        entry.key.endsWith('.mbt.g.dart') ||
        entry.key.endsWith('_mbt_test.dart');
    if (!includeMbtTest && entry.key.endsWith('_mbt_test.dart')) continue;
    await File(
      p.join(isTestOutput ? testDir.path : outputDir.path, entry.key),
    ).writeAsString(entry.value);
  }
}

Future<Directory> _generateTraces(
  Directory repoRoot,
  Directory workspace,
  String module,
  File spec,
) async {
  final directory = Directory(p.join(workspace.path, 'traces_$module'));
  await directory.create(recursive: true);
  final stepActions = switch (module) {
    'turnstile' => ['push', 'noop'],
    'swap' => ['swap'],
    'parameterized_counter' => ['step'],
    'turnstile_guard_oracle' => ['push'],
    _ => throw StateError('Unexpected conformance model: $module'),
  };
  for (final stepAction in stepActions) {
    final prefix = '${module}_$stepAction';
    await _runQuint(repoRoot, [
      'run',
      spec.path,
      '--main',
      module,
      '--step',
      stepAction,
      '--mbt',
      '--seed=0x42',
      '--max-steps=4',
      '--n-traces=1',
      '--out-itf=${p.join(directory.path, '${prefix}_{seq}.itf.json')}',
    ]);
  }
  return directory;
}

Future<void> _writeGeneratedProjectPubspec(
  Directory project,
  Directory repoRoot,
) async {
  await File(p.join(project.path, 'pubspec.yaml')).writeAsString('''
name: generated_conformance
publish_to: none
environment:
  sdk: ^3.9.0
dependencies:
  qntgen_mbt:
    path: ${p.join(repoRoot.path, 'packages/qntgen_mbt')}
dev_dependencies:
  test: ^1.34.0
''');
}

Future<void> _writeConformanceControls(Directory project) async {
  await File(
    p.join(project.path, 'test/conformance_controls_test.dart'),
  ).writeAsString('''
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import '../lib/parameterized_counter.g.dart' as parameterized_counter;
import '../lib/swap.g.dart' as swap;
import '../lib/turnstile.g.dart' as turnstile;
import 'turnstile_guard_oracle.mbt.g.dart';
import 'turnstile.mbt.g.dart';

String _traceDirectory(String name) => Platform.environment[name]!;

void main() {
  test('Quint disables push and the reducer rejects it without changing state', () {
    final oracle = const MbtRunner().replayDirectory(
      Directory(_traceDirectory('TURNSTILE_DISABLED_TRACE_DIR')),
      const TurnstileGuardOracleReplayDriver(),
      requireSteps: false,
    );
    expect(oracle.stepsReplayed, 0);
    expect(oracle.actionCounts, {'init': 1});

    final locked = const turnstile.TurnstileState(locked: true);
    final result = const turnstile.TurnstileMachine().reduce(
      locked,
      const turnstile.Push(),
    );
    expect(result, isA<turnstile.Rejected>());
    expect(locked.locked, isTrue);
  });

  test('a valid no-op is Applied with the same state', () {
    final trace = _firstTrace(_traceDirectory('TURNSTILE_TRACE_DIR'));
    final noopIndex = trace.states.indexWhere((state) => state.actionTaken == 'noop');
    expect(noopIndex, greaterThan(0));
    expect(
      trace.states[noopIndex - 1].fields['locked'],
      trace.states[noopIndex].fields['locked'],
    );

    final before = const turnstile.TurnstileState(locked: false);
    final result = const turnstile.TurnstileMachine().reduce(
      before,
      const turnstile.Noop(),
    );
    expect(result, turnstile.Applied(before));
  });

  test('Quint swap and Dart evaluate every update from the old state', () {
    final trace = _firstTrace(_traceDirectory('SWAP_TRACE_DIR'));
    final swapIndex = trace.states.indexWhere((state) => state.actionTaken == 'swap');
    expect(swapIndex, greaterThan(0));
    expect(trace.states[swapIndex].fields['a'], ItfInt(BigInt.from(2)));
    expect(trace.states[swapIndex].fields['b'], ItfInt(BigInt.one));

    final before = swap.SwapState(a: BigInt.one, b: BigInt.from(2));
    final result = const swap.SwapMachine().reduce(before, const swap.Swap());
    expect(
      result,
      swap.Applied(swap.SwapState(a: BigInt.from(2), b: BigInt.one)),
    );
  });

  test('parameterized Quint traces preserve arbitrary precision integers', () {
    final trace = _firstTrace(_traceDirectory('PARAMETERIZED_COUNTER_TRACE_DIR'));
    final largeDelta = BigInt.parse('100000000000000000000');
    final addIndex = trace.states.indexWhere((state) => state.actionTaken == 'addAmount');
    expect(addIndex, greaterThan(0));
    expect(trace.states[addIndex].fields['count'], ItfInt(largeDelta));

    final before = parameterized_counter.ParameterizedCounterState(
      count: BigInt.zero,
    );
    final rejected = const parameterized_counter.ParameterizedCounterMachine().reduce(
      before,
      parameterized_counter.AddAmount(delta: BigInt.zero),
    );
    expect(rejected, isA<parameterized_counter.Rejected>());
    expect(before.count, BigInt.zero);

    final accepted = const parameterized_counter.ParameterizedCounterMachine().reduce(
      before,
      parameterized_counter.AddAmount(delta: largeDelta),
    );
    expect(
      accepted,
      parameterized_counter.Applied(
        parameterized_counter.ParameterizedCounterState(count: largeDelta),
      ),
    );
  });

  test('declared actions with no executions fail coverage', () {
    final summary = const MbtRunner().replayDirectory(
      Directory(_traceDirectory('TURNSTILE_DISABLED_TRACE_DIR')),
      const TurnstileGuardOracleReplayDriver(),
      expectedActions: const {'init', 'push'},
      requireCoverage: true,
    );
    expect(summary.ok, isFalse);
    expect(summary.missingActions, ['push']);
    expect(
      () => expectMbtConformanceInDirectory(
        Directory(_traceDirectory('TURNSTILE_DISABLED_TRACE_DIR')),
        const TurnstileGuardOracleReplayDriver(),
        expectedActions: const {'init', 'push'},
        requireCoverage: true,
      ),
      throwsA(isA<MbtFailureException>()),
    );
  });

  test('an empty trace directory fails explicitly', () {
    final empty = Directory.systemTemp.createTempSync('quint-empty-traces-');
    addTearDown(() => empty.deleteSync(recursive: true));
    expect(
      () => const MbtRunner().replayDirectory(
        empty,
        const TurnstileReplayDriver(),
      ),
      throwsA(
        isA<MbtFailureException>().having(
          (error) => error.message,
          'message',
          contains('no .itf.json trace files found'),
        ),
      ),
    );
  });
}

ItfTrace _firstTrace(String directory) {
  final files = Directory(directory)
      .listSync()
      .whereType<File>()
      .where((file) => file.path.endsWith('.itf.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return decodeItfTraceJson(files.first.readAsStringSync());
}
''');
}

Future<void> _dartPubGet(String workingDirectory) async {
  final offline = await Process.run(Platform.resolvedExecutable, [
    'pub',
    'get',
    '--offline',
  ], workingDirectory: workingDirectory);
  if (offline.exitCode == 0) return;
  await _checkedProcess(Platform.resolvedExecutable, [
    'pub',
    'get',
  ], workingDirectory: workingDirectory);
}

Future<void> _runQuint(Directory repoRoot, List<String> arguments) async {
  final localBin = File(p.join(repoRoot.path, 'node_modules/.bin/quint'));
  if (localBin.existsSync()) {
    await _checkedProcess(
      localBin.path,
      arguments,
      workingDirectory: repoRoot.path,
    );
    return;
  }
  await _checkedProcess('pnpm', [
    'exec',
    'quint',
    ...arguments,
  ], workingDirectory: repoRoot.path);
}

Future<void> _checkedProcess(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: workingDirectory,
  );
  if (result.exitCode != 0) {
    throw StateError(
      '$executable ${arguments.join(' ')} exited ${result.exitCode}\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
}
