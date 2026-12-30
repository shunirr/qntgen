/// Strict decoding of ITF traces and their Quint MBT metadata.
///
/// Expected behavior comes exclusively from official Quint MBT ITF traces
/// (`quint run --mbt --out-itf=...`). This library validates the trace
/// structure, separates the MBT metadata from the state variables and rejects
/// malformed or unknown metadata instead of skipping it.
library;

import 'dart:convert';

import 'itf_value.dart';

/// One state of a decoded ITF trace.
///
/// [actionTaken] and [nondetPicks] come from the Quint MBT metadata; [fields]
/// are the decoded state variables with all metadata keys removed.
final class ItfState {
  /// Position of this state in [ItfTrace.states].
  final int index;

  /// `"mbt::actionTaken"` of this state: `"init"` for `states[0]`, otherwise
  /// the name of the action that produced this state from the previous one.
  final String actionTaken;

  /// `"mbt::nondetPicks"` of this state: binding name -> Some/None.
  final Map<String, ItfOption> nondetPicks;

  /// Decoded state variables (no `#meta`, no `mbt::*` keys). Unmodifiable.
  final Map<String, ItfValue> fields;

  /// Raw per-state `"#meta"` object (empty when absent). Unmodifiable.
  final Map<String, Object?> meta;

  ItfState({
    required this.index,
    required this.actionTaken,
    Map<String, ItfOption> nondetPicks = const {},
    Map<String, ItfValue> fields = const {},
    Map<String, Object?> meta = const {},
  }) : nondetPicks = Map.unmodifiable(Map<String, ItfOption>.of(nondetPicks)),
       fields = Map.unmodifiable(Map<String, ItfValue>.of(fields)),
       meta = Map.unmodifiable(Map<String, Object?>.of(meta));
}

/// A decoded ITF trace with its Quint MBT metadata.
final class ItfTrace {
  /// Raw top-level `"#meta"` object. Unmodifiable.
  final Map<String, Object?> meta;

  /// State variable names: deduplicated, with `mbt::*` metadata names removed
  /// (Quint 0.35.1 duplicates them). First-occurrence order. Unmodifiable.
  final List<String> vars;

  /// Decoded states; never empty (the decoder rejects empty `states`).
  final List<ItfState> states;

  ItfTrace({
    required Map<String, Object?> meta,
    required List<String> vars,
    required List<ItfState> states,
  }) : meta = Map.unmodifiable(Map<String, Object?>.of(meta)),
       vars = List.unmodifiable(List<String>.of(vars)),
       states = List.unmodifiable(List<ItfState>.of(states));

  /// `"#meta".seed` when present as a string, otherwise null.
  String? get seed {
    final value = meta['seed'];
    return value is String ? value : null;
  }
}

/// Decodes an ITF trace from a JSON string.
///
/// Throws [ItfDecodeException] on invalid JSON, duplicate object keys,
/// malformed ITF, or unsupported value encodings.
ItfTrace decodeItfTraceJson(String jsonString) {
  _assertNoDuplicateJsonKeys(jsonString);
  final Object? decoded;
  try {
    decoded = jsonDecode(jsonString);
  } on FormatException catch (error) {
    throw ItfDecodeException('invalid JSON: ${error.message}');
  }
  return decodeItfTrace(decoded);
}

void _assertNoDuplicateJsonKeys(String source) {
  final scanner = _StrictJsonKeyScanner(source);
  scanner.scan();
}

final class _StrictJsonKeyScanner {
  _StrictJsonKeyScanner(this.source);

  final String source;
  int offset = 0;

  void scan() {
    _skipSpace();
    if (offset >= source.length) {
      throw const ItfDecodeException('invalid JSON: empty input');
    }
    _scanValue();
    _skipSpace();
    if (offset != source.length) {
      throw ItfDecodeException(
        'invalid JSON: unexpected trailing input at offset $offset',
      );
    }
  }

  void _scanValue() {
    _skipSpace();
    if (offset >= source.length) {
      throw ItfDecodeException(
        'invalid JSON: unexpected end of input at offset $offset',
      );
    }
    final char = source[offset];
    if (char == '{') {
      _scanObject();
    } else if (char == '[') {
      _scanArray();
    } else if (char == '"') {
      _scanString();
    } else if (source.startsWith('true', offset)) {
      offset += 4;
    } else if (source.startsWith('false', offset)) {
      offset += 5;
    } else if (source.startsWith('null', offset)) {
      offset += 4;
    } else if (char == '-' || _isDigit(char)) {
      _scanNumber();
    } else {
      throw ItfDecodeException(
        'invalid JSON: unexpected character "$char" at offset $offset',
      );
    }
  }

  void _scanObject() {
    offset++;
    _skipSpace();
    if (_take('}')) return;
    final keys = <String>{};
    while (true) {
      _skipSpace();
      if (offset >= source.length || source[offset] != '"') {
        throw ItfDecodeException(
          'invalid JSON: expected object key at offset $offset',
        );
      }
      final key = _scanString();
      if (!keys.add(key)) {
        throw ItfDecodeException('invalid JSON: duplicate object key "$key"');
      }
      _skipSpace();
      if (!_take(':')) {
        throw ItfDecodeException(
          'invalid JSON: expected ":" after key "$key" at offset $offset',
        );
      }
      _scanValue();
      _skipSpace();
      if (_take('}')) return;
      if (!_take(',')) {
        throw ItfDecodeException(
          'invalid JSON: expected "," or "}" at offset $offset',
        );
      }
    }
  }

  void _scanArray() {
    offset++;
    _skipSpace();
    if (_take(']')) return;
    while (true) {
      _scanValue();
      _skipSpace();
      if (_take(']')) return;
      if (!_take(',')) {
        throw ItfDecodeException(
          'invalid JSON: expected "," or "]" at offset $offset',
        );
      }
    }
  }

  String _scanString() {
    final start = offset++;
    var escaped = false;
    while (offset < source.length) {
      final unit = source.codeUnitAt(offset);
      if (escaped) {
        escaped = false;
      } else if (unit == 0x5c) {
        escaped = true;
      } else if (unit == 0x22) {
        offset++;
        try {
          return jsonDecode(source.substring(start, offset)) as String;
        } on FormatException catch (error) {
          throw ItfDecodeException('invalid JSON string: ${error.message}');
        }
      } else if (unit < 0x20) {
        throw ItfDecodeException(
          'invalid JSON: unescaped control character at offset $offset',
        );
      }
      offset++;
    }
    throw ItfDecodeException(
      'invalid JSON: unterminated string at offset $start',
    );
  }

  void _scanNumber() {
    final start = offset;
    if (_take('-') && offset >= source.length) {
      throw ItfDecodeException('invalid JSON: incomplete number at $start');
    }
    if (_take('0')) {
      if (offset < source.length && _isDigit(source[offset])) {
        throw ItfDecodeException(
          'invalid JSON: leading zero in number at $offset',
        );
      }
    } else {
      if (offset >= source.length || !_isDigit(source[offset])) {
        throw ItfDecodeException('invalid JSON: invalid number at $offset');
      }
      while (offset < source.length && _isDigit(source[offset])) {
        offset++;
      }
    }
    if (_take('.')) {
      if (offset >= source.length || !_isDigit(source[offset])) {
        throw ItfDecodeException('invalid JSON: invalid fraction at $offset');
      }
      while (offset < source.length && _isDigit(source[offset])) {
        offset++;
      }
    }
    if (offset < source.length &&
        (source[offset] == 'e' || source[offset] == 'E')) {
      offset++;
      if (offset < source.length &&
          (source[offset] == '+' || source[offset] == '-')) {
        offset++;
      }
      if (offset >= source.length || !_isDigit(source[offset])) {
        throw ItfDecodeException('invalid JSON: invalid exponent at $offset');
      }
      while (offset < source.length && _isDigit(source[offset])) {
        offset++;
      }
    }
  }

  void _skipSpace() {
    while (offset < source.length) {
      final ch = source[offset];
      if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
        offset++;
      } else {
        break;
      }
    }
  }

  bool _take(String char) {
    if (offset < source.length && source[offset] == char) {
      offset++;
      return true;
    }
    return false;
  }

  bool _isDigit(String char) =>
      char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39;
}

/// Decodes an ITF trace from an already decoded JSON structure.
///
/// Throws [ItfDecodeException] on malformed ITF or unsupported value
/// encodings.
ItfTrace decodeItfTrace(Object? json) {
  if (json is! Map) {
    throw const ItfDecodeException('an ITF trace must be a JSON object');
  }
  const allowedTopLevelKeys = {'#meta', 'vars', 'states'};
  for (final key in json.keys) {
    if (key is! String || !allowedTopLevelKeys.contains(key)) {
      throw ItfDecodeException(
        'unexpected top-level ITF key ${_metaPreview(key)}: '
        'expected only "#meta", "vars", and "states"',
      );
    }
  }
  final metaRaw = json['#meta'];
  if (metaRaw is! Map) {
    throw const ItfDecodeException('an ITF trace requires a "#meta" object');
  }
  final meta = _stringKeyedMap(metaRaw, '"#meta"');
  if (meta.containsKey('seed') && meta['seed'] is! String) {
    throw ItfDecodeException(
      'malformed "#meta".seed: expected a string, got ${_metaPreview(meta['seed'])}',
    );
  }
  final format = meta['format'];
  if (format is! String || format != 'ITF') {
    throw ItfDecodeException(
      'unsupported trace format: expected "#meta".format == "ITF", '
      'got ${_metaPreview(format)}',
    );
  }

  final varsRaw = json['vars'];
  if (varsRaw is! List) {
    throw const ItfDecodeException('an ITF trace requires a "vars" array');
  }
  const knownMbtVars = {'mbt::actionTaken', 'mbt::nondetPicks'};
  final vars = <String>[];
  for (final rawVar in varsRaw) {
    if (rawVar is! String || rawVar.isEmpty) {
      throw ItfDecodeException(
        'malformed "vars" entry: expected non-empty strings, '
        'got ${_metaPreview(rawVar)}',
      );
    }
    // Quint 0.35.1 (Rust backend) duplicates the MBT metadata names in
    // `vars`; they are metadata, not state variables.
    if (rawVar.startsWith('mbt::')) {
      if (!knownMbtVars.contains(rawVar)) {
        throw ItfDecodeException(
          'unknown MBT metadata entry "$rawVar" in "vars"',
        );
      }
      continue;
    }
    if (rawVar.startsWith('#')) {
      throw ItfDecodeException('unexpected "vars" entry: "$rawVar"');
    }
    if (!vars.contains(rawVar)) {
      vars.add(rawVar);
    }
  }

  final statesRaw = json['states'];
  if (statesRaw is! List) {
    throw const ItfDecodeException('an ITF trace requires a "states" array');
  }
  if (statesRaw.isEmpty) {
    throw const ItfDecodeException(
      'an ITF trace must contain at least one state',
    );
  }

  final varSet = vars.toSet();
  final states = <ItfState>[];
  for (var i = 0; i < statesRaw.length; i++) {
    states.add(_decodeState(i, statesRaw[i], varSet));
  }
  if (states.first.actionTaken != 'init') {
    throw ItfDecodeException(
      'states[0] must record "mbt::actionTaken": "init", '
      'got "${states.first.actionTaken}"',
    );
  }
  return ItfTrace(meta: meta, vars: vars, states: states);
}

Map<String, Object?> _stringKeyedMap(Object? raw, String context) {
  if (raw is! Map) {
    throw ItfDecodeException('$context must be a JSON object');
  }
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is! String) {
      throw ItfDecodeException(
        '$context has a non-string key: ${_metaPreview(key)}',
      );
    }
    result[key] = entry.value;
  }
  return result;
}

ItfState _decodeState(int index, Object? raw, Set<String> varSet) {
  if (raw is! Map) {
    throw ItfDecodeException('states[$index] must be a JSON object');
  }

  Map<String, Object?> stateMeta = const {};
  if (raw.containsKey('#meta')) {
    stateMeta = _stringKeyedMap(raw['#meta'], 'states[$index]."#meta"');
    if (stateMeta.containsKey('index')) {
      final metaIndex = stateMeta['index'];
      if (metaIndex is! int || metaIndex != index) {
        throw ItfDecodeException(
          'states[$index]."#meta".index does not match the state position '
          '(got ${_metaPreview(metaIndex)})',
        );
      }
    }
  }

  final body = _stringKeyedMap(raw, 'states[$index]');
  body.remove('#meta');

  final actionTaken = body.remove('mbt::actionTaken');
  if (actionTaken is! String || actionTaken.isEmpty) {
    throw ItfDecodeException(
      'states[$index] must carry a non-empty string "mbt::actionTaken" '
      '(got ${_metaPreview(actionTaken)})',
    );
  }

  final picksRaw = body.remove('mbt::nondetPicks');
  if (picksRaw is! Map) {
    throw ItfDecodeException(
      'states[$index] must carry an "mbt::nondetPicks" object '
      '(got ${_metaPreview(picksRaw)})',
    );
  }
  final nondetPicks = <String, ItfOption>{};
  for (final entry in picksRaw.entries) {
    final key = entry.key;
    if (key is! String || key.isEmpty) {
      throw ItfDecodeException(
        'states[$index]."mbt::nondetPicks" has a non-string or empty key',
      );
    }
    nondetPicks[key] = _decodePick(index, key, entry.value);
  }

  for (final key in body.keys) {
    if (key.startsWith('mbt::')) {
      throw ItfDecodeException(
        'unknown MBT metadata key "$key" in states[$index]',
      );
    }
  }

  final fields = <String, ItfValue>{};
  for (final entry in body.entries) {
    if (entry.key.startsWith('#')) {
      throw ItfDecodeException(
        'unexpected #-prefixed key "${entry.key}" in states[$index]',
      );
    }
    fields[entry.key] = ItfValue.fromJson(entry.value);
  }

  // Every declared variable must appear exactly once per state.
  final missing = varSet.difference(fields.keys.toSet()).toList()..sort();
  if (missing.isNotEmpty) {
    throw ItfDecodeException(
      'states[$index] is missing state fields: ${missing.join(', ')}',
    );
  }
  final extra = fields.keys.toSet().difference(varSet).toList()..sort();
  if (extra.isNotEmpty) {
    throw ItfDecodeException(
      'states[$index] has unexpected extra state fields: '
      '${extra.join(', ')}',
    );
  }

  return ItfState(
    index: index,
    actionTaken: actionTaken,
    nondetPicks: nondetPicks,
    fields: fields,
    meta: stateMeta,
  );
}

ItfOption _decodePick(int stateIndex, String key, Object? raw) {
  if (raw is! Map ||
      !raw.containsKey('tag') ||
      !raw.containsKey('value') ||
      raw.length != 2) {
    throw ItfDecodeException(
      'states[$stateIndex]."mbt::nondetPicks"."$key" must be exactly '
      '{"tag": ..., "value": ...}, got ${_metaPreview(raw)}',
    );
  }
  final tag = raw['tag'];
  if (tag == 'Some') {
    return ItfSome(decodeItfValue(raw['value'], pickPayload: true));
  }
  if (tag == 'None') {
    final payload = ItfValue.fromJson(raw['value']);
    if (payload is! ItfUnit) {
      throw ItfDecodeException(
        'states[$stateIndex]."mbt::nondetPicks"."$key": "None" must carry the '
        'unit payload {"#tup": []}, got ${_metaPreview(raw['value'])}',
      );
    }
    return const ItfNone();
  }
  throw ItfDecodeException(
    'states[$stateIndex]."mbt::nondetPicks"."$key": unknown tag '
    '${_metaPreview(tag)}, expected "Some" or "None"',
  );
}

String _metaPreview(Object? value) {
  try {
    final encoded = jsonEncode(value);
    return encoded.length <= 60 ? encoded : '${encoded.substring(0, 60)}...';
  } on JsonUnsupportedObjectError {
    return value.runtimeType.toString();
  }
}
