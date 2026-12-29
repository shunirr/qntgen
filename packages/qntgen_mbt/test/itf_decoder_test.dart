import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import 'test_support.dart';

void main() {
  group('decode real phase 0 fixtures', () {
    test('counter_0 decodes cleanly', () {
      final trace = decodePhase0Fixture('counter_0.itf.json');
      expect(trace.meta['format'], 'ITF');
      expect(trace.seed, isNull);
      // Quint 0.35.1 duplicates the mbt::* names in `vars`; they are
      // filtered and the remaining names are deduplicated.
      expect(trace.vars, ['count']);
      expect(trace.states, hasLength(11));
      expect(trace.states[0].actionTaken, 'init');
      expect(trace.states[0].fields, {'count': ItfInt(BigInt.zero)});
      expect(trace.states[0].nondetPicks, isEmpty);
      expect(trace.states[1].actionTaken, 'reset');
      expect(trace.states[7].actionTaken, 'increment');
      expect(trace.states[7].fields, {'count': ItfInt(BigInt.one)});
      // Decoded containers are unmodifiable.
      expect(() => trace.vars.add('x'), throwsUnsupportedError);
      expect(() {
        trace.states[0].fields['y'] = ItfBool(true);
      }, throwsUnsupportedError);
      expect(() {
        trace.meta['injected'] = 1;
      }, throwsUnsupportedError);
    });

    test('param_0 dedups vars and decodes nondet picks', () {
      final trace = decodePhase0Fixture('param_0.itf.json');
      expect(trace.vars, ['lastDelta', 'total']);
      expect(trace.states, hasLength(11));
      // init carries None for the outer nondet binding.
      expect(trace.states[0].nondetPicks['d'], isA<ItfNone>());
      // Even an ignored reset records Some for the outer binding.
      expect(trace.states[1].nondetPicks['d'], ItfSome(ItfInt(BigInt.one)));
      expect(trace.states[1].fields, {
        'lastDelta': ItfInt(BigInt.zero),
        'total': ItfInt(BigInt.zero),
      });
      // Negative integers survive decoding.
      expect(trace.states[6].actionTaken, 'reset');
      expect(
        trace.states[6].nondetPicks['d'],
        ItfSome(ItfInt(BigInt.from(-1))),
      );
      expect(trace.states[3].actionTaken, 'addAmount');
      expect(trace.states[3].fields, {
        'lastDelta': ItfInt(BigInt.one),
        'total': ItfInt(BigInt.one),
      });
    });

    test('constructs_0 decodes records and variants', () {
      final trace = decodePhase0Fixture('constructs_0.itf.json');
      expect(trace.vars, ['flag', 'label', 'neg', 'pair', 'status']);
      final init = trace.states[0].fields;
      expect(init['flag'], ItfBool(true));
      expect(init['label'], ItfString('start'));
      expect(init['neg'], ItfInt(BigInt.from(-5)));
      expect(
        init['pair'],
        ItfRecord({'a': ItfInt(BigInt.zero), 'b': ItfBool(false)}),
      );
      // Record equality is independent of the decoded field order.
      final reversed = ItfRecord({
        'b': ItfBool(false),
        'a': ItfInt(BigInt.zero),
      });
      expect(reversed, init['pair']);
      expect(reversed.hashCode, init['pair']!.hashCode);
      // Nullary variants carry the unit payload.
      expect(init['status'], ItfVariant('Idle', ItfUnit()));
      expect(
        trace.states[1].fields['status'],
        ItfVariant('Pending', ItfInt(BigInt.from(-1))),
      );
      expect(
        trace.states[1].fields['pair'],
        ItfRecord({'a': ItfInt(BigInt.one), 'b': ItfBool(true)}),
      );
      expect(trace.states[2].actionTaken, 'go');
      expect(trace.states[2].fields['label'], ItfString('neg'));
      expect(
        trace.states[2].nondetPicks['n'],
        ItfSome(ItfInt(BigInt.from(-2))),
      );
    });

    test('fixture file without valid JSON is rejected', () {
      expect(
        () => decodeItfTraceJson('{oops'),
        throwsA(isA<ItfDecodeException>()),
      );
    });
  });

  group('negative trace decoding', () {
    test('rejects a missing "#meta" object', () {
      final bad = traceJson()..remove('#meta');
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects a wrong "#meta".format', () {
      final bad = traceJson(meta: {'format': 'TLA'});
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects missing or malformed "vars"', () {
      final missing = traceJson()..remove('vars');
      expect(() => decodeItfTrace(missing), throwsA(isA<ItfDecodeException>()));
      final nonString = traceJson(vars: ['count', 5]);
      expect(
        () => decodeItfTrace(nonString),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects empty "states"', () {
      expect(
        () => decodeItfTrace(traceJson(states: [])),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects "states" entries that are not objects', () {
      expect(
        () => decodeItfTrace(traceJson(states: ['nope'])),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(() => decodeItfTrace([1, 2]), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects wrong "mbt::actionTaken" on states[0]', () {
      final bad = traceJson(
        states: [
          stateJson(0, 'init2', {
            'count': {'#bigint': '0'},
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects missing or empty "mbt::actionTaken"', () {
      final missing = stateJson(0, 'init', {
        'count': {'#bigint': '0'},
      })..remove('mbt::actionTaken');
      final missingTrace = traceJson(
        states: [
          missing,
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(
        () => decodeItfTrace(missingTrace),
        throwsA(isA<ItfDecodeException>()),
      );

      final emptyTrace = traceJson(
        states: [
          stateJson(0, '', {
            'count': {'#bigint': '0'},
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(
        () => decodeItfTrace(emptyTrace),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects a missing "mbt::nondetPicks" object', () {
      final state = stateJson(0, 'init', {
        'count': {'#bigint': '0'},
      })..remove('mbt::nondetPicks');
      final bad = traceJson(
        states: [
          state,
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects unknown mbt::* metadata keys', () {
      final state = stateJson(0, 'init', {
        'count': {'#bigint': '0'},
      });
      state['mbt::trace'] = 'x';
      final bad = traceJson(
        states: [
          state,
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects raw JSON numbers in state fields', () {
      final bad = traceJson(
        states: [
          stateJson(0, 'init', {'count': 5}),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects states missing a declared variable', () {
      final bad = traceJson(
        vars: ['count', 'other'],
        states: [
          stateJson(0, 'init', {
            'count': {'#bigint': '0'},
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
            'other': {'#bigint': '0'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects states with unexpected extra fields', () {
      final bad = traceJson(
        states: [
          stateJson(0, 'init', {
            'count': {'#bigint': '0'},
            'oops': true,
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects "#meta".index that contradicts the state position', () {
      final bad = traceJson(
        states: [
          stateJson(0, 'init', {
            'count': {'#bigint': '0'},
          }),
          stateJson(1, 'increment', {
            'count': {'#bigint': '1'},
          }, metaIndex: 5),
        ],
      );
      expect(() => decodeItfTrace(bad), throwsA(isA<ItfDecodeException>()));
    });

    test('rejects malformed nondet picks', () {
      void expectRejected(Map<String, Object?> picks) {
        final bad = traceJson(
          states: [
            stateJson(0, 'init', {
              'count': {'#bigint': '0'},
            }, picks: picks),
            stateJson(1, 'increment', {
              'count': {'#bigint': '1'},
            }),
          ],
        );
        expect(
          () => decodeItfTrace(bad),
          throwsA(isA<ItfDecodeException>()),
          reason: 'picks $picks must be rejected',
        );
      }

      expectRejected({
        'd': {
          'tag': 'Maybe',
          'value': {'#tup': <Object?>[]},
        },
      });
      expectRejected({
        'd': {
          'tag': 'None',
          'value': {'#bigint': '1'},
        },
      });
      expectRejected({
        'd': {'tag': 'Some'},
      });
      expectRejected({'d': 'not-an-object'});
    });

    test('extracts the seed from "#meta" when present', () {
      final trace = decodeItfTrace(
        traceJson(meta: {'format': 'ITF', 'seed': '0x42'}),
      );
      expect(trace.seed, '0x42');
    });

    test(
      'rejects malformed "#meta", non-string seed, and unknown top-level keys',
      () {
        final nullStateMeta = stateJson(0, 'init', {
          'count': {'#bigint': '0'},
        })..['#meta'] = null;
        expect(
          () => decodeItfTrace(traceJson(states: [nullStateMeta])),
          throwsA(isA<ItfDecodeException>()),
        );

        final nullStateIndex = stateJson(0, 'init', {
          'count': {'#bigint': '0'},
        })..['#meta'] = {'index': null};
        expect(
          () => decodeItfTrace(traceJson(states: [nullStateIndex])),
          throwsA(isA<ItfDecodeException>()),
        );

        final badSeed = traceJson(meta: {'format': 'ITF', 'seed': 42});
        expect(
          () => decodeItfTrace(badSeed),
          throwsA(isA<ItfDecodeException>()),
        );

        final extraRoot = traceJson()..['mbt::bogus'] = true;
        expect(
          () => decodeItfTrace(extraRoot),
          throwsA(isA<ItfDecodeException>()),
        );

        final unknownVarMbt = traceJson(vars: ['count', 'mbt::bogus']);
        expect(
          () => decodeItfTrace(unknownVarMbt),
          throwsA(isA<ItfDecodeException>()),
        );
      },
    );
  });
}
