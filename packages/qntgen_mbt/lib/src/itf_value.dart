/// Strict, immutable model of the ITF values supported by qntgen_mbt.
///
/// The supported encoding is the subset emitted by the official Quint MBT
/// backend (`quint run --mbt`) for the supported value model:
///
/// | Quint type | ITF JSON encoding                      | Dart value   |
/// |------------|----------------------------------------|--------------|
/// | int        | `{"#bigint": "<decimal>"}`             | [ItfInt]     |
/// | bool       | `true` / `false`                       | [ItfBool]    |
/// | str        | JSON string                            | [ItfString]  |
/// | unit       | `{"#tup": []}`                         | [ItfUnit]    |
/// | Record     | `{"field": <value>, ...}`              | [ItfRecord]  |
/// | Variant    | `{"tag": "Tag", "value": <payload>}`   | [ItfVariant] |
///
/// Everything else is rejected with [ItfDecodeException]: raw JSON numbers
/// (integers must use `#bigint`), `null`, JSON arrays, sets, maps, non-empty
/// tuples, and unknown `#`-prefixed objects. Integers are arbitrary precision
/// ([BigInt]) and never routed through a lossy JSON number.
library;

import 'dart:convert';

/// Thrown when JSON data does not match the strictly supported ITF value or
/// trace encoding.
class ItfDecodeException implements Exception {
  /// Human-readable description of the rejected input.
  final String message;

  const ItfDecodeException(this.message);

  @override
  String toString() => 'ItfDecodeException: $message';
}

/// Immutable ITF value with structural equality.
///
/// Record equality is independent of field insertion order; variant equality
/// compares the tag and the payload recursively.
sealed class ItfValue {
  const ItfValue();

  /// Decodes the given decoded-JSON structure strictly.
  ///
  /// Throws [ItfDecodeException] for anything outside the supported encoding.
  factory ItfValue.fromJson(Object? json) => decodeItfValue(json);

  /// Human-readable, deterministic rendering used in conformance reports.
  String format();

  @override
  String toString();
}

/// Arbitrary-precision Quint `int`.
final class ItfInt extends ItfValue {
  final BigInt value;

  const ItfInt(this.value);

  @override
  String format() => value.toString();

  @override
  String toString() => 'ItfInt($value)';

  @override
  bool operator ==(Object other) => other is ItfInt && other.value == value;

  @override
  int get hashCode => Object.hash(ItfInt, value);
}

/// Quint `bool`.
final class ItfBool extends ItfValue {
  final bool value;

  const ItfBool(this.value);

  @override
  String format() => '$value';

  @override
  String toString() => 'ItfBool($value)';

  @override
  bool operator ==(Object other) => other is ItfBool && other.value == value;

  @override
  int get hashCode => Object.hash(ItfBool, value);
}

/// Quint `str`.
final class ItfString extends ItfValue {
  final String value;

  const ItfString(this.value);

  @override
  String format() => jsonEncode(value);

  @override
  String toString() => 'ItfString(${jsonEncode(value)})';

  @override
  bool operator ==(Object other) => other is ItfString && other.value == value;

  @override
  int get hashCode => Object.hash(ItfString, value);
}

/// The unit value `{"#tup": []}`.
final class ItfUnit extends ItfValue {
  const ItfUnit();

  @override
  String format() => 'unit';

  @override
  String toString() => 'ItfUnit()';

  @override
  bool operator ==(Object other) => other is ItfUnit;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Quint Record: named fields with order-independent structural equality.
final class ItfRecord extends ItfValue {
  /// Unmodifiable, defensively copied field map.
  final Map<String, ItfValue> fields;

  ItfRecord(Map<String, ItfValue> fields)
    : fields = Map.unmodifiable(Map<String, ItfValue>.of(fields));

  @override
  String format() {
    final names = fields.keys.toList()..sort();
    final body = names
        .map((name) => '$name: ${fields[name]!.format()}')
        .join(', ');
    return '{$body}';
  }

  @override
  String toString() => 'ItfRecord(${format()})';

  @override
  bool operator ==(Object other) {
    if (other is! ItfRecord) return false;
    if (other.fields.length != fields.length) return false;
    for (final entry in fields.entries) {
      final otherValue = other.fields[entry.key];
      if (otherValue == null || otherValue != entry.value) {
        return false;
      }
    }
    return true;
  }

  /// Order-independent: sums the per-entry hashes.
  @override
  int get hashCode {
    var hash = 0;
    for (final entry in fields.entries) {
      hash += Object.hash(entry.key, entry.value);
    }
    return hash;
  }
}

/// Quint Variant: tag and payload.
final class ItfVariant extends ItfValue {
  final String tag;
  final ItfValue payload;

  const ItfVariant(this.tag, this.payload);

  @override
  String format() => '$tag(${payload.format()})';

  @override
  String toString() => 'ItfVariant(${format()})';

  @override
  bool operator ==(Object other) =>
      other is ItfVariant && other.tag == tag && other.payload == payload;

  @override
  int get hashCode => Object.hash(ItfVariant, tag, payload);
}

/// `Some(value)` / `None` options used by `mbt::nondetPicks` metadata.
sealed class ItfOption {
  const ItfOption();
}

/// A bound nondet pick with its recorded payload.
final class ItfSome extends ItfOption {
  final ItfValue value;

  const ItfSome(this.value);

  @override
  String toString() => 'Some(${value.format()})';

  @override
  bool operator ==(Object other) => other is ItfSome && other.value == value;

  @override
  int get hashCode => Object.hash(ItfSome, value);
}

/// An unbound nondet pick (recorded with the unit payload in the trace).
final class ItfNone extends ItfOption {
  const ItfNone();

  @override
  String toString() => 'None';

  @override
  bool operator ==(Object other) => other is ItfNone;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Canonical decimal integer: "0", or optional "-" followed by [1-9][0-9]*.
final RegExp _decimalPattern = RegExp(r'^(0|-?[1-9][0-9]*)$');

/// Strictly decodes a decoded-JSON structure into an [ItfValue].
///
/// Throws [ItfDecodeException] for anything outside the supported encoding.
ItfValue decodeItfValue(Object? json, {bool pickPayload = false}) {
  if (json == null) {
    throw const ItfDecodeException('null is not a supported ITF value');
  }
  if (json is bool) {
    return ItfBool(json);
  }
  if (json is String) {
    return ItfString(json);
  }
  if (json is num) {
    throw ItfDecodeException(
      'raw JSON number "$json" is not a supported ITF value: Quint integers '
      'must be encoded as {"#bigint": "<decimal string>"}',
    );
  }
  if (json is List) {
    throw const ItfDecodeException('JSON arrays are not supported ITF values');
  }
  if (json is Map) {
    // Keys starting with "#" are reserved for tagged ITF encodings.
    final hashKeys = json.keys.where((key) => '$key'.startsWith('#')).toList()
      ..sort();
    if (hashKeys.isNotEmpty) {
      if (json.length == 1 && json.containsKey('#bigint')) {
        return _decodeBigint(json);
      }
      if (json.length == 1 && json.containsKey('#tup')) {
        return _decodeTup(json);
      }
      throw ItfDecodeException(
        'unknown #-prefixed or unsupported ITF object encoding '
        '(keys: ${hashKeys.join(', ')}); supported encodings are '
        '{"#bigint": ...}, {"#tup": []}, {"tag": ..., "value": ...} and '
        'records of ITF values',
      );
    }
    // ITF reserves the "tag" key for variants; records must not use it.
    if (json.containsKey('tag') &&
        (!pickPayload ||
            (json.length == 2 &&
                json.containsKey('value') &&
                json['tag'] is String &&
                (json['tag'] as String).isNotEmpty))) {
      return _decodeVariantObject(json, pickPayload);
    }
    return _decodeRecord(json, pickPayload);
  }
  throw ItfDecodeException(
    'unsupported JSON value of type ${json.runtimeType}',
  );
}

ItfInt _decodeBigint(Map<Object?, Object?> json) {
  if (json.length != 1) {
    throw const ItfDecodeException(
      'malformed "#bigint" object: expected exactly the key "#bigint"',
    );
  }
  final raw = json['#bigint'];
  if (raw is! String) {
    throw ItfDecodeException(
      'malformed "#bigint": expected a decimal string, got ${_preview(raw)}',
    );
  }
  if (!_decimalPattern.hasMatch(raw)) {
    throw ItfDecodeException(
      'malformed "#bigint": "$raw" is not a canonical decimal integer',
    );
  }
  return ItfInt(BigInt.parse(raw));
}

ItfUnit _decodeTup(Map<Object?, Object?> json) {
  if (json.length != 1) {
    throw const ItfDecodeException(
      'malformed "#tup" object: expected exactly the key "#tup"',
    );
  }
  final raw = json['#tup'];
  if (raw is List && raw.isEmpty) {
    return const ItfUnit();
  }
  throw ItfDecodeException(
    'only the unit value {"#tup": []} is supported; non-empty "#tup" tuples '
    'are rejected (got ${_preview(json)})',
  );
}

ItfVariant _decodeVariantObject(Map<Object?, Object?> json, bool pickPayload) {
  if (json.length != 2 || !json.containsKey('value')) {
    throw ItfDecodeException(
      'malformed variant: expected exactly {"tag": ..., "value": ...}, '
      'got ${_preview(json)} (records with a "tag" field are not '
      'supported because ITF reserves it for variants)',
    );
  }
  final tag = json['tag'];
  if (tag is! String || tag.isEmpty) {
    throw ItfDecodeException(
      'malformed variant: "tag" must be a non-empty string, '
      'got ${_preview(tag)}',
    );
  }
  return ItfVariant(
    tag,
    decodeItfValue(json['value'], pickPayload: pickPayload),
  );
}

ItfRecord _decodeRecord(Map<Object?, Object?> json, bool pickPayload) {
  if (json.isEmpty) {
    throw const ItfDecodeException(
      'malformed record: Quint records have at least one field (got {})',
    );
  }
  final fields = <String, ItfValue>{};
  for (final entry in json.entries) {
    final key = entry.key;
    if (key is! String || key.isEmpty) {
      throw ItfDecodeException(
        'malformed record: field names must be non-empty strings, '
        'got ${_preview(key)}',
      );
    }
    fields[key] = decodeItfValue(entry.value, pickPayload: pickPayload);
  }
  return ItfRecord(fields);
}

String _preview(Object? value) {
  try {
    final encoded = jsonEncode(value);
    return encoded.length <= 60 ? encoded : '${encoded.substring(0, 60)}...';
  } on JsonUnsupportedObjectError {
    return value.runtimeType.toString();
  }
}
