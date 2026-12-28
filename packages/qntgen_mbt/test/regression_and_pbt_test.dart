/// Regression and property-based tests for strict ITF decoding.
///
/// The PBT half drives `dart:math` [Random] with the fixed seed `0x51a7` so
/// every run is reproducible. It generates random [ItfValue] trees
/// (arbitrary-precision integers up to +-10^50, booleans, weird escaped and
/// unicode strings, unit, records with permuted key insertion orders and
/// nested variants), asserts the structural equality laws and exact round
/// trips through canonical ITF JSON. The fuzz half mutates valid traces and
/// malformed templates and requires [decodeItfTraceJson] to always fail with
/// [ItfDecodeException] - never a [TypeError], [RangeError] or an unhandled
/// [FormatException].
library;

import 'dart:convert';
import 'dart:math';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

void main() {
  group('regression: duplicate JSON object keys are rejected', () {
    test('rejects a duplicate "#meta" key at the trace root', () {
      const json =
          '{'
          '"#meta": {"format": "ITF"},'
          '"#meta": {"format": "ITF"},'
          '"vars": ["count"],'
          '"states": ['
          '{"#meta": {"index": 0}, "mbt::actionTaken": "init", '
          '"mbt::nondetPicks": {}, "count": {"#bigint": "0"}}'
          ']}';
      expect(
        () => decodeItfTraceJson(json),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects a duplicate state variable key inside states[1]', () {
      const json =
          '{'
          '"#meta": {"format": "ITF"},'
          '"vars": ["count"],'
          '"states": ['
          '{"#meta": {"index": 0}, "mbt::actionTaken": "init", '
          '"mbt::nondetPicks": {}, "count": {"#bigint": "0"}},'
          '{"#meta": {"index": 1}, "mbt::actionTaken": "bump", '
          '"mbt::nondetPicks": {}, '
          '"count": {"#bigint": "1"}, "count": {"#bigint": "2"}}'
          ']}';
      expect(
        () => decodeItfTraceJson(json),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects a duplicate key inside mbt::nondetPicks', () {
      const json =
          '{'
          '"#meta": {"format": "ITF"},'
          '"vars": ["count"],'
          '"states": ['
          '{"#meta": {"index": 0}, "mbt::actionTaken": "init", '
          '"mbt::nondetPicks": {'
          '"n": {"tag": "None", "value": {"#tup": []}}, '
          '"n": {"tag": "Some", "value": {"#bigint": "5"}}'
          '}, "count": {"#bigint": "0"}}'
          ']}';
      expect(
        () => decodeItfTraceJson(json),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects a duplicate key inside a nested record value', () {
      const json =
          '{'
          '"#meta": {"format": "ITF"},'
          '"vars": ["count"],'
          '"states": ['
          '{"#meta": {"index": 0}, "mbt::actionTaken": "init", '
          '"mbt::nondetPicks": {}, '
          '"count": {"a": {"#bigint": "1"}, "a": {"#bigint": "2"}}}'
          ']}';
      expect(
        () => decodeItfTraceJson(json),
        throwsA(isA<ItfDecodeException>()),
      );
    });
  });

  group('PBT: ItfValue equality laws and round trips (seed 0x51a7)', () {
    test('220 random trees satisfy reflexivity, symmetry, transitivity, '
        'hashCode and format permutation invariance', () {
      final rng = Random(0x51a7);
      for (var iteration = 0; iteration < 220; iteration++) {
        final a = _randomValue(rng, 3);
        final b = _permute(a);
        final c = decodeItfValue(jsonDecode(_encodeItfJson(a)));
        final rendered = a.format();

        // Reflexivity.
        expect(a == a, isTrue, reason: '[$iteration] reflexivity: $rendered');

        // Symmetry across the permuted and the decoded copies.
        expect(
          a == b,
          equals(b == a),
          reason: '[$iteration] symmetry: $rendered',
        );
        expect(
          a == c,
          equals(c == a),
          reason: '[$iteration] symmetry: $rendered',
        );

        // Transitivity: a == b and b == c must imply a == c.
        expect(
          a == b,
          isTrue,
          reason: '[$iteration] permutation invariance: $rendered',
        );
        expect(
          b == c,
          isTrue,
          reason: '[$iteration] permutation vs round trip: $rendered',
        );
        expect(a == c, isTrue, reason: '[$iteration] round trip: $rendered');

        // Equal values must agree on hashCode.
        expect(
          a.hashCode,
          b.hashCode,
          reason: '[$iteration] hash a/b: $rendered',
        );
        expect(
          b.hashCode,
          c.hashCode,
          reason: '[$iteration] hash b/c: $rendered',
        );

        // format() must not depend on the field insertion order.
        expect(
          b.format(),
          a.format(),
          reason: '[$iteration] format permutation: $rendered',
        );
        expect(
          c.format(),
          a.format(),
          reason: '[$iteration] format round trip: $rendered',
        );
      }
    });

    test('220 random trees round trip exactly through decodeItfValue', () {
      final rng = Random(0x51a7);
      for (var iteration = 0; iteration < 220; iteration++) {
        final value = _randomValue(rng, 3);
        final json = _encodeItfJson(value);
        final decoded = decodeItfValue(jsonDecode(json));
        expect(
          decoded == value,
          isTrue,
          reason:
              '[$iteration] decodeItfValue round trip changed '
              '$value (json: $json)',
        );
        expect(decoded.hashCode, value.hashCode, reason: '[$iteration] hash');
        expect(decoded.format(), value.format(), reason: '[$iteration] format');
      }
    });

    test('220 random trees round trip exactly through decodeItfTraceJson', () {
      final rng = Random(0x51a7);
      for (var iteration = 0; iteration < 220; iteration++) {
        final value = _randomValue(rng, 3);
        final trace = decodeItfTraceJson(
          _traceJsonEmbedding(_encodeItfJson(value)),
        );
        expect(trace.meta['format'], 'ITF');
        expect(trace.vars, ['v']);
        expect(trace.states, hasLength(1));
        expect(trace.states.single.actionTaken, 'init');
        expect(trace.states.single.nondetPicks['n'], isA<ItfNone>());
        final decoded = trace.states.single.fields['v']!;
        expect(
          decoded == value,
          isTrue,
          reason: '[$iteration] decodeItfTraceJson round trip changed $value',
        );
        expect(decoded.hashCode, value.hashCode, reason: '[$iteration] hash');
        expect(decoded.format(), value.format(), reason: '[$iteration] format');
      }
    });
  });

  group('PBT: decodeItfTraceJson fuzzing (seed 0x51a7)', () {
    test('200 mutated payloads always throw ItfDecodeException', () {
      final rng = Random(0x51a7);
      final failures = <String>[];
      for (var iteration = 0; iteration < 200; iteration++) {
        final (payload, reason) = _mutatedPayload(rng, iteration);
        try {
          decodeItfTraceJson(payload);
          failures.add('[$iteration] accepted: $reason\npayload: $payload');
        } on ItfDecodeException {
          // Expected: every malformed payload must be rejected.
        } catch (error) {
          failures.add(
            '[$iteration] wrong error type ${error.runtimeType}: $reason\n'
            'payload: $payload\nerror: $error',
          );
        }
      }
      expect(
        failures,
        isEmpty,
        reason:
            '${failures.length} of 200 malformed payloads were not '
            'rejected with ItfDecodeException; first failures:\n'
            '${failures.take(5).join('\n---\n')}',
      );
    });
  });
}

// ---------------------------------------------------------------------------
// Random ItfValue generation
// ---------------------------------------------------------------------------

final _weirdStrings = <String>[
  '',
  'plain',
  'with "quotes" and \\ backslash',
  'line\nbreak\ttab\rcarriage\u0000\u001f',
  'ünïçø∂é — ‱ 🦕 \u{1F600}',
  'lone surrogate pair text \u{10FFFF}',
  '{"#bigint": "1"}',
  'tag',
  'mbt::actionTaken',
  '/',
  ' ',
  'x' * 200,
];

const _recordKeys = <String>[
  'a',
  'b',
  'c',
  'x',
  'key_1',
  'Ünï',
  'k with space',
  'z',
];

const _variantTags = <String>['Idle', 'Pending', 'Wrapping', 'Alt'];

ItfValue _randomValue(Random rng, int depth) {
  final roll = rng.nextInt(10);
  if (depth <= 0 || roll < 5) return _randomLeaf(rng);
  if (roll < 8) {
    final target = 1 + rng.nextInt(4);
    final fields = <String, ItfValue>{};
    var attempts = 0;
    while (fields.length < target && attempts++ < 60) {
      final key = _recordKeys[rng.nextInt(_recordKeys.length)];
      if (fields.containsKey(key)) continue;
      fields[key] = _randomValue(rng, depth - 1);
    }
    return ItfRecord(fields);
  }
  return ItfVariant(
    _variantTags[rng.nextInt(_variantTags.length)],
    _randomValue(rng, depth - 1),
  );
}

ItfValue _randomLeaf(Random rng) {
  switch (rng.nextInt(4)) {
    case 0:
      return ItfInt(_randomBigInt(rng));
    case 1:
      return ItfBool(rng.nextBool());
    case 2:
      return ItfString(_weirdStrings[rng.nextInt(_weirdStrings.length)]);
    default:
      return const ItfUnit();
  }
}

/// Random BigInt with up to 50 digits (magnitude below 10^50).
BigInt _randomBigInt(Random rng) {
  if (rng.nextInt(20) == 0) return BigInt.zero;
  final digits = 1 + rng.nextInt(50);
  final buffer = StringBuffer();
  if (digits == 1) {
    buffer.write(rng.nextInt(10));
  } else {
    buffer.write(1 + rng.nextInt(9));
    for (var digit = 1; digit < digits; digit++) {
      buffer.write(rng.nextInt(10));
    }
  }
  final magnitude = BigInt.parse(buffer.toString());
  return rng.nextBool() ? magnitude : -magnitude;
}

/// Rebuilds the tree with every record's field insertion order reversed.
ItfValue _permute(ItfValue value) => switch (value) {
  ItfRecord(:final fields) => ItfRecord({
    for (final entry in fields.entries.toList().reversed)
      entry.key: _permute(entry.value),
  }),
  ItfVariant(:final tag, :final payload) => ItfVariant(tag, _permute(payload)),
  _ => value,
};

/// Canonical ITF JSON encoding of a supported [ItfValue].
String _encodeItfJson(ItfValue value) => switch (value) {
  ItfInt(value: final intValue) => '{"#bigint": "$intValue"}',
  ItfBool(value: final boolValue) => '$boolValue',
  ItfString(value: final stringValue) => jsonEncode(stringValue),
  ItfUnit() => '{"#tup": []}',
  ItfRecord(:final fields) =>
    '{'
        '${fields.entries.map((entry) => '${jsonEncode(entry.key)}: ${_encodeItfJson(entry.value)}').join(', ')}'
        '}',
  ItfVariant(:final tag, :final payload) =>
    '{"tag": ${jsonEncode(tag)}, "value": ${_encodeItfJson(payload)}}',
};

/// Wraps a canonical ITF value into a minimal valid one-state MBT trace.
String _traceJsonEmbedding(String encodedValue) =>
    '{'
    '"#meta": {"format": "ITF", "description": "pbt"},'
    '"vars": ["v"],'
    '"states": [{'
    '"#meta": {"index": 0}, '
    '"mbt::actionTaken": "init", '
    '"mbt::nondetPicks": {"n": {"tag": "None", "value": {"#tup": []}}}, '
    '"v": $encodedValue'
    '}]}';

// ---------------------------------------------------------------------------
// Fuzz payload generation
// ---------------------------------------------------------------------------

Map<String, Object?> _baseState0() => <String, Object?>{
  '#meta': <String, Object?>{'index': 0},
  'mbt::actionTaken': 'init',
  'mbt::nondetPicks': <String, Object?>{},
  'count': <String, Object?>{'#bigint': '0'},
};

Map<String, Object?> _baseState1() => <String, Object?>{
  '#meta': <String, Object?>{'index': 1},
  'mbt::actionTaken': 'bump',
  'mbt::nondetPicks': <String, Object?>{
    'n': <String, Object?>{
      'tag': 'Some',
      'value': <String, Object?>{'#bigint': '2'},
    },
  },
  'count': <String, Object?>{'#bigint': '2'},
};

Map<String, Object?> _baseTrace() => <String, Object?>{
  '#meta': <String, Object?>{'format': 'ITF', 'description': 'pbt fuzz base'},
  'vars': <Object?>['count'],
  'states': <Object?>[_baseState0(), _baseState1()],
};

(String, String) _mutatedPayload(Random rng, int iteration) {
  final roll = rng.nextInt(20);
  if (roll < 5) return _invalidJsonPayload(rng);
  if (roll < 14) return _structuralPayload(rng);
  if (roll < 17) return _duplicateKeyPayload(rng);
  return _surgeryPayload(rng, iteration);
}

/// Syntactically invalid JSON: random garbage without any closing brace, or
/// a strict prefix of a valid trace (both can never parse).
(String, String) _invalidJsonPayload(Random rng) {
  if (rng.nextBool()) {
    const alphabet = 'abcmeta"{}:,0123456789[]#';
    final length = rng.nextInt(60);
    final buffer = StringBuffer('{');
    for (var i = 0; i < length; i++) {
      buffer.write(alphabet[rng.nextInt(alphabet.length)]);
    }
    return (
      buffer.toString(),
      'random garbage JSON starting with an unclosed object',
    );
  }
  final base = jsonEncode(_baseTrace());
  final cut = 1 + rng.nextInt(base.length - 1);
  return (base.substring(0, cut), 'strict prefix of a valid trace');
}

/// Structurally invalid traces (valid JSON, invalid ITF).
(String, String) _structuralPayload(Random rng) {
  final trace = _baseTrace();
  final states = trace['states']! as List<Object?>;
  final state1 = states[1]! as Map<String, Object?>;
  const wrongFormats = <Object?>['itf', 'TLA', '', 'ITF2', 42, null, true];
  final pick = rng.nextInt(30);
  switch (pick) {
    case 0:
      trace.remove('#meta');
      return (jsonEncode(trace), 'missing "#meta"');
    case 1:
      trace['#meta'] = 'not-an-object';
      return (jsonEncode(trace), '"#meta" is not an object');
    case 2:
      trace['#meta'] = <String, Object?>{};
      return (jsonEncode(trace), '"#meta" without format');
    case 3:
      (trace['#meta']! as Map<String, Object?>)['format'] =
          wrongFormats[rng.nextInt(wrongFormats.length)];
      return (jsonEncode(trace), 'wrong "#meta".format');
    case 4:
      trace.remove('vars');
      return (jsonEncode(trace), 'missing "vars"');
    case 5:
      trace['vars'] = 'count';
      return (jsonEncode(trace), '"vars" is not an array');
    case 6:
      trace['vars'] = <Object?>['count', '#meta'];
      return (jsonEncode(trace), '"vars" with a #-prefixed entry');
    case 7:
      trace['vars'] = <Object?>['count', ''];
      return (jsonEncode(trace), '"vars" with an empty entry');
    case 8:
      trace.remove('states');
      return (jsonEncode(trace), 'missing "states"');
    case 9:
      trace['states'] = <Object?>[];
      return (jsonEncode(trace), 'empty "states"');
    case 10:
      trace['states'] = 'nope';
      return (jsonEncode(trace), '"states" is not an array');
    case 11:
      states[0] = 'not-an-object';
      return (jsonEncode(trace), 'states[0] is not an object');
    case 12:
      final state0 = states[0]! as Map<String, Object?>;
      state0.remove('mbt::actionTaken');
      return (jsonEncode(trace), 'states[0] without mbt::actionTaken');
    case 13:
      final state0 = states[0]! as Map<String, Object?>;
      state0['mbt::actionTaken'] = 'init2';
      return (jsonEncode(trace), 'states[0] actionTaken is not "init"');
    case 14:
      state1.remove('mbt::nondetPicks');
      return (jsonEncode(trace), 'states[1] without mbt::nondetPicks');
    case 15:
      state1['mbt::nondetPicks'] = 'nope';
      return (jsonEncode(trace), '"mbt::nondetPicks" is not an object');
    case 16:
      state1['mbt::nondetPicks'] = {
        'n': {
          'tag': 'Maybe',
          'value': {'#tup': <Object?>[]},
        },
      };
      return (jsonEncode(trace), 'unknown nondet pick tag');
    case 17:
      state1['mbt::nondetPicks'] = {
        'n': {
          'tag': 'None',
          'value': {'#bigint': '1'},
        },
      };
      return (jsonEncode(trace), '"None" pick with a non-unit payload');
    case 18:
      state1['mbt::nondetPicks'] = {'n': 'not-an-object'};
      return (jsonEncode(trace), 'pick entry is not an object');
    case 19:
      state1['mbt::weird'] = true;
      return (jsonEncode(trace), 'unknown mbt::* key in states[1]');
    case 20:
      state1['#weird'] = true;
      return (jsonEncode(trace), '#-prefixed key in states[1]');
    case 21:
      state1.remove('count');
      return (jsonEncode(trace), 'states[1] missing the declared variable');
    case 22:
      state1['extra'] = {'#bigint': '9'};
      return (jsonEncode(trace), 'states[1] with an extra state field');
    case 23:
      (state1['#meta']! as Map<String, Object?>)['index'] = 7;
      return (jsonEncode(trace), 'states[1] "#meta".index mismatch');
    case 24:
      final badValues = <Object?>[
        5,
        1.5,
        null,
        <Object?>['x'],
        <String, Object?>{},
        {'#bigint': '01'},
        {'#bigint': '+1'},
        {'#bigint': '-0'},
        {'#bigint': ''},
        {'#bigint': '1.5'},
        {'#bigint': ' 1'},
        {'#bigint': 5},
        {'#bigint': null},
        {'#bigint': '1', 'extra': 2},
        {
          '#tup': [1],
        },
        {'#tup': 'x'},
        {'#other': 1},
        {'tag': 'OnlyTag'},
        {'tag': 5, 'value': 1},
        {'tag': 'Some'},
        {'tag': 'x', 'value': 1, 'extra': 2},
      ];
      (states[0]! as Map<String, Object?>)['count'] =
          badValues[rng.nextInt(badValues.length)];
      return (jsonEncode(trace), 'malformed state value in states[0]');
    case 25:
      (state1['mbt::nondetPicks']! as Map<String, Object?>)[''] = {
        'tag': 'Some',
        'value': {'#bigint': '1'},
      };
      return (jsonEncode(trace), 'empty nondet pick key');
    case 26:
      return (jsonEncode(<Object?>[trace]), 'trace is an array');
    case 27:
      return (jsonEncode('a trace'), 'trace is a string');
    case 28:
      return ('null', 'trace is null');
    default:
      return (jsonEncode(<String, Object?>{}), 'trace is an empty object');
  }
}

/// Raw JSON documents with duplicated object keys at various positions.
(String, String) _duplicateKeyPayload(Random rng) {
  final states0 = jsonEncode(_baseState0());
  final states1 = jsonEncode(_baseState1());
  switch (rng.nextInt(5)) {
    case 0:
      return (
        '{"#meta": {"format": "ITF"}, "#meta": {"format": "ITF"}, '
            '"vars": ["count"], "states": [$states0, $states1]}',
        'duplicate "#meta" key at the root',
      );
    case 1:
      return (
        '{"#meta": {"format": "ITF"}, "vars": ["count"], "vars": ["count"], '
            '"states": [$states0, $states1]}',
        'duplicate "vars" key at the root',
      );
    case 2:
      return (
        '{"#meta": {"format": "ITF"}, "vars": ["count"], '
            '"states": [$states0, $states1], "states": [$states0]}',
        'duplicate "states" key at the root',
      );
    case 3:
      final duplicated = states1.replaceFirst(
        '"count":{"#bigint":"2"}',
        '"count":{"#bigint":"2"},"count":{"#bigint":"3"}',
      );
      return (
        '{"#meta": {"format": "ITF"}, "vars": ["count"], '
            '"states": [$states0, $duplicated]}',
        'duplicate "count" key inside states[1]',
      );
    default:
      final duplicatedPicks = states1.replaceFirst(
        '"n":{"tag":"Some","value":{"#bigint":"2"}}',
        '"n":{"tag":"Some","value":{"#bigint":"2"}},'
            '"n":{"tag":"Some","value":{"#bigint":"3"}}',
      );
      return (
        '{"#meta": {"format": "ITF"}, "vars": ["count"], '
            '"states": [$states0, $duplicatedPicks]}',
        'duplicate "n" key inside mbt::nondetPicks',
      );
  }
}

/// Text surgeries on a valid trace that are invalid by construction.
(String, String) _surgeryPayload(Random rng, int iteration) {
  final base = jsonEncode(_baseTrace());
  const stateValue = '"count":{"#bigint":"0"}';
  if (!base.contains(stateValue)) {
    throw StateError('Fuzz base trace no longer contains "$stateValue"');
  }
  switch ((iteration + rng.nextInt(3)) % 5) {
    case 0:
      return (
        base.replaceFirst('"ITF"', '"TLA"'),
        'surgery: wrong "#meta".format',
      );
    case 1:
      return (
        base.replaceFirst(stateValue, '"count":5'),
        'surgery: raw JSON number as a state value',
      );
    case 2:
      return (
        base.replaceFirst(stateValue, '"count":null'),
        'surgery: null as a state value',
      );
    case 3:
      return (
        base.replaceFirst(stateValue, '$stateValue,"extra":{"#bigint":"1"}'),
        'surgery: extra state field injected into states[0]',
      );
    default:
      return (
        base.replaceFirst(',$stateValue', ''),
        'surgery: declared variable removed from states[0]',
      );
  }
}
