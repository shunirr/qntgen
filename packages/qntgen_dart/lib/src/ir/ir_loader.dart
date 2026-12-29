import 'dart:convert';
import 'dart:io';

import 'ir_validation_exception.dart';

typedef IrObject = Map<String, Object?>;

class IrLoader {
  const IrLoader();

  IrObject loadFile(String path) {
    try {
      return loadString(File(path).readAsStringSync());
    } on IrValidationException {
      rethrow;
    } on FileSystemException catch (error) {
      throw IrValidationException('io_error', path, error.message);
    }
  }

  IrObject loadString(String source) {
    Object? decoded;
    try {
      decoded = _StrictJsonParser(source).parse();
    } on _JsonIssue catch (issue) {
      throw IrValidationException(
        'invalid_json',
        issue.path,
        '${issue.message} at byte ${issue.offset}',
      );
    } on FormatException catch (error) {
      throw IrValidationException('invalid_json', r'$', error.message);
    }
    final root = _object(decoded, r'$');
    _validateDocument(root);
    return root;
  }
}

class _JsonIssue implements Exception {
  const _JsonIssue(this.message, this.offset, [this.path = r'$']);

  final String message;
  final int offset;
  final String path;
}

class _StrictJsonParser {
  _StrictJsonParser(this.source);

  final String source;
  int offset = 0;

  Object? parse() {
    _space();
    final value = _value(r'$');
    _space();
    if (offset != source.length) {
      throw _JsonIssue('Unexpected trailing input', offset);
    }
    return value;
  }

  Object? _value(String path) {
    _space();
    if (offset >= source.length)
      throw _JsonIssue('Expected a value', offset, path);
    final char = source[offset];
    if (char == '{') return _objectValue(path);
    if (char == '[') return _arrayValue(path);
    if (char == '"') return _string();
    if (source.startsWith('true', offset)) {
      offset += 4;
      return true;
    }
    if (source.startsWith('false', offset)) {
      offset += 5;
      return false;
    }
    if (source.startsWith('null', offset)) {
      offset += 4;
      return null;
    }
    if (char == '-' || _digit(char)) return _number();
    throw _JsonIssue('Unexpected character $char', offset, path);
  }

  IrObject _objectValue(String path) {
    offset++;
    _space();
    final result = <String, Object?>{};
    if (_take('}')) return result;
    while (true) {
      _space();
      if (offset >= source.length || source[offset] != '"') {
        throw _JsonIssue('Expected an object key', offset, path);
      }
      final keyOffset = offset;
      final key = _string();
      if (result.containsKey(key)) {
        throw _JsonIssue(
          'Duplicate object key "$key"',
          keyOffset,
          '$path.$key',
        );
      }
      _space();
      if (!_take(':'))
        throw _JsonIssue('Expected colon after object key', offset, path);
      result[key] = _value('$path.$key');
      _space();
      if (_take('}')) return result;
      if (!_take(','))
        throw _JsonIssue('Expected comma between object fields', offset, path);
    }
  }

  List<Object?> _arrayValue(String path) {
    offset++;
    _space();
    final result = <Object?>[];
    if (_take(']')) return result;
    while (true) {
      result.add(_value('$path[${result.length}]'));
      _space();
      if (_take(']')) return result;
      if (!_take(','))
        throw _JsonIssue('Expected comma between array values', offset, path);
    }
  }

  String _string() {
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
          throw _JsonIssue(error.message, start);
        }
      } else if (unit < 0x20) {
        throw _JsonIssue('Unescaped control character in string', offset);
      }
      offset++;
    }
    throw _JsonIssue('Unterminated string', start);
  }

  Object _number() {
    final start = offset;
    if (_take('-') && offset >= source.length) {
      throw _JsonIssue('Incomplete number', start);
    }
    if (_take('0')) {
      if (offset < source.length && _digit(source[offset])) {
        throw _JsonIssue('Leading zero in number', offset);
      }
    } else {
      if (offset >= source.length || !_digit(source[offset])) {
        throw _JsonIssue('Invalid number', offset);
      }
      while (offset < source.length && _digit(source[offset])) {
        offset++;
      }
    }
    var integerOnly = true;
    if (_take('.')) {
      integerOnly = false;
      if (offset >= source.length || !_digit(source[offset])) {
        throw _JsonIssue('Invalid fraction', offset);
      }
      while (offset < source.length && _digit(source[offset])) {
        offset++;
      }
    }
    if (offset < source.length &&
        (source[offset] == 'e' || source[offset] == 'E')) {
      integerOnly = false;
      offset++;
      if (offset < source.length &&
          (source[offset] == '+' || source[offset] == '-'))
        offset++;
      if (offset >= source.length || !_digit(source[offset])) {
        throw _JsonIssue('Invalid exponent', offset);
      }
      while (offset < source.length && _digit(source[offset])) {
        offset++;
      }
    }
    final text = source.substring(start, offset);
    if (integerOnly) {
      final value = BigInt.parse(text);
      if (value >= BigInt.from(-9007199254740991) &&
          value <= BigInt.from(9007199254740991)) {
        return value.toInt();
      }
      return value;
    }
    return double.parse(text);
  }

  void _space() {
    while (offset < source.length) {
      final char = source[offset];
      if (char == ' ' || char == '\n' || char == '\r' || char == '\t') {
        offset++;
      } else {
        return;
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

  bool _digit(String char) =>
      char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39;
}

void _validateDocument(IrObject root) {
  _shape(
    root,
    r'$',
    const {
      'irVersion',
      'module',
      'source',
      'types',
      'definitions',
      'state',
      'initial',
      'actions',
    },
    const {
      'irVersion',
      'module',
      'source',
      'types',
      'definitions',
      'state',
      'initial',
      'actions',
    },
  );
  if (_string(root['irVersion'], r'$.irVersion') != '0.2') {
    _fail(
      'unsupported_ir_version',
      r'$.irVersion',
      'Expected exact IR version "0.2".',
    );
  }
  _nonEmpty(root['module'], r'$.module');
  final source = _object(root['source'], r'$.source');
  _shape(
    source,
    r'$.source',
    const {'quintVersion', 'generatorVersion', 'fingerprint', 'mainFile'},
    const {'quintVersion', 'generatorVersion', 'fingerprint', 'mainFile'},
  );
  _nonEmpty(source['quintVersion'], r'$.source.quintVersion');
  _nonEmpty(source['generatorVersion'], r'$.source.generatorVersion');
  final fingerprint = _string(source['fingerprint'], r'$.source.fingerprint');
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fingerprint)) {
    _fail(
      'invalid_fingerprint',
      r'$.source.fingerprint',
      'Expected 64 lowercase hexadecimal characters.',
    );
  }
  final mainFile = _string(source['mainFile'], r'$.source.mainFile');
  if (mainFile.isEmpty ||
      mainFile.startsWith('/') ||
      mainFile.contains('\\') ||
      RegExp(r'^[A-Za-z]:').hasMatch(mainFile) ||
      mainFile
          .split('/')
          .any((part) => RegExp(r'[:\x00-\x1f]').hasMatch(part)) ||
      mainFile
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..')) {
    _fail(
      'invalid_main_file',
      r'$.source.mainFile',
      'Expected a normalized project-relative path.',
    );
  }

  final types = _list(root['types'], r'$.types');
  final definitions = _list(root['definitions'], r'$.definitions');
  final state = _list(root['state'], r'$.state');
  final initial = _list(root['initial'], r'$.initial');
  final actions = _list(root['actions'], r'$.actions');
  final typeById = <String, IrObject>{};
  final defById = <String, IrObject>{};
  final stateById = <String, IrObject>{};
  final actionById = <String, IrObject>{};

  for (var i = 0; i < types.length; i++) {
    final path = r'$.types[' + '$i]';
    final type = _object(types[i], path);
    final kind = _string(type['kind'], '$path.kind');
    if (kind == 'record') {
      _shape(
        type,
        path,
        const {'kind', 'id', 'name', 'fields'},
        const {'kind', 'id', 'name', 'fields'},
      );
      final fields = _list(type['fields'], '$path.fields');
      final names = <String>{};
      for (var j = 0; j < fields.length; j++) {
        final fieldPath = '$path.fields[$j]';
        final field = _object(fields[j], fieldPath);
        _shape(
          field,
          fieldPath,
          const {'name', 'type'},
          const {'name', 'type'},
        );
        final name = _nonEmpty(field['name'], '$fieldPath.name');
        if (!names.add(name))
          _fail(
            'duplicate_record_field',
            '$fieldPath.name',
            'Duplicate record field "$name".',
          );
      }
    } else if (kind == 'variant') {
      _shape(
        type,
        path,
        const {'kind', 'id', 'name', 'cases'},
        const {'kind', 'id', 'name', 'cases'},
      );
      final cases = _list(type['cases'], '$path.cases');
      if (cases.isEmpty)
        _fail(
          'empty_variant',
          '$path.cases',
          'A variant must have at least one case.',
        );
      final tags = <String>{};
      for (var j = 0; j < cases.length; j++) {
        final casePath = '$path.cases[$j]';
        final variantCase = _object(cases[j], casePath);
        _shape(
          variantCase,
          casePath,
          const {'tag', 'payload'},
          const {'tag', 'payload'},
        );
        final tag = _nonEmpty(variantCase['tag'], '$casePath.tag');
        if (!tags.add(tag))
          _fail(
            'duplicate_variant_tag',
            '$casePath.tag',
            'Duplicate variant tag "$tag".',
          );
        _checkType(variantCase['payload'], '$casePath.payload');
      }
    } else {
      _fail(
        'unknown_type_kind',
        '$path.kind',
        'Unknown named type kind "$kind".',
      );
    }
    _nonEmpty(type['id'], '$path.id');
    _nonEmpty(type['name'], '$path.name');
    _uniqueAdd(typeById, type, '$path.id', 'type');
  }

  for (var i = 0; i < definitions.length; i++) {
    final path = r'$.definitions[' + '$i]';
    final definition = _object(definitions[i], path);
    final kind = _string(definition['kind'], '$path.kind');
    if (kind == 'val') {
      _shape(
        definition,
        path,
        const {'kind', 'id', 'name', 'type', 'value'},
        const {'kind', 'id', 'name', 'type', 'value'},
      );
      _checkType(definition['type'], '$path.type');
    } else if (kind == 'def') {
      _shape(
        definition,
        path,
        const {'kind', 'id', 'name', 'parameters', 'returnType', 'body'},
        const {'kind', 'id', 'name', 'parameters', 'returnType', 'body'},
      );
      _parameters(definition['parameters'], '$path.parameters');
      _checkType(definition['returnType'], '$path.returnType');
    } else {
      _fail(
        'unknown_definition_kind',
        '$path.kind',
        'Unknown definition kind "$kind".',
      );
    }
    _nonEmpty(definition['id'], '$path.id');
    _nonEmpty(definition['name'], '$path.name');
    _uniqueAdd(defById, definition, '$path.id', 'definition');
  }

  for (var i = 0; i < state.length; i++) {
    final path = r'$.state[' + '$i]';
    final field = _object(state[i], path);
    _shape(
      field,
      path,
      const {'id', 'name', 'type', 'traceKey'},
      const {'id', 'name', 'type', 'traceKey'},
    );
    _nonEmpty(field['id'], '$path.id');
    _nonEmpty(field['name'], '$path.name');
    _checkType(field['type'], '$path.type');
    final traceKey = _nonEmpty(field['traceKey'], '$path.traceKey');
    if (traceKey == '#meta' || traceKey.startsWith('mbt::')) {
      _fail(
        'reserved_trace_key',
        '$path.traceKey',
        'Trace key "$traceKey" is reserved by ITF metadata.',
      );
    }
    if (state.any((other) => identical(other, field))) {
      // This branch is unreachable; duplicate IDs and trace keys are checked below.
    }
    _uniqueAdd(stateById, field, '$path.id', 'state field');
  }
  final traceKeys = <String>{};
  for (var i = 0; i < state.length; i++) {
    final field = _object(state[i], r'$.state[' + '$i]');
    final key = _string(field['traceKey'], r'$.state[' + '$i].traceKey');
    if (!traceKeys.add(key))
      _fail(
        'duplicate_trace_key',
        r'$.state[' + '$i].traceKey',
        'Duplicate trace key "$key".',
      );
  }

  for (var i = 0; i < actions.length; i++) {
    final path = r'$.actions[' + '$i]';
    final action = _object(actions[i], path);
    _shape(
      action,
      path,
      const {'id', 'name', 'parameters', 'guard', 'updates', 'trace'},
      const {'id', 'name', 'parameters', 'guard', 'updates', 'trace'},
    );
    _nonEmpty(action['id'], '$path.id');
    _nonEmpty(action['name'], '$path.name');
    _parameters(action['parameters'], '$path.parameters');
    final trace = _object(action['trace'], '$path.trace');
    _shape(
      trace,
      '$path.trace',
      const {'actionName', 'inputs'},
      const {'actionName', 'inputs'},
    );
    _nonEmpty(trace['actionName'], '$path.trace.actionName');
    _list(trace['inputs'], '$path.trace.inputs');
    _list(action['updates'], '$path.updates');
    _uniqueAdd(actionById, action, '$path.id', 'action');
  }
  final traceActions = <String>{};
  for (var i = 0; i < actions.length; i++) {
    final action = _object(actions[i], r'$.actions[' + '$i]');
    final trace = _object(action['trace'], r'$.actions[' + '$i].trace');
    final name = _string(
      trace['actionName'],
      r'$.actions[' + '$i].trace.actionName',
    );
    if (!traceActions.add(name))
      _fail(
        'duplicate_trace_action',
        r'$.actions[' + '$i].trace.actionName',
        'Duplicate trace action name "$name".',
      );
  }

  final context = _ValidationContext(typeById, defById, stateById);
  for (final type in typeById.values) {
    final typeKind = type['kind'];
    if (typeKind == 'record') {
      for (final raw in _list(type['fields'], 'record.fields')) {
        final field = _object(raw, 'record.field');
        context.checkType(field['type'], 'record.field.type');
      }
    } else {
      for (final raw in _list(type['cases'], 'variant.cases')) {
        final variantCase = _object(raw, 'variant.case');
        context.checkType(variantCase['payload'], 'variant.case.payload');
      }
    }
  }

  final dependencies = <String, Set<String>>{};
  for (final definition in defById.values) {
    final id = _string(definition['id'], 'definition.id');
    final kind = definition['kind'];
    final params = kind == 'def'
        ? _parameterTypes(
            definition['parameters'],
            context,
            'definition.parameters',
          )
        : <String, IrObject>{};
    final locals = <String, IrObject>{};
    final expression = kind == 'val' ? definition['value'] : definition['body'];
    final expected = kind == 'val'
        ? definition['type']
        : definition['returnType'];
    dependencies[id] = <String>{};
    final actual = context.checkExpression(
      expression,
      '$id.body',
      stateAllowed: false,
      params: params,
      locals: locals,
      dependencies: dependencies[id]!,
    );
    context.expectType(actual, expected, '$id.body');
  }
  for (var i = 0; i < state.length; i++) {
    final field = _object(state[i], 'state');
    context.checkType(field['type'], 'state.type');
  }
  _checkAssignments(
    initial,
    stateById,
    context,
    r'$.initial',
    emptyParams: true,
  );
  for (var i = 0; i < actions.length; i++) {
    final path = r'$.actions[' + '$i]';
    final action = _object(actions[i], path);
    final params = _parameterTypes(
      action['parameters'],
      context,
      '$path.parameters',
    );
    final guardType = context.checkExpression(
      action['guard'],
      '$path.guard',
      stateAllowed: true,
      params: params,
      locals: <String, IrObject>{},
      dependencies: <String>{},
    );
    context.expectType(guardType, const {'kind': 'bool'}, '$path.guard');
    final updates = _list(action['updates'], '$path.updates');
    _checkAssignments(
      updates,
      stateById,
      context,
      '$path.updates',
      params: params,
      stateAllowed: true,
    );
    _checkTrace(action, path);
  }
  _checkAcyclic(dependencies);
}

class _ValidationContext {
  _ValidationContext(this.types, this.definitions, this.state);

  final Map<String, IrObject> types;
  final Map<String, IrObject> definitions;
  final Map<String, IrObject> state;

  void checkType(Object? raw, String path) {
    final type = _object(raw, path);
    final kind = _string(type['kind'], '$path.kind');
    if (const {'int', 'bool', 'str', 'unit'}.contains(kind)) {
      _shape(type, path, const {'kind'}, const {'kind'});
    } else if (kind == 'typeRef') {
      _shape(type, path, const {'kind', 'id'}, const {'kind', 'id'});
      final id = _nonEmpty(type['id'], '$path.id');
      if (!types.containsKey(id))
        _fail('unknown_type_reference', '$path.id', 'Unknown type ID "$id".');
    } else {
      _fail('unknown_type_kind', '$path.kind', 'Unknown type kind "$kind".');
    }
  }

  IrObject checkExpression(
    Object? raw,
    String path, {
    required bool stateAllowed,
    required Map<String, IrObject> params,
    required Map<String, IrObject> locals,
    required Set<String> dependencies,
  }) {
    final expression = _object(raw, path);
    final kind = _string(expression['kind'], '$path.kind');
    final common = <String>{'kind', 'type'};
    final expectedKeys = <String>{...common};
    switch (kind) {
      case 'integer':
        expectedKeys.add('value');
      case 'boolean':
        expectedKeys.add('value');
      case 'string':
        expectedKeys.add('value');
      case 'unit':
        break;
      case 'stateRef':
      case 'paramRef':
      case 'localRef':
      case 'defRef':
        expectedKeys.add('id');
      case 'unary':
        expectedKeys.addAll({'op', 'operand'});
      case 'binary':
        expectedKeys.addAll({'op', 'left', 'right'});
      case 'if':
        expectedKeys.addAll({'condition', 'then', 'else'});
      case 'let':
        expectedKeys.addAll({'id', 'value', 'body'});
      case 'call':
        expectedKeys.addAll({'definitionId', 'arguments'});
      case 'record':
        expectedKeys.add('fields');
      case 'field':
        expectedKeys.addAll({'record', 'name'});
      case 'variant':
        expectedKeys.addAll({'tag', 'payload'});
      case 'matchVariant':
        expectedKeys.addAll({'scrutinee', 'cases'});
      default:
        _fail(
          'unknown_expression_kind',
          '$path.kind',
          'Unknown expression kind "$kind".',
        );
    }
    _shape(expression, path, expectedKeys, expectedKeys);
    final annotated = _object(expression['type'], '$path.type');
    checkType(annotated, '$path.type');
    final annotatedKind = annotated['kind'];
    switch (kind) {
      case 'integer':
        final value = _string(expression['value'], '$path.value');
        if (!RegExp(r'^-?(0|[1-9][0-9]*)$').hasMatch(value) || value == '-0') {
          _fail(
            'invalid_integer',
            '$path.value',
            'Expected a normalized decimal integer string.',
          );
        }
        expectType(annotated, const {'kind': 'int'}, '$path.type');
      case 'boolean':
        _boolean(expression['value'], '$path.value');
        expectType(annotated, const {'kind': 'bool'}, '$path.type');
      case 'string':
        _string(expression['value'], '$path.value');
        expectType(annotated, const {'kind': 'str'}, '$path.type');
      case 'unit':
        expectType(annotated, const {'kind': 'unit'}, '$path.type');
      case 'stateRef':
        if (!stateAllowed)
          _fail(
            'state_out_of_scope',
            path,
            'State references are not allowed in this expression.',
          );
        final id = _nonEmpty(expression['id'], '$path.id');
        final field = state[id];
        if (field == null)
          _fail(
            'unknown_state_reference',
            '$path.id',
            'Unknown state field ID "$id".',
          );
        expectType(
          annotated,
          _object(field['type'], '$path.state.type'),
          '$path.type',
        );
      case 'paramRef':
        final id = _nonEmpty(expression['id'], '$path.id');
        final parameter = params[id];
        if (parameter == null)
          _fail(
            'unknown_parameter_reference',
            '$path.id',
            'Parameter ID "$id" is not in scope.',
          );
        expectType(annotated, parameter, '$path.type');
      case 'localRef':
        final id = _nonEmpty(expression['id'], '$path.id');
        final local = locals[id];
        if (local == null)
          _fail(
            'unknown_local_reference',
            '$path.id',
            'Local ID "$id" is not in scope.',
          );
        expectType(annotated, local, '$path.type');
      case 'defRef':
        final id = _nonEmpty(expression['id'], '$path.id');
        final definition = definitions[id];
        if (definition == null || definition['kind'] != 'val') {
          _fail(
            'invalid_definition_reference',
            '$path.id',
            'defRef must refer to a val definition.',
          );
        }
        dependencies.add(id);
        expectType(
          annotated,
          _object(definition['type'], '$path.definition.type'),
          '$path.type',
        );
      case 'unary':
        final op = _string(expression['op'], '$path.op');
        if (op != 'neg' && op != 'not')
          _fail(
            'unknown_operator',
            '$path.op',
            'Unknown unary operator "$op".',
          );
        final expected = op == 'neg'
            ? const {'kind': 'int'}
            : const {'kind': 'bool'};
        final operand = checkExpression(
          expression['operand'],
          '$path.operand',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        expectType(operand, expected, '$path.operand.type');
        expectType(annotated, expected, '$path.type');
      case 'binary':
        _checkBinary(
          expression,
          path,
          annotated,
          stateAllowed,
          params,
          locals,
          dependencies,
        );
      case 'if':
        final condition = checkExpression(
          expression['condition'],
          '$path.condition',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        expectType(condition, const {'kind': 'bool'}, '$path.condition.type');
        final thenType = checkExpression(
          expression['then'],
          '$path.then',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        final elseType = checkExpression(
          expression['else'],
          '$path.else',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        expectType(thenType, elseType, '$path.else.type');
        expectType(annotated, thenType, '$path.type');
      case 'let':
        final id = _nonEmpty(expression['id'], '$path.id');
        final valueType = checkExpression(
          expression['value'],
          '$path.value',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        final nested = Map<String, IrObject>.of(locals)..[id] = valueType;
        final bodyType = checkExpression(
          expression['body'],
          '$path.body',
          stateAllowed: stateAllowed,
          params: params,
          locals: nested,
          dependencies: dependencies,
        );
        expectType(annotated, bodyType, '$path.type');
      case 'call':
        final id = _nonEmpty(expression['definitionId'], '$path.definitionId');
        final definition = definitions[id];
        if (definition == null || definition['kind'] != 'def') {
          _fail(
            'invalid_call_target',
            '$path.definitionId',
            'call must refer to a def definition.',
          );
        }
        dependencies.add(id);
        final expectedParams = _list(
          definition['parameters'],
          '$path.definition.parameters',
        );
        final args = _list(expression['arguments'], '$path.arguments');
        if (args.length != expectedParams.length)
          _fail(
            'call_arity',
            '$path.arguments',
            'Expected ${expectedParams.length} arguments, found ${args.length}.',
          );
        for (var i = 0; i < args.length; i++) {
          final arg = checkExpression(
            args[i],
            '$path.arguments[$i]',
            stateAllowed: stateAllowed,
            params: params,
            locals: locals,
            dependencies: dependencies,
          );
          expectType(
            arg,
            _object(
              _object(expectedParams[i], 'parameter')['type'],
              'parameter.type',
            ),
            '$path.arguments[$i].type',
          );
        }
        expectType(
          annotated,
          _object(definition['returnType'], '$path.returnType'),
          '$path.type',
        );
      case 'record':
        if (annotatedKind != 'typeRef')
          _fail(
            'record_type_required',
            '$path.type',
            'Record expressions require a named record type.',
          );
        final typeId = _string(annotated['id'], '$path.type.id');
        final recordType = types[typeId];
        if (recordType == null || recordType['kind'] != 'record')
          _fail(
            'record_type_required',
            '$path.type',
            'Expected a named record type.',
          );
        final declared = _objectList(
          recordType['fields'],
          '$path.record.fields',
        );
        final actual = _objectList(expression['fields'], '$path.fields');
        _checkNamedExpressionSet(actual, declared, 'name', '$path.fields');
        for (final field in actual) {
          final name = _string(field['name'], '$path.fields.name');
          final target = declared.firstWhere((item) => item['name'] == name);
          final value = checkExpression(
            field['value'],
            '$path.fields.$name',
            stateAllowed: stateAllowed,
            params: params,
            locals: locals,
            dependencies: dependencies,
          );
          expectType(
            value,
            _object(target['type'], '$path.record.$name.type'),
            '$path.fields.$name.type',
          );
        }
      case 'field':
        final recordType = checkExpression(
          expression['record'],
          '$path.record',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        final name = _nonEmpty(expression['name'], '$path.name');
        if (recordType['kind'] != 'typeRef')
          _fail(
            'field_on_non_record',
            '$path.record.type',
            'field requires a named record value.',
          );
        final record = types[_string(recordType['id'], '$path.record.type.id')];
        if (record == null || record['kind'] != 'record')
          _fail(
            'field_on_non_record',
            '$path.record.type',
            'field requires a named record value.',
          );
        final fields = _objectList(record['fields'], '$path.record.fields');
        final match = fields.where((item) => item['name'] == name);
        if (match.isEmpty)
          _fail(
            'unknown_record_field',
            '$path.name',
            'Record has no field "$name".',
          );
        expectType(
          annotated,
          _object(match.first['type'], '$path.field.type'),
          '$path.type',
        );
      case 'variant':
        if (annotatedKind != 'typeRef')
          _fail(
            'variant_type_required',
            '$path.type',
            'Variant expressions require a named variant type.',
          );
        final variant = types[_string(annotated['id'], '$path.type.id')];
        if (variant == null || variant['kind'] != 'variant')
          _fail(
            'variant_type_required',
            '$path.type',
            'Expected a named variant type.',
          );
        final tag = _nonEmpty(expression['tag'], '$path.tag');
        final cases = _objectList(variant['cases'], '$path.variant.cases');
        final selected = cases.where((item) => item['tag'] == tag);
        if (selected.isEmpty)
          _fail(
            'unknown_variant_tag',
            '$path.tag',
            'Variant has no tag "$tag".',
          );
        final payload = checkExpression(
          expression['payload'],
          '$path.payload',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        expectType(
          payload,
          _object(selected.first['payload'], '$path.variant.payload'),
          '$path.payload.type',
        );
      case 'matchVariant':
        final scrutinee = checkExpression(
          expression['scrutinee'],
          '$path.scrutinee',
          stateAllowed: stateAllowed,
          params: params,
          locals: locals,
          dependencies: dependencies,
        );
        if (scrutinee['kind'] != 'typeRef')
          _fail(
            'match_scrutinee_type',
            '$path.scrutinee.type',
            'matchVariant requires a named variant scrutinee.',
          );
        final variantId = _string(scrutinee['id'], '$path.scrutinee.type.id');
        final variant = types[variantId];
        if (variant == null || variant['kind'] != 'variant')
          _fail(
            'match_scrutinee_type',
            '$path.scrutinee.type',
            'matchVariant requires a variant scrutinee.',
          );
        final declaredCases = _objectList(
          variant['cases'],
          '$path.variant.cases',
        );
        final payloadByTag = <String, IrObject>{
          for (final item in declaredCases)
            _string(item['tag'], '$path.variant.case.tag'): _object(
              item['payload'],
              '$path.variant.case.payload',
            ),
        };
        final rawCases = _list(expression['cases'], '$path.cases');
        if (rawCases.isEmpty)
          _fail(
            'empty_match',
            '$path.cases',
            'matchVariant must declare at least one case.',
          );
        final seenTags = <String>{};
        var hasWildcard = false;
        for (var i = 0; i < rawCases.length; i++) {
          final casePath = '$path.cases[$i]';
          final matchCase = _object(rawCases[i], casePath);
          _shape(
            matchCase,
            casePath,
            const {'tag', 'binding', 'body'},
            const {'tag', 'body'},
          );
          final tag = _nonEmpty(matchCase['tag'], '$casePath.tag');
          String? binding;
          if (matchCase.containsKey('binding')) {
            binding = _nonEmpty(matchCase['binding'], '$casePath.binding');
          }
          if (tag == '_') {
            if (hasWildcard)
              _fail(
                'duplicate_match_case',
                '$casePath.tag',
                'Duplicate wildcard matchVariant case.',
              );
            hasWildcard = true;
            if (binding != null)
              _fail(
                'invalid_match_binding',
                '$casePath.binding',
                'Wildcard matchVariant case cannot bind a payload.',
              );
          } else {
            if (!payloadByTag.containsKey(tag))
              _fail(
                'unknown_variant_tag',
                '$casePath.tag',
                'Unknown matchVariant tag "$tag".',
              );
            if (!seenTags.add(tag))
              _fail(
                'duplicate_match_case',
                '$casePath.tag',
                'Duplicate matchVariant case "$tag".',
              );
            if (binding == null)
              _fail(
                'invalid_match_binding',
                '$casePath.binding',
                'matchVariant case "$tag" must declare a payload binding.',
              );
          }
          final caseLocals = Map<String, IrObject>.of(locals);
          if (tag != '_' && binding != null) {
            caseLocals[binding] = payloadByTag[tag]!;
          }
          final body = checkExpression(
            matchCase['body'],
            '$casePath.body',
            stateAllowed: stateAllowed,
            params: params,
            locals: caseLocals,
            dependencies: dependencies,
          );
          expectType(body, annotated, '$casePath.body.type');
        }
        if (!hasWildcard) {
          final missing =
              payloadByTag.keys.where((tag) => !seenTags.contains(tag)).toList()
                ..sort();
          if (missing.isNotEmpty)
            _fail(
              'incomplete_match',
              '$path.cases',
              'matchVariant is missing case(s): ${missing.join(', ')}.',
            );
        }
    }
    return annotated;
  }

  void _checkBinary(
    IrObject expression,
    String path,
    IrObject annotated,
    bool stateAllowed,
    Map<String, IrObject> params,
    Map<String, IrObject> locals,
    Set<String> dependencies,
  ) {
    final op = _string(expression['op'], '$path.op');
    const valid = {
      'add',
      'sub',
      'mul',
      'div',
      'mod',
      'pow',
      'eq',
      'neq',
      'lt',
      'lte',
      'gt',
      'gte',
      'and',
      'or',
      'implies',
      'iff',
    };
    if (!valid.contains(op))
      _fail('unknown_operator', '$path.op', 'Unknown binary operator "$op".');
    final left = checkExpression(
      expression['left'],
      '$path.left',
      stateAllowed: stateAllowed,
      params: params,
      locals: locals,
      dependencies: dependencies,
    );
    final right = checkExpression(
      expression['right'],
      '$path.right',
      stateAllowed: stateAllowed,
      params: params,
      locals: locals,
      dependencies: dependencies,
    );
    if (const {
      'add',
      'sub',
      'mul',
      'div',
      'mod',
      'pow',
      'lt',
      'lte',
      'gt',
      'gte',
    }.contains(op)) {
      expectType(left, const {'kind': 'int'}, '$path.left.type');
      expectType(right, const {'kind': 'int'}, '$path.right.type');
      final result =
          const {'add', 'sub', 'mul', 'div', 'mod', 'pow'}.contains(op)
          ? const {'kind': 'int'}
          : const {'kind': 'bool'};
      expectType(annotated, result, '$path.type');
    } else if (const {'and', 'or', 'implies', 'iff'}.contains(op)) {
      expectType(left, const {'kind': 'bool'}, '$path.left.type');
      expectType(right, const {'kind': 'bool'}, '$path.right.type');
      expectType(annotated, const {'kind': 'bool'}, '$path.type');
    } else {
      expectType(left, right, '$path.right.type');
      expectType(annotated, const {'kind': 'bool'}, '$path.type');
    }
  }

  void expectType(IrObject actual, Object? expectedRaw, String path) {
    final expected = _object(expectedRaw, path);
    checkType(expected, path);
    if (actual['kind'] != expected['kind'] ||
        (actual['kind'] == 'typeRef' && actual['id'] != expected['id'])) {
      _fail(
        'type_mismatch',
        path,
        'Expected ${_typeLabel(expected)}, found ${_typeLabel(actual)}.',
      );
    }
  }
}

void _checkAssignments(
  List<Object?> assignments,
  Map<String, IrObject> state,
  _ValidationContext context,
  String path, {
  Map<String, IrObject> params = const <String, IrObject>{},
  bool stateAllowed = false,
  bool emptyParams = false,
}) {
  final seen = <String>{};
  final locals = <String, IrObject>{};
  for (var i = 0; i < assignments.length; i++) {
    final assignmentPath = '$path[$i]';
    final assignment = _object(assignments[i], assignmentPath);
    _shape(
      assignment,
      assignmentPath,
      const {'fieldId', 'value'},
      const {'fieldId', 'value'},
    );
    final fieldId = _nonEmpty(assignment['fieldId'], '$assignmentPath.fieldId');
    final field = state[fieldId];
    if (field == null)
      _fail(
        'unknown_assignment_target',
        '$assignmentPath.fieldId',
        'Unknown state field ID "$fieldId".',
      );
    if (!seen.add(fieldId))
      _fail(
        'duplicate_assignment',
        '$assignmentPath.fieldId',
        'State field "$fieldId" is assigned more than once.',
      );
    final expression = context.checkExpression(
      assignment['value'],
      '$assignmentPath.value',
      stateAllowed: stateAllowed,
      params: emptyParams ? const <String, IrObject>{} : params,
      locals: locals,
      dependencies: <String>{},
    );
    context.expectType(
      expression,
      _object(field['type'], '$assignmentPath.target.type'),
      '$assignmentPath.value.type',
    );
  }
  if (seen.length != state.length ||
      state.keys.any((id) => !seen.contains(id))) {
    final missing = state.keys.where((id) => !seen.contains(id)).toList()
      ..sort();
    _fail(
      'incomplete_assignment',
      path,
      'Assignments must cover all state fields exactly once; missing: ${missing.join(', ')}.',
    );
  }
}

void _checkTrace(IrObject action, String path) {
  final parameters = _objectList(action['parameters'], '$path.parameters');
  final trace = _object(action['trace'], '$path.trace');
  final inputs = _list(trace['inputs'], '$path.trace.inputs');
  final parameterIds = parameters
      .map((item) => _string(item['id'], '$path.parameters.id'))
      .toSet();
  final boundParameters = <String>{};
  for (var i = 0; i < inputs.length; i++) {
    final inputPath = '$path.trace.inputs[$i]';
    final input = _object(inputs[i], inputPath);
    _shape(
      input,
      inputPath,
      const {'parameterId', 'nondetKey'},
      const {'parameterId', 'nondetKey'},
    );
    final parameterId = _nonEmpty(
      input['parameterId'],
      '$inputPath.parameterId',
    );
    _nonEmpty(input['nondetKey'], '$inputPath.nondetKey');
    if (!parameterIds.contains(parameterId))
      _fail(
        'unknown_trace_parameter',
        '$inputPath.parameterId',
        'Unknown parameter ID "$parameterId".',
      );
    if (!boundParameters.add(parameterId))
      _fail(
        'duplicate_trace_parameter',
        '$inputPath.parameterId',
        'Parameter "$parameterId" is bound more than once.',
      );
  }
  if (boundParameters.length != parameterIds.length) {
    final missing = parameterIds.difference(boundParameters).toList()..sort();
    _fail(
      'incomplete_trace_binding',
      '$path.trace.inputs',
      'Every parameter must be bound exactly once; missing: ${missing.join(', ')}.',
    );
  }
}

Map<String, IrObject> _parameterTypes(
  Object? raw,
  _ValidationContext context,
  String path,
) {
  final params = _objectList(raw, path);
  final result = <String, IrObject>{};
  for (var i = 0; i < params.length; i++) {
    final parameter = params[i];
    final parameterPath = '$path[$i]';
    _shape(
      parameter,
      parameterPath,
      const {'id', 'name', 'type'},
      const {'id', 'name', 'type'},
    );
    final id = _nonEmpty(parameter['id'], '$parameterPath.id');
    _nonEmpty(parameter['name'], '$parameterPath.name');
    if (result.containsKey(id))
      _fail(
        'duplicate_parameter_id',
        '$parameterPath.id',
        'Duplicate parameter ID "$id".',
      );
    final type = _object(parameter['type'], '$parameterPath.type');
    context.checkType(type, '$parameterPath.type');
    result[id] = type;
  }
  return result;
}

void _parameters(Object? raw, String path) {
  final params = _list(raw, path);
  final ids = <String>{};
  for (var i = 0; i < params.length; i++) {
    final parameter = _object(params[i], '$path[$i]');
    _shape(
      parameter,
      '$path[$i]',
      const {'id', 'name', 'type'},
      const {'id', 'name', 'type'},
    );
    final id = _nonEmpty(parameter['id'], '$path[$i].id');
    _nonEmpty(parameter['name'], '$path[$i].name');
    _checkType(parameter['type'], '$path[$i].type');
    if (!ids.add(id))
      _fail(
        'duplicate_parameter_id',
        '$path[$i].id',
        'Duplicate parameter ID "$id".',
      );
  }
}

void _checkType(Object? raw, String path) {
  final type = _object(raw, path);
  final kind = _string(type['kind'], '$path.kind');
  if (const {'int', 'bool', 'str', 'unit'}.contains(kind)) {
    _shape(type, path, const {'kind'}, const {'kind'});
  } else if (kind == 'typeRef') {
    _shape(type, path, const {'kind', 'id'}, const {'kind', 'id'});
    _nonEmpty(type['id'], '$path.id');
  } else {
    _fail('unknown_type_kind', '$path.kind', 'Unknown type kind "$kind".');
  }
}

void _checkAcyclic(Map<String, Set<String>> graph) {
  final state = <String, int>{};
  final stack = <String>[];
  void visit(String id) {
    final marker = state[id] ?? 0;
    if (marker == 2) return;
    if (marker == 1) {
      final start = stack.indexOf(id);
      final cycle = [...stack.skip(start), id].join(' -> ');
      _fail(
        'cyclic_definition',
        r'$.definitions',
        'Pure definition dependency cycle: $cycle.',
      );
    }
    state[id] = 1;
    stack.add(id);
    for (final dependency in graph[id] ?? const <String>{}) {
      if (graph.containsKey(dependency)) visit(dependency);
    }
    stack.removeLast();
    state[id] = 2;
  }

  for (final id in graph.keys) visit(id);
}

void _checkNamedExpressionSet(
  List<IrObject> actual,
  List<IrObject> declared,
  String key,
  String path,
) {
  final expectedNames = declared
      .map((item) => _string(item[key], path))
      .toSet();
  final actualNames = <String>{};
  for (var i = 0; i < actual.length; i++) {
    final name = _nonEmpty(actual[i][key], '$path[$i].$key');
    if (!actualNames.add(name))
      _fail(
        'duplicate_record_value_field',
        '$path[$i].$key',
        'Duplicate field "$name".',
      );
    if (!expectedNames.contains(name))
      _fail(
        'unknown_record_value_field',
        '$path[$i].$key',
        'Record type has no field "$name".',
      );
  }
  if (!setEquals(expectedNames, actualNames)) {
    final missing = expectedNames.difference(actualNames).toList()..sort();
    _fail(
      'incomplete_record_value',
      path,
      'Record value fields do not match declaration; missing: ${missing.join(', ')}.',
    );
  }
}

bool setEquals(Set<String> left, Set<String> right) =>
    left.length == right.length && left.containsAll(right);

void _uniqueAdd(
  Map<String, IrObject> destination,
  IrObject value,
  String path,
  String category,
) {
  final id = _nonEmpty(value['id'], path);
  if (destination.containsKey(id))
    _fail('duplicate_id', path, 'Duplicate $category ID "$id".');
  destination[id] = value;
}

void _shape(
  IrObject object,
  String path,
  Set<String> allowed,
  Set<String> required,
) {
  for (final key in required) {
    if (!object.containsKey(key))
      _fail('missing_field', '$path.$key', 'Required field "$key" is missing.');
  }
  for (final key in object.keys) {
    if (!allowed.contains(key))
      _fail('unknown_field', '$path.$key', 'Unknown field "$key".');
  }
}

IrObject _object(Object? value, String path) {
  if (value is! Map<String, Object?>)
    _fail('expected_object', path, 'Expected a JSON object.');
  return value;
}

List<Object?> _list(Object? value, String path) {
  if (value is! List<Object?>)
    _fail('expected_array', path, 'Expected a JSON array.');
  return value;
}

List<IrObject> _objectList(Object? value, String path) => _list(value, path)
    .asMap()
    .entries
    .map((entry) => _object(entry.value, '$path[${entry.key}]'))
    .toList();

String _string(Object? value, String path) {
  if (value is! String) _fail('expected_string', path, 'Expected a string.');
  return value;
}

String _nonEmpty(Object? value, String path) {
  final string = _string(value, path);
  if (string.isEmpty)
    _fail('empty_string', path, 'Expected a non-empty string.');
  return string;
}

bool _boolean(Object? value, String path) {
  if (value is! bool) _fail('expected_boolean', path, 'Expected a boolean.');
  return value;
}

String _typeLabel(IrObject type) =>
    type['kind'] == 'typeRef' ? 'typeRef(${type['id']})' : '${type['kind']}';

Never _fail(String code, String path, String message) =>
    throw IrValidationException(code, path, message);
