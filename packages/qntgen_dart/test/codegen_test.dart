import 'dart:convert';
import 'dart:io';

import 'package:qntgen_dart/qntgen_dart.dart';
import 'package:test/test.dart';

void main() {
  group('Portable Model IR loader', () {
    test('loads counter and rejects unsupported versions and fields', () {
      final counter = _fixture('counter');
      expect(const IrLoader().loadString(counter)['module'], 'counter');

      final unknownVersion = _replace(
        counter,
        '"irVersion": "0.2"',
        '"irVersion": "0.3"',
      );
      expect(
        () => const IrLoader().loadString(unknownVersion),
        throwsA(
          isA<IrValidationException>().having(
            (error) => error.code,
            'code',
            'unsupported_ir_version',
          ),
        ),
      );

      final invalidField = _replace(
        counter,
        '"traceKey": "count"',
        '"traceKey": "count", "extra": true',
      );
      expect(
        () => const IrLoader().loadString(invalidField),
        throwsA(
          isA<IrValidationException>().having(
            (error) => error.code,
            'code',
            'unknown_field',
          ),
        ),
      );

      expect(
        () => const IrLoader().loadString(
          '{"irVersion":"0.2","irVersion":"0.2"}',
        ),
        throwsA(
          isA<IrValidationException>().having(
            (error) => error.code,
            'code',
            'invalid_json',
          ),
        ),
      );
    });

    test('rejects incomplete updates and identifier collisions', () {
      final counter = jsonDecode(_fixture('counter')) as Map<String, Object?>;
      final actions = counter['actions']! as List<Object?>;
      final increment = actions.first! as Map<String, Object?>;
      increment['updates'] = <Object?>[];
      expect(
        () => const IrLoader().loadString(jsonEncode(counter)),
        throwsA(
          isA<IrValidationException>().having(
            (error) => error.code,
            'code',
            'incomplete_assignment',
          ),
        ),
      );

      final constructs =
          jsonDecode(_fixture('constructs')) as Map<String, Object?>;
      final types = constructs['types']! as List<Object?>;
      (types[0]! as Map<String, Object?>)['name'] = 'same-name';
      (types[1]! as Map<String, Object?>)['name'] = 'same_name';
      expect(
        () => const QuintDartGenerator().generate(constructs),
        throwsA(isA<IdentifierCollisionException>()),
      );
    });

    test('rejects malformed matchVariant IR payload bindings', () {
      final ledger = jsonDecode(_fixture('ledger')) as Map<String, Object?>;
      final definitions = ledger['definitions']! as List<Object?>;
      final label =
          definitions.firstWhere(
                (definition) =>
                    (definition! as Map<String, Object?>)['id'] == 'labelFor',
              )!
              as Map<String, Object?>;
      final body = label['body']! as Map<String, Object?>;
      final cases = body['cases']! as List<Object?>;
      final gold =
          cases.firstWhere(
                (matchCase) =>
                    (matchCase! as Map<String, Object?>)['tag'] == 'Gold',
              )!
              as Map<String, Object?>;
      gold.remove('binding');
      expect(
        () => const IrLoader().loadString(jsonEncode(ledger)),
        throwsA(
          isA<IrValidationException>().having(
            (error) => error.code,
            'code',
            'invalid_match_binding',
          ),
        ),
      );
    });
  });

  group('Dart generation', () {
    for (final fixture in ['counter', 'constructs', 'ledger']) {
      test('$fixture output is deterministic and analyzes', () async {
        final ir = const IrLoader().loadString(_fixture(fixture));
        const generator = QuintDartGenerator();
        final first = generator.generate(ir, includeMbt: true);
        final second = generator.generate(ir, includeMbt: true);
        expect(second, first);

        final output = Directory('test/.generated-$fixture');
        if (output.existsSync()) output.deleteSync(recursive: true);
        output.createSync(recursive: true);
        final productionName = first.keys.firstWhere(
          (name) => name.endsWith('.g.dart') && !name.endsWith('.mbt.g.dart'),
        );
        final production = File('${output.path}/$productionName')
          ..writeAsStringSync(first[productionName]!);
        final result = await Process.run(Platform.resolvedExecutable, [
          'analyze',
          production.path,
        ], workingDirectory: Directory.current.path);
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        if (fixture == 'constructs') {
          final program = File('${output.path}/check.dart')
            ..writeAsStringSync('''import './constructs.g.dart';

void main() {
  const machine = ConstructsMachine();
  final initial = machine.initial();
  if (initial.status != const Idle()) throw StateError('incorrect initial variant');
  final result = machine.reduce(initial, Go(n: BigInt.from(2)));
  if (result is! Applied) throw StateError('go was rejected');
  if (result.state.status != Pending(BigInt.from(-3))) throw StateError('let or call evaluation failed');
  if (result.state.pair != Pair(a: BigInt.from(2), b: true)) throw StateError('record update failed');
  if (result.state.label != 'pos' || !result.state.flag || result.state.neg != BigInt.from(-5)) {
    throw StateError('atomic state update failed');
  }
}
''');
          final execution = await Process.run(Platform.resolvedExecutable, [
            'run',
            program.path,
          ], workingDirectory: Directory.current.path);
          expect(
            execution.exitCode,
            0,
            reason: '${execution.stdout}\n${execution.stderr}',
          );
        }
        if (fixture == 'ledger') {
          final program = File('${output.path}/check.dart')
            ..writeAsStringSync('''import './ledger.g.dart';

void main() {
  const machine = LedgerMachine();
  final initial = machine.initial();
  if (initial.credit != BigInt.from(20)) throw StateError('bad initial credit');
  if (initial.checksum != BigInt.from(-5)) throw StateError('bad integer ops');
  final result = machine.reduce(initial, GuardedApply(amount: BigInt.from(4)));
  if (result is! Applied) throw StateError('guardedApply rejected');
  final next = result.state;
  if (next.credit != BigInt.from(16) || next.checksum != BigInt.zero) {
    throw StateError('conditional update mismatch');
  }
  if (next.tier != Gold(BigInt.from(3))) throw StateError('gold payload match failed');
  if (next.last.label != 'gold+') throw StateError('match update label failed');
  if (machine.reduce(next, GuardedApply(amount: BigInt.one)) is! Rejected) {
    throw StateError('wildcard match guard failed');
  }
}
''');
          final execution = await Process.run(Platform.resolvedExecutable, [
            'run',
            program.path,
          ], workingDirectory: Directory.current.path);
          expect(
            execution.exitCode,
            0,
            reason: '${execution.stdout}\n${execution.stderr}',
          );
        }
        output.deleteSync(recursive: true);

        expect(first['${fixture}.mbt.g.dart'], contains('ReplayDriver'));
        expect(
          first['${fixture}_mbt_test.dart'],
          contains('QUINT_MBT_TRACE_DIR'),
        );
        expect(
          first['${fixture}_mbt_test.dart'],
          contains('QUINT_MBT_TRACE_DIR_${fixture.toUpperCase()}'),
        );
      });
    }

    test('sanitizes reserved names in emitted declarations', () {
      final counter = jsonDecode(_fixture('counter')) as Map<String, Object?>;
      final state = counter['state']! as List<Object?>;
      (state.single! as Map<String, Object?>)['name'] = 'class';
      final actions = counter['actions']! as List<Object?>;
      (actions.first! as Map<String, Object?>)['name'] = 'switch';
      final output = const QuintDartGenerator().generate(counter).values.single;
      expect(output, contains('final BigInt classValue;'));
      expect(output, contains('final class Switch extends CounterEvent'));
    });
  });
}

String _fixture(String name) =>
    File('../../ir/examples/$name.ir.json').readAsStringSync();

String _replace(String source, String oldValue, String newValue) {
  if (!source.contains(oldValue))
    throw StateError('Fixture text was not found: $oldValue');
  return source.replaceFirst(oldValue, newValue);
}
