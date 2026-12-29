import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:qntgen_dart/qntgen_dart.dart';
import 'package:test/test.dart';

void main() {
  late Directory repoRoot;

  setUpAll(() async {
    repoRoot = Directory.current.parent.parent;
    await _checkedProcess('pnpm', [
      '--filter',
      'qntgen',
      'build',
    ], workingDirectory: repoRoot.path);
  });

  test(
    'arithmetic mutation is caught on count after analysis passes',
    () async {
      await _checkMutation(
        repoRoot,
        module: 'counter',
        traceSteps: const ['increment'],
        mutate: (project) => _replaceIn(
          File(p.join(project.path, 'lib/counter.g.dart')),
          'state.count + BigInt.one',
          'state.count - BigInt.one',
        ),
        expectedOutput: 'field: count',
      );
    },
  );

  test('simultaneous-update aliasing mutation is caught on b', () async {
    await _checkMutation(
      repoRoot,
      module: 'swap',
      traceSteps: const ['swap'],
      mutate: (project) => _replaceIn(
        File(p.join(project.path, 'lib/swap.g.dart')),
        'b: state.a',
        'b: state.b',
      ),
      expectedOutput: 'field: b',
    );
  });

  test('snapshot omission mutation reports the missing b key', () async {
    await _checkMutation(
      repoRoot,
      module: 'swap',
      traceSteps: const ['swap'],
      mutate: (project) => _removeFrom(
        File(p.join(project.path, 'test/swap.mbt.g.dart')),
        "'b': qnt_mbt.ItfInt(actual.b),",
      ),
      expectedOutput: 'field: b',
    );
  });

  test('wrong event dispatch mutation is caught on count', () async {
    await _checkMutation(
      repoRoot,
      module: 'counter',
      traceSteps: const ['increment', 'reset'],
      mutate: (project) async {
        final file = File(p.join(project.path, 'test/counter.mbt.g.dart'));
        final source = await file.readAsString();
        const increment = 'return const Increment();';
        const reset = 'return const Reset();';
        if (!source.contains(increment) || !source.contains(reset)) {
          throw StateError('Expected decodeEvent cases were not generated.');
        }
        await file.writeAsString(
          source
              .replaceFirst(increment, 'return const __MutationEvent();')
              .replaceFirst(reset, increment)
              .replaceFirst('return const __MutationEvent();', reset),
        );
      },
      expectedOutput: 'field: count',
    );
  });

  test('weakened guard fails the disabled-guard negative control', () async {
    await _checkMutation(
      repoRoot,
      module: 'turnstile',
      traceSteps: const ['push', 'noop'],
      mutate: (project) async {
        final file = File(p.join(project.path, 'lib/turnstile.g.dart'));
        final source = await file.readAsString();
        final guard = RegExp(
          r'if \(!\([^\n]*state\.locked[^\n]*\)\)\s*\{\s*return const Rejected\(\);\s*\}',
        );
        if (!guard.hasMatch(source)) {
          throw StateError('Generated push guard was not found.');
        }
        await file.writeAsString(
          source.replaceFirst(
            guard,
            'if (!(state.locked || !state.locked)) {\n          return const Rejected();\n        }',
          ),
        );
      },
      expectedOutput: 'Applied',
      extraTest: '''
import '../lib/turnstile.g.dart';
import 'package:test/test.dart';

void main() {
  test('disabled push is rejected', () {
    final locked = const TurnstileState(locked: true);
    final result = const TurnstileMachine().reduce(locked, const Push());
    expect(result, isA<Rejected>());
    expect(locked.locked, isTrue);
  });
}
''',
    );
  });
}

typedef ProjectMutation = Future<void> Function(Directory project);

Future<void> _checkMutation(
  Directory repoRoot, {
  required String module,
  required List<String> traceSteps,
  required ProjectMutation mutate,
  required String expectedOutput,
  String? extraTest,
}) async {
  final workspace = await Directory.systemTemp.createTemp(
    'quint-mutation-$module-',
  );
  try {
    final project = Directory(p.join(workspace.path, 'project'));
    final traces = Directory(p.join(workspace.path, 'traces'));
    final lib = Directory(p.join(project.path, 'lib'));
    final testDir = Directory(p.join(project.path, 'test'));
    await lib.create(recursive: true);
    await testDir.create(recursive: true);
    await traces.create(recursive: true);

    final spec = File(
      p.join(repoRoot.path, 'tests/mutation/fixtures/$module.qnt'),
    );
    final irFile = File(p.join(workspace.path, '$module.ir.json'));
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
    final generated = const QuintDartGenerator().generate(
      ir,
      includeMbt: true,
      productionImport: '../lib/$module.g.dart',
    );
    for (final entry in generated.entries) {
      final isTestOutput =
          entry.key.endsWith('.mbt.g.dart') ||
          entry.key.endsWith('_mbt_test.dart');
      await File(
        p.join(isTestOutput ? testDir.path : lib.path, entry.key),
      ).writeAsString(entry.value);
    }

    for (final step in traceSteps) {
      await _runQuint(repoRoot, [
        'run',
        spec.path,
        '--main',
        module,
        '--step',
        step,
        '--mbt',
        '--seed=0x42',
        '--max-steps=4',
        '--n-traces=1',
        '--out-itf=${p.join(traces.path, '${module}_${step}_{seq}.itf.json')}',
      ]);
    }

    await mutate(project);
    if (extraTest != null) {
      await File(
        p.join(testDir.path, 'disabled_guard_test.dart'),
      ).writeAsString(extraTest);
    }
    await File(p.join(project.path, 'pubspec.yaml')).writeAsString('''
name: generated_mutant
publish_to: none
environment:
  sdk: ^3.9.0
dependencies:
  qntgen_mbt:
    path: ${p.join(repoRoot.path, 'packages/qntgen_mbt')}
dev_dependencies:
  test: ^1.34.0
''');
    await _dartPubGet(project.path);

    final analyzer = await Process.run(Platform.resolvedExecutable, [
      'analyze',
    ], workingDirectory: project.path);
    expect(
      analyzer.exitCode,
      0,
      reason:
          'Mutant must remain analyzer-clean.\n${analyzer.stdout}\n${analyzer.stderr}',
    );

    final testResult = await Process.run(
      Platform.resolvedExecutable,
      ['test', '--reporter', 'expanded'],
      workingDirectory: project.path,
      environment: {
        ...Platform.environment,
        'QUINT_MBT_TRACE_DIR': traces.path,
      },
    );
    final output = '${testResult.stdout}\n${testResult.stderr}';
    expect(
      testResult.exitCode,
      isNot(0),
      reason: 'Mutant escaped detection.\n$output',
    );
    expect(output, contains(expectedOutput), reason: output);
    if (expectedOutput.startsWith('field:')) {
      expect(output, contains('Conformance mismatch'), reason: output);
    } else {
      expect(output, contains('Rejected'), reason: output);
      expect(output, contains('Applied'), reason: output);
    }
  } finally {
    if (await workspace.exists()) await workspace.delete(recursive: true);
  }
}

Future<void> _replaceIn(File file, String before, String after) async {
  final source = await file.readAsString();
  if (!source.contains(before)) {
    throw StateError('Generated source did not contain: $before');
  }
  await file.writeAsString(source.replaceFirst(before, after));
}

Future<void> _removeFrom(File file, String fragment) async {
  final source = await file.readAsString();
  if (!source.contains(fragment)) {
    throw StateError('Generated source did not contain: $fragment');
  }
  await file.writeAsString(source.replaceFirst(fragment, ''));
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
