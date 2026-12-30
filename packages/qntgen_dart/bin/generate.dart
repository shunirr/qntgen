import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as path;
import 'package:qntgen_dart/qntgen_dart.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runGenerator(arguments, stderr);
}

Future<int> runGenerator(List<String> arguments, StringSink errors) async {
  final parser = ArgParser()
    ..addOption('ir', help: 'Portable Model IR JSON input path.')
    ..addOption('out', help: 'Output directory for production Dart code.')
    ..addOption(
      'test-out',
      help: 'Optional output directory for MBT harness files.',
    )
    ..addOption(
      'package-name',
      help: 'Dart package name for generated imports.',
    )
    ..addFlag(
      'allow-uncovered',
      negatable: false,
      help: 'Allow MBT runs that do not cover every generated action.',
    );

  try {
    final options = parser.parse(arguments);
    final irPath = options['ir'] as String?;
    final outputPath = options['out'] as String?;
    if (irPath == null ||
        irPath.isEmpty ||
        outputPath == null ||
        outputPath.isEmpty) {
      errors.writeln(
        'Usage: dart run qntgen_dart:generate --ir <path> --out <dir> '
        '[--test-out <dir>] [--package-name <name>] [--allow-uncovered]',
      );
      return 64;
    }

    final testPath = options['test-out'] as String?;
    if (options.rest.isNotEmpty) {
      throw FormatException('Unexpected arguments: ${options.rest.join(' ')}');
    }
    if (testPath != null && testPath.isEmpty) {
      throw const FormatException('--test-out requires a non-empty directory.');
    }
    if (testPath == null &&
        (options.wasParsed('package-name') ||
            options.wasParsed('allow-uncovered'))) {
      throw const FormatException(
        '--package-name and --allow-uncovered require --test-out.',
      );
    }
    final ir = const IrLoader().loadFile(irPath);
    final includeMbt = testPath != null;
    final outputDirectory = path.normalize(path.absolute(outputPath));
    final testDirectory = includeMbt
        ? path.normalize(path.absolute(testPath))
        : null;
    final packageName = options['package-name'] as String?;
    final packageImport = includeMbt
        ? _productionImport(
            outputDirectory,
            testDirectory!,
            packageName,
            _moduleFileName(ir),
          )
        : null;
    final generated = const QuintDartGenerator().generate(
      ir,
      includeMbt: includeMbt,
      productionImport: packageImport,
      allowUncovered: options['allow-uncovered'] as bool,
    );

    final destinations = <String, String>{};
    for (final entry in generated.entries) {
      final targetDirectory =
          entry.key.endsWith('.g.dart') && !entry.key.endsWith('.mbt.g.dart')
          ? outputDirectory
          : testDirectory!;
      destinations[path.join(targetDirectory, entry.key)] = entry.value;
    }
    await _writeAtomically(destinations);
    return 0;
  } on IrValidationException catch (error) {
    errors.writeln(
      jsonEncode({
        'error': 'ir_validation',
        'code': error.code,
        'path': error.path,
        'message': error.message,
      }),
    );
    return 2;
  } on IdentifierCollisionException catch (error) {
    errors.writeln(
      jsonEncode({
        'error': 'identifier_collision',
        'scope': error.scope,
        'identifier': error.identifier,
        'first': error.firstOriginal,
        'second': error.secondOriginal,
        'message': error.toString(),
      }),
    );
    return 2;
  } on FormatException catch (error) {
    errors.writeln('Invalid command line: ${error.message}');
    return 64;
  } on FileSystemException catch (error) {
    errors.writeln('File error: ${error.message}');
    return 1;
  } catch (error) {
    errors.writeln('Generation failed: $error');
    return 1;
  }
}

String _moduleFileName(IrObject ir) =>
    '${const IdentifierSanitizer().snakeName(ir['module'] as String)}.g.dart';

String _productionImport(
  String outputDirectory,
  String testDirectory,
  String? packageName,
  String fileName,
) {
  if (packageName != null && packageName.isNotEmpty) {
    if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(packageName)) {
      throw const FormatException(
        '--package-name must be a Dart package identifier.',
      );
    }
    final relativeToCurrent = path.relative(outputDirectory);
    final parts = path.split(relativeToCurrent);
    final libIndex = parts.indexOf('lib');
    final packagePath = libIndex >= 0
        ? path.joinAll(parts.skip(libIndex + 1))
        : path.basename(outputDirectory);
    return 'package:$packageName/${path.posix.join(packagePath, fileName)}';
  }
  return path.posix.join(
    path.posix.relative(
      path.normalize(outputDirectory),
      from: path.normalize(testDirectory),
    ),
    fileName,
  );
}

Future<void> _writeAtomically(Map<String, String> outputs) async {
  final staged = <String, String>{};
  var index = 0;
  try {
    for (final entry in outputs.entries) {
      final destination = path.normalize(path.absolute(entry.key));
      await Directory(path.dirname(destination)).create(recursive: true);
      final temporary = '$destination.tmp-${pid}-${index++}';
      await File(
        temporary,
      ).writeAsString(entry.value, encoding: utf8, flush: true);
      staged[destination] = temporary;
    }
    for (final entry in staged.entries) {
      await File(entry.value).rename(entry.key);
    }
  } finally {
    for (final temporary in staged.values) {
      final file = File(temporary);
      if (await file.exists()) await file.delete();
    }
  }
}
