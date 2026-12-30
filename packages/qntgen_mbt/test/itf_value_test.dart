import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

void main() {
  group('ItfValue structural equality', () {
    test('record equality is independent of field insertion order', () {
      final a = ItfRecord({'a': ItfInt(BigInt.one), 'b': ItfBool(true)});
      final b = ItfRecord({'b': ItfBool(true), 'a': ItfInt(BigInt.one)});
      expect(a, equals(b));
      expect(b, equals(a));
      expect(a.hashCode, b.hashCode);
      expect(a.format(), b.format());
      expect(a, isNot(ItfRecord({'a': ItfInt(BigInt.one)})));
    });

    test('nested variants and records compare recursively', () {
      final a = ItfVariant(
        'Pending',
        ItfRecord({'n': ItfInt(BigInt.from(-1)), 'ok': ItfBool(false)}),
      );
      final b = ItfVariant(
        'Pending',
        ItfRecord({'ok': ItfBool(false), 'n': ItfInt(BigInt.from(-1))}),
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(ItfVariant('Failed', b.payload)));
      expect(a, isNot(ItfVariant('Pending', ItfUnit())));
    });

    test('huge BigInts beyond 2^64 keep full precision', () {
      const digits =
          '123456789012345678901234567890123456789012345678901234567890';
      final value = ItfValue.fromJson({'#bigint': digits});
      expect(value, isA<ItfInt>());
      expect((value as ItfInt).value, BigInt.parse(digits));
      expect(value, ItfInt(BigInt.parse(digits)));
      expect(value.hashCode, ItfInt(BigInt.parse(digits)).hashCode);
      expect(value, isNot(ItfInt(BigInt.parse('${digits}9'))));
      // Values that only differ beyond the 64-bit range are distinct.
      expect(
        ItfInt(BigInt.parse('18446744073709551616')),
        isNot(ItfInt(BigInt.parse('18446744073709551617'))),
      );
    });

    test('unit, bool, string and int equality', () {
      expect(ItfUnit(), ItfUnit());
      expect(ItfBool(true), ItfBool(true));
      expect(ItfBool(true), isNot(ItfBool(false)));
      expect(ItfString('start'), ItfString('start'));
      expect(ItfString('start'), isNot(ItfString('end')));
      expect(ItfInt(BigInt.one), ItfInt(BigInt.parse('1')));
      // Distinct types never compare equal even with similar payloads.
      expect(ItfInt(BigInt.one), isNot(ItfString('1')));
      expect(ItfUnit(), isNot(ItfRecord(const {})));
    });

    test('ItfOption equality', () {
      expect(ItfSome(ItfInt(BigInt.one)), ItfSome(ItfInt(BigInt.parse('1'))));
      expect(ItfSome(ItfInt(BigInt.one)), isNot(ItfSome(ItfUnit())));
      expect(ItfNone(), ItfNone());
      expect(ItfNone(), isNot(ItfSome(ItfUnit())));
    });
  });

  group('ItfRecord defensiveness', () {
    test('fields are an unmodifiable defensive copy', () {
      final input = <String, ItfValue>{'a': ItfInt(BigInt.one)};
      final record = ItfRecord(input);
      input['b'] = ItfBool(false);
      expect(record.fields.containsKey('b'), isFalse);
      expect(() {
        record.fields['c'] = ItfBool(true);
      }, throwsUnsupportedError);
      expect(() {
        record.fields.clear();
      }, throwsUnsupportedError);
    });
  });

  group('ItfValue.fromJson strict decoding', () {
    test('decodes all supported encodings', () {
      expect(ItfValue.fromJson({'#bigint': '0'}), ItfInt(BigInt.zero));
      expect(ItfValue.fromJson({'#bigint': '-5'}), ItfInt(BigInt.from(-5)));
      expect(ItfValue.fromJson(true), ItfBool(true));
      expect(ItfValue.fromJson(false), ItfBool(false));
      expect(ItfValue.fromJson('start'), ItfString('start'));
      expect(ItfValue.fromJson({'#tup': <Object?>[]}), ItfUnit());
      expect(
        ItfValue.fromJson({
          'a': {'#bigint': '1'},
          'b': false,
          'c': 'x',
        }),
        ItfRecord({
          'a': ItfInt(BigInt.one),
          'b': ItfBool(false),
          'c': ItfString('x'),
        }),
      );
      // Nested records and variants inside records.
      expect(
        ItfValue.fromJson({
          'inner': {
            'deep': {'#bigint': '-1'},
          },
          'status': {
            'tag': 'Pending',
            'value': {'#bigint': '2'},
          },
        }),
        ItfRecord({
          'inner': ItfRecord({'deep': ItfInt(BigInt.from(-1))}),
          'status': ItfVariant('Pending', ItfInt(BigInt.two)),
        }),
      );
      expect(
        ItfValue.fromJson({
          'tag': 'Idle',
          'value': {'#tup': <Object?>[]},
        }),
        ItfVariant('Idle', ItfUnit()),
      );
      expect(
        ItfValue.fromJson({
          'tag': 'Pending',
          'value': {'#bigint': '-1'},
        }),
        ItfVariant('Pending', ItfInt(BigInt.from(-1))),
      );
    });

    test('rejects raw JSON numbers', () {
      final rawNumbers = <Object?>[3, -7, 3.5];
      for (final raw in rawNumbers) {
        expect(
          () => ItfValue.fromJson(raw),
          throwsA(
            isA<ItfDecodeException>().having(
              (error) => error.message,
              'message',
              contains('raw JSON number'),
            ),
          ),
          reason: '$raw must be rejected as a raw JSON number',
        );
      }
      // A raw number where "#bigint" is expected is malformed metadata.
      expect(
        () => ItfValue.fromJson({'#bigint': 123}),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects null and arrays', () {
      expect(() => ItfValue.fromJson(null), throwsA(isA<ItfDecodeException>()));
      expect(
        () => ItfValue.fromJson([
          {'#bigint': '1'},
        ]),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects malformed "#bigint" objects', () {
      final badPayloads = [
        '',
        '-0',
        '-01',
        '12a',
        '1.5',
        '1e3',
        '+5',
        '007',
        ' 1',
        '0x10',
        '--1',
      ];
      for (final payload in badPayloads) {
        expect(
          () => ItfValue.fromJson({'#bigint': payload}),
          throwsA(isA<ItfDecodeException>()),
          reason: '"$payload" must be rejected',
        );
      }
      expect(
        () => ItfValue.fromJson({'#bigint': '1', 'extra': 2}),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects "#set", "#map" and unknown #-prefixed objects', () {
      expect(
        () => ItfValue.fromJson({'#set': <Object?>[]}),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({'#map': <String, Object?>{}}),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({'#foo': 1}),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson(<String, Object?>{}),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects non-empty "#tup" tuples', () {
      expect(
        () => ItfValue.fromJson({
          '#tup': [
            {'#bigint': '1'},
          ],
        }),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({'#tup': 'nope'}),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('bound picks can contain a record with a tag field', () {
      expect(
        decodeItfValue({
          'tag': {'#bigint': '1'},
        }, pickPayload: true),
        isA<ItfRecord>(),
      );
    });

    test('rejects records using the reserved "tag" field', () {
      // ITF reserves the "tag" key for variants, so a Quint record field
      // named "tag" cannot be represented and must be rejected.
      expect(
        () => ItfValue.fromJson({
          'tag': {'#bigint': '1'},
          'other': {'#bigint': '2'},
        }),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('rejects malformed variants', () {
      expect(
        () => ItfValue.fromJson({'tag': 'X'}),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({
          'tag': 'X',
          'value': {'#tup': <Object?>[]},
          'extra': 1,
        }),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({
          'tag': '',
          'value': {'#tup': <Object?>[]},
        }),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => ItfValue.fromJson({
          'tag': 3,
          'value': {'#tup': <Object?>[]},
        }),
        throwsA(isA<ItfDecodeException>()),
      );
    });
  });

  group('formatting', () {
    test('format() is deterministic and human readable', () {
      expect(ItfInt(BigInt.from(8)).format(), '8');
      expect(ItfInt(BigInt.from(-5)).format(), '-5');
      expect(ItfBool(false).format(), 'false');
      expect(ItfString('x"y').format(), '"x\\"y"');
      expect(ItfUnit().format(), 'unit');
      expect(
        ItfRecord({'b': ItfBool(true), 'a': ItfInt(BigInt.one)}).format(),
        '{a: 1, b: true}',
      );
      expect(
        ItfVariant('Pending', ItfInt(BigInt.from(-1))).format(),
        'Pending(-1)',
      );
    });

    test('toString() includes the value type', () {
      expect(ItfInt(BigInt.one).toString(), 'ItfInt(1)');
      expect(ItfBool(true).toString(), 'ItfBool(true)');
      expect(ItfString('x').toString(), 'ItfString("x")');
      expect(ItfUnit().toString(), 'ItfUnit()');
      expect(
        ItfRecord({'a': ItfInt(BigInt.one)}).toString(),
        'ItfRecord({a: 1})',
      );
      expect(
        ItfVariant('Idle', ItfUnit()).toString(),
        'ItfVariant(Idle(unit))',
      );
    });
  });
}
