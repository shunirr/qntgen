import '../ir/ir_validation_exception.dart';
import '../ir/ir_loader.dart';

class IdentifierCollisionException implements Exception {
  const IdentifierCollisionException({
    required this.scope,
    required this.identifier,
    required this.firstOriginal,
    required this.secondOriginal,
  });

  final String scope;
  final String identifier;
  final String firstOriginal;
  final String secondOriginal;

  @override
  String toString() =>
      'IdentifierCollisionException($scope): "$firstOriginal" and "$secondOriginal" both become "$identifier".';
}

class IdentifierSanitizer {
  const IdentifierSanitizer();

  static const _keywords = <String>{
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
    'yield',
    'async',
    'await',
    'deferred',
    'dynamic',
    'export',
    'extension',
    'external',
    'factory',
    'abstract',
    'as',
    'covariant',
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
    'augment',
    'macro',
  };

  static const _memberNames = <String>{
    ..._keywords,
    'hashCode',
    'runtimeType',
    'toString',
    'noSuchMethod',
    'identical',
    'int',
    'bool',
    'double',
    'num',
    '==',
    'copyWith',
  };

  String className(String source) {
    final words = _words(source);
    var result = words.map(_capitalize).join();
    if (result.isEmpty) result = 'QuintValue';
    if (_startsWithDigit(result)) result = 'Quint$result';
    if (_keywords.contains(result) ||
        const {
          'State',
          'Event',
          'Transition',
          'Applied',
          'Rejected',
          'Machine',
          'BigInt',
          'String',
          'Object',
          'Record',
          'Variant',
          'QuintUnit',
          'List',
          'Map',
          'Set',
          'Future',
          'Stream',
          'Type',
          'Symbol',
          'Never',
          'Iterable',
          'Function',
          'Null',
          'DateTime',
          'Duration',
          'Uri',
          'Error',
          'Exception',
          'StackTrace',
          'RegExp',
          'Pattern',
        }.contains(result)) {
      result = '${result}Value';
    }
    return result;
  }

  String memberName(String source) {
    final words = _words(source);
    var result = words.isEmpty
        ? 'quintValue'
        : words.first.toLowerCase() + words.skip(1).map(_capitalize).join();
    if (_startsWithDigit(result)) result = 'quint$result';
    if (_memberNames.contains(result) ||
        const {
          'State',
          'Event',
          'Transition',
          'Applied',
          'Rejected',
          'Machine',
          'BigInt',
          'String',
          'Object',
          'Record',
          'Variant',
          'QuintUnit',
          'List',
          'Map',
          'Set',
          'Future',
          'Stream',
          'Type',
          'Symbol',
          'Never',
          'Iterable',
          'Function',
          'Null',
          'DateTime',
          'Duration',
          'Uri',
          'Error',
          'Exception',
          'StackTrace',
          'RegExp',
          'Pattern',
        }.contains(result)) {
      result = '${result}Value';
    }
    return result;
  }

  String snakeName(String source) {
    final words = _words(source).map((word) => word.toLowerCase()).toList();
    return words.isEmpty ? 'quint_module' : words.join('_');
  }

  List<String> _words(String source) {
    final spaced = source
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (match) => '${match[1]} ${match[2]}',
        )
        .replaceAllMapped(
          RegExp(r'([A-Z])([A-Z][a-z])'),
          (match) => '${match[1]} ${match[2]}',
        );
    return RegExp(
      r'[A-Za-z0-9]+',
    ).allMatches(spaced).map((match) => match.group(0)!).toList();
  }

  String _capitalize(String source) => source.isEmpty
      ? source
      : '${source[0].toUpperCase()}${source.substring(1).toLowerCase()}';

  bool _startsWithDigit(String source) =>
      source.isNotEmpty && RegExp(r'^[0-9]').hasMatch(source);
}

class DartNames {
  DartNames(IrObject ir) : _ir = ir {
    final sanitizer = const IdentifierSanitizer();
    module = sanitizer.className(_text(ir['module']));
    moduleSnake = sanitizer.snakeName(_text(ir['module']));
    state = '${module}State';
    event = '${module}Event';
    transition = '${module}Transition';
    machine = '${module}Machine';
    _reserveFrameworkNames();

    for (final type in _objects(ir['types'])) {
      final id = _text(type['id']);
      typeClasses[id] = _claim(
        sanitizer.className(_text(type['name'])),
        'top-level',
        _text(type['name']),
      );
    }
    for (final type in _objects(ir['types'])) {
      if (type['kind'] == 'variant') {
        final typeId = _text(type['id']);
        final cases = _objects(type['cases']);
        final caseNames = <String, String>{};
        for (final variantCase in cases) {
          final tag = _text(variantCase['tag']);
          caseNames[tag] = _claim(sanitizer.className(tag), 'top-level', tag);
        }
        variantCaseClasses[typeId] = caseNames;
      }
    }
    for (final definition in _objects(ir['definitions'])) {
      final id = _text(definition['id']);
      final candidate = sanitizer.memberName(_text(definition['name']));
      definitionNames[id] = _claim(
        candidate == 'state' || candidate == 'event'
            ? '${candidate}Value'
            : candidate,
        'top-level',
        _text(definition['name']),
      );
    }
    stateFields.addAll(
      _claimMembers(
        _objects(ir['state']),
        'state fields',
        (item) => _text(item['id']),
        (item) => _text(item['name']),
      ),
    );
    for (final type in _objects(ir['types'])) {
      if (type['kind'] == 'record') {
        recordFields[_text(type['id'])] = _claimMembers(
          _objects(type['fields']),
          'record ${type['name']} fields',
          (item) => _text(item['name']),
          (item) => _text(item['name']),
        );
      }
    }
    for (final action in _objects(ir['actions'])) {
      actionClasses[_text(action['id'])] = _claim(
        sanitizer.className(_text(action['name'])),
        'top-level',
        _text(action['name']),
      );
      actionParameters[_text(action['id'])] = _claimMembers(
        _objects(action['parameters']),
        'action ${action['name']} parameters',
        (item) => _text(item['id']),
        (item) => _text(item['name']),
      );
    }
    final outerNames = <String>{..._topLevel.keys, ...definitionNames.values};
    for (final definition in _objects(ir['definitions'])) {
      definitionParameters[_text(definition['id'])] = _claimMembers(
        _objects(definition['parameters'] ?? const []),
        'definition ${definition['name']} parameters',
        (item) => _text(item['id']),
        (item) => _text(item['name']),
        avoidShadowing: outerNames,
      );
    }
  }

  IrObject get ir => _ir;
  final IrObject _ir;
  final Map<String, String> _topLevel = <String, String>{};
  late final String module;
  late final String moduleSnake;
  late final String state;
  late final String event;
  late final String transition;
  late final String machine;
  final typeClasses = <String, String>{};
  final variantCaseClasses = <String, Map<String, String>>{};
  final definitionNames = <String, String>{};
  final stateFields = <String, String>{};
  final recordFields = <String, Map<String, String>>{};
  final actionClasses = <String, String>{};
  final actionParameters = <String, Map<String, String>>{};
  final definitionParameters = <String, Map<String, String>>{};

  String type(IrObject rawType) {
    switch (rawType['kind']) {
      case 'int':
        return 'BigInt';
      case 'bool':
        return 'bool';
      case 'str':
        return 'String';
      case 'unit':
        return 'QuintUnit';
      case 'typeRef':
        return typeClasses[_text(rawType['id'])]!;
      default:
        throw IrValidationException(
          'unknown_type_kind',
          r'$.type',
          'Unknown type kind ${rawType['kind']}.',
        );
    }
  }

  String actionClass(String id) => actionClasses[id]!;
  String stateField(String id) => stateFields[id]!;
  String recordField(String typeId, String sourceName) =>
      recordFields[typeId]![sourceName]!;
  String variantCase(String typeId, String tag) =>
      variantCaseClasses[typeId]![tag]!;
  String definition(String id) => definitionNames[id]!;
  String actionParameter(String actionId, String parameterId) =>
      actionParameters[actionId]![parameterId]!;
  String definitionParameter(String definitionId, String parameterId) =>
      definitionParameters[definitionId]![parameterId]!;

  void _reserveFrameworkNames() {
    for (final name in <String>{
      state,
      event,
      transition,
      machine,
      'Applied',
      'Rejected',
      'qnt_mbt',
      '_qntgenDiv',
      '_qntgenMod',
      '_qntgenPow',
    }) {
      _topLevel[name] = '<generated:$name>';
    }
    _topLevel['QuintUnit'] = '<generated:QuintUnit>';
  }

  Map<String, String> _claimMembers(
    List<IrObject> items,
    String scope,
    String Function(IrObject) key,
    String Function(IrObject) sourceName, {
    Set<String> avoidShadowing = const <String>{},
  }) {
    final result = <String, String>{};
    final used = <String, String>{
      'hashCode': '<generated>',
      'runtimeType': '<generated>',
      'toString': '<generated>',
      'noSuchMethod': '<generated>',
    };
    for (final item in items) {
      final id = key(item);
      final source = sourceName(item);
      final base = const IdentifierSanitizer().memberName(source);
      final existing = used[base];
      if (existing != null) {
        throw IdentifierCollisionException(
          scope: scope,
          identifier: base,
          firstOriginal: existing,
          secondOriginal: source,
        );
      }
      var name = base;
      var suffix = 1;
      while (avoidShadowing.contains(name) || used.containsKey(name)) {
        name = '$base\$$suffix';
        suffix++;
      }
      used[base] = source;
      used[name] = source;
      result[id] = name;
    }
    return result;
  }

  String _claim(String candidate, String scope, String original) {
    final existing = _topLevel[candidate];
    if (existing != null) {
      throw IdentifierCollisionException(
        scope: scope,
        identifier: candidate,
        firstOriginal: existing,
        secondOriginal: original,
      );
    }
    _topLevel[candidate] = original;
    return candidate;
  }
}

String _text(Object? value) => value is String ? value : '';

List<IrObject> _objects(Object? value) => value is List<Object?>
    ? value.whereType<Map<String, Object?>>().toList()
    : <IrObject>[];
