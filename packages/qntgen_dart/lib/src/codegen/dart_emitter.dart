import 'dart:convert';

import 'package:code_builder/code_builder.dart' as cb;
import 'package:dart_style/dart_style.dart';

import '../ir/ir_loader.dart';
import 'identifiers.dart';

class DartEmitter {
  DartEmitter({DartNames? names}) : _names = names;

  final DartNames? _names;

  Map<String, String> emit(
    IrObject ir, {
    bool includeMbt = false,
    String? productionImport,
    bool allowUncovered = false,
  }) {
    final validated = const IrLoader().loadString(jsonEncode(ir));
    final names = _names ?? DartNames(validated);
    final main = _format(_production(validated, names));
    final outputs = <String, String>{'${names.moduleSnake}.g.dart': main};
    if (includeMbt) {
      outputs['${names.moduleSnake}.mbt.g.dart'] = _format(
        _mbt(validated, names, productionImport),
      );
      outputs['${names.moduleSnake}_mbt_test.dart'] = _format(
        _mbtTest(validated, names, allowUncovered),
      );
    }
    return outputs;
  }

  String _format(String source) {
    final library = cb.Library((builder) => builder.body.add(cb.Code(source)));
    final buffer = StringBuffer();
    library.accept(cb.DartEmitter(orderDirectives: true), buffer);
    return DartFormatter(
      languageVersion: DartFormatter.latestLanguageVersion,
    ).format(buffer.toString());
  }

  String _production(IrObject ir, DartNames names) {
    final out = StringBuffer()
      ..writeln(_header(ir))
      ..writeln(
        '// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers',
      )
      ..writeln();
    _emitIntegerHelpers(out, ir);
    if (_usesUnit(ir)) {
      out.writeln('final class QuintUnit {');
      out.writeln('  const QuintUnit();');
      out.writeln('  @override');
      out.writeln('  bool operator ==(Object other) => other is QuintUnit;');
      out.writeln('  @override');
      out.writeln('  int get hashCode => 0;');
      out.writeln("  @override\n  String toString() => '()';");
      out.writeln('}');
      out.writeln();
    }

    final types = _objects(ir['types']);
    for (final type in types) {
      if (type['kind'] == 'record') {
        _emitRecord(out, type, names);
      } else {
        _emitVariant(out, type, names);
      }
      out.writeln();
    }
    for (final definition in _objects(ir['definitions'])) {
      _emitDefinition(out, definition, names);
      out.writeln();
    }
    _emitState(out, ir, names);
    out.writeln();
    _emitEvent(out, ir, names);
    out.writeln();
    _emitTransition(out, names);
    out.writeln();
    _emitMachine(out, ir, names);
    return out.toString();
  }

  String _header(IrObject ir) {
    final source = _object(ir['source']);
    return '''// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: ${_headerValue(source['mainFile'])}
// quintVersion: ${_headerValue(source['quintVersion'])}
// irVersion: ${_headerValue(ir['irVersion'])}
// generatorVersion: ${_headerValue(source['generatorVersion'])}
// fingerprint: ${_headerValue(source['fingerprint'])}''';
  }

  void _emitRecord(StringBuffer out, IrObject type, DartNames names) {
    final name = names.typeClasses[_text(type['id'])]!;
    final fields = _objects(type['fields']);
    out.writeln('final class $name {');
    out.writeln('  const $name({');
    for (final field in fields) {
      final fieldName = names.recordField(
        _text(type['id']),
        _text(field['name']),
      );
      out.writeln('    required this.$fieldName,');
    }
    out.writeln('  });');
    for (final field in fields) {
      final fieldName = names.recordField(
        _text(type['id']),
        _text(field['name']),
      );
      out.writeln('  final ${names.type(_object(field['type']))} $fieldName;');
    }
    _emitEquality(
      out,
      name,
      fields
          .map(
            (field) =>
                names.recordField(_text(type['id']), _text(field['name'])),
          )
          .toList(),
    );
    out.writeln('}');
  }

  void _emitVariant(StringBuffer out, IrObject type, DartNames names) {
    final typeId = _text(type['id']);
    final typeName = names.typeClasses[typeId]!;
    out.writeln('sealed class $typeName {');
    out.writeln('  const $typeName();');
    out.writeln('}');
    for (final variantCase in _objects(type['cases'])) {
      final tag = _text(variantCase['tag']);
      final caseName = names.variantCase(typeId, tag);
      final payload = _object(variantCase['payload']);
      final unitPayload = payload['kind'] == 'unit';
      out.writeln('final class $caseName extends $typeName {');
      if (unitPayload) {
        out.writeln('  const $caseName();');
        _emitEquality(out, caseName, const []);
      } else {
        out.writeln('  const $caseName(this.value);');
        out.writeln('  final ${names.type(payload)} value;');
        _emitEquality(out, caseName, const ['value']);
      }
      out.writeln('}');
    }
  }

  void _emitDefinition(StringBuffer out, IrObject definition, DartNames names) {
    final id = _text(definition['id']);
    final kind = definition['kind'];
    final name = names.definition(id);
    if (kind == 'val') {
      out.writeln(
        'final ${name} = ${_expr(_object(definition['value']), names, topLevel: true)};',
      );
      return;
    }
    final parameters = _objects(definition['parameters']);
    final renderedParameters = parameters
        .map((parameter) {
          final paramName = names.definitionParameter(
            id,
            _text(parameter['id']),
          );
          return '${names.type(_object(parameter['type']))} $paramName';
        })
        .join(', ');
    out.writeln(
      '${names.type(_object(definition['returnType']))} $name($renderedParameters) =>',
    );
    out.writeln(
      '    ${_expr(_object(definition['body']), names, definitionId: id)};',
    );
  }

  void _emitState(StringBuffer out, IrObject ir, DartNames names) {
    final fields = _objects(ir['state']);
    out.writeln('final class ${names.state} {');
    out.writeln('  const ${names.state}({');
    for (final field in fields) {
      out.writeln('    required this.${names.stateField(_text(field['id']))},');
    }
    out.writeln('  });');
    for (final field in fields) {
      out.writeln(
        '  final ${names.type(_object(field['type']))} ${names.stateField(_text(field['id']))};',
      );
    }
    _emitEquality(
      out,
      names.state,
      fields.map((field) => names.stateField(_text(field['id']))).toList(),
    );
    out.writeln('}');
  }

  void _emitEvent(StringBuffer out, IrObject ir, DartNames names) {
    out.writeln('sealed class ${names.event} {');
    out.writeln('  const ${names.event}();');
    out.writeln('}');
    for (final action in _objects(ir['actions'])) {
      final actionId = _text(action['id']);
      final name = names.actionClass(actionId);
      final parameters = _objects(action['parameters']);
      out.writeln('final class $name extends ${names.event} {');
      if (parameters.isEmpty) {
        out.writeln('  const $name();');
      } else {
        out.writeln('  const $name({');
        for (final parameter in parameters) {
          final parameterName = names.actionParameter(
            actionId,
            _text(parameter['id']),
          );
          out.writeln('    required this.$parameterName,');
        }
        out.writeln('  });');
        for (final parameter in parameters) {
          final parameterName = names.actionParameter(
            actionId,
            _text(parameter['id']),
          );
          out.writeln(
            '  final ${names.type(_object(parameter['type']))} $parameterName;',
          );
        }
      }
      _emitEquality(
        out,
        name,
        parameters
            .map(
              (parameter) =>
                  names.actionParameter(actionId, _text(parameter['id'])),
            )
            .toList(),
      );
      out.writeln('}');
    }
  }

  void _emitTransition(StringBuffer out, DartNames names) {
    out.writeln('sealed class ${names.transition} {');
    out.writeln('  const ${names.transition}();');
    out.writeln('}');
    out.writeln('final class Applied extends ${names.transition} {');
    out.writeln('  const Applied(this.state);');
    out.writeln('  final ${names.state} state;');
    _emitEquality(out, 'Applied', const ['state']);
    out.writeln('}');
    out.writeln('final class Rejected extends ${names.transition} {');
    out.writeln('  const Rejected();');
    _emitEquality(out, 'Rejected', const []);
    out.writeln('}');
  }

  void _emitMachine(StringBuffer out, IrObject ir, DartNames names) {
    out.writeln('final class ${names.machine} {');
    out.writeln('  const ${names.machine}();');
    out.writeln(
      '  ${names.state} initial() => ${_stateValue(_objects(ir['initial']), names)};',
    );
    out.writeln(
      '  ${names.transition} reduce(${names.state} state, ${names.event} event) {',
    );
    out.writeln('    switch (event) {');
    for (final action in _objects(ir['actions'])) {
      final actionId = _text(action['id']);
      final actionName = names.actionClass(actionId);
      final parameters = _objects(action['parameters']);
      final guardExpression = _object(action['guard']);
      final updates = _objects(action['updates']);
      final guardFalse =
          guardExpression['kind'] == 'boolean' &&
          guardExpression['value'] == false;
      final paramBindings = <String, String>{};
      final patternParts = <String>[];
      if (!guardFalse) {
        for (var i = 0; i < parameters.length; i++) {
          final paramId = _text(parameters[i]['id']);
          final usedInGuard = _referencesParam(guardExpression, paramId);
          final usedInUpdates = updates.any(
            (u) => _referencesParam(_object(u['value']), paramId),
          );
          if (!usedInGuard && !usedInUpdates) continue;
          final paramName = names.actionParameter(actionId, paramId);
          final internalName = '_p$i';
          paramBindings[paramId] = internalName;
          patternParts.add('$paramName: final $internalName');
        }
      }
      final pattern = patternParts.isEmpty
          ? '$actionName()'
          : '$actionName(${patternParts.join(', ')})';
      out.writeln('      case $pattern:');
      if (guardFalse) {
        out.writeln('        return const Rejected();');
      } else {
        final localCounter = <int>[0];
        if (!(guardExpression['kind'] == 'boolean' &&
            guardExpression['value'] == true)) {
          final guard = _expr(
            guardExpression,
            names,
            stateRef: 'state',
            actionId: actionId,
            paramBindings: paramBindings,
            localCounter: localCounter,
          );
          out.writeln('        if (!($guard)) { return const Rejected(); }');
        }
        out.writeln(
          '        return Applied(${_stateValue(updates, names, stateRef: 'state', actionId: actionId, paramBindings: paramBindings, localCounter: localCounter)});',
        );
      }
    }
    out.writeln('    }');
    out.writeln('  }');
    out.writeln('}');
  }

  String _stateValue(
    List<IrObject> assignments,
    DartNames names, {
    String? stateRef,
    String? actionId,
    Map<String, String> paramBindings = const <String, String>{},
    List<int>? localCounter,
  }) {
    final valueById = <String, IrObject>{};
    for (final assignment in assignments) {
      valueById[_text(assignment['fieldId'])] = _object(assignment['value']);
    }
    final counter = localCounter ?? <int>[0];
    final arguments = <String>[];
    for (final assignment in assignments) {
      final id = _text(assignment['fieldId']);
      final value = _expr(
        valueById[id]!,
        names,
        stateRef: stateRef,
        actionId: actionId,
        paramBindings: paramBindings,
        localCounter: counter,
      );
      arguments.add('${names.stateField(id)}: $value');
    }
    return '${names.state}(${arguments.join(', ')})';
  }

  String _expr(
    IrObject expression,
    DartNames names, {
    String? stateRef,
    String? actionId,
    String? definitionId,
    bool topLevel = false,
    Map<String, String> paramBindings = const <String, String>{},
    Map<String, String> locals = const <String, String>{},
    List<int>? localCounter,
  }) {
    final counter = localCounter ?? <int>[0];
    String inner(Object? raw, {Map<String, String>? overrideLocals}) => _expr(
      _object(raw),
      names,
      stateRef: stateRef,
      actionId: actionId,
      definitionId: definitionId,
      topLevel: topLevel,
      paramBindings: paramBindings,
      locals: overrideLocals ?? locals,
      localCounter: counter,
    );
    switch (expression['kind']) {
      case 'integer':
        final value = _text(expression['value']);
        if (value == '0') return 'BigInt.zero';
        if (value == '1') return 'BigInt.one';
        return "BigInt.parse('${value}')";
      case 'boolean':
        return expression['value'] == true ? 'true' : 'false';
      case 'string':
        return jsonEncode(expression['value']).replaceAll(r'$', r'\$');
      case 'unit':
        return 'const QuintUnit()';
      case 'stateRef':
        return '${stateRef ?? 'state'}.${names.stateField(_text(expression['id']))}';
      case 'paramRef':
        final id = _text(expression['id']);
        if (actionId != null) {
          return paramBindings[id] ?? names.actionParameter(actionId, id);
        }
        return names.definitionParameter(definitionId!, id);
      case 'localRef':
        final id = _text(expression['id']);
        return locals[id] ?? const IdentifierSanitizer().memberName(id);
      case 'defRef':
        return names.definition(_text(expression['id']));
      case 'unary':
        final op = expression['op'];
        return op == 'neg'
            ? '-(${inner(expression['operand'])})'
            : '!(${inner(expression['operand'])})';
      case 'binary':
        final op = _text(expression['op']);
        final left = inner(expression['left']);
        final right = inner(expression['right']);
        switch (op) {
          case 'add':
            return '($left + $right)';
          case 'sub':
            return '($left - $right)';
          case 'mul':
            return '($left * $right)';
          case 'div':
            return '_qntgenDiv($left, $right)';
          case 'mod':
            return '_qntgenMod($left, $right)';
          case 'pow':
            return '_qntgenPow($left, $right)';
          case 'eq':
            return '($left == $right)';
          case 'neq':
            return '($left != $right)';
          case 'lt':
            return '($left < $right)';
          case 'lte':
            return '($left <= $right)';
          case 'gt':
            return '($left > $right)';
          case 'gte':
            return '($left >= $right)';
          case 'and':
            return '($left && $right)';
          case 'or':
            return '($left || $right)';
          case 'implies':
            return '(!($left) || ($right))';
          case 'iff':
            return '(($left) == ($right))';
        }
      case 'if':
        return '(${inner(expression['condition'])} ? ${inner(expression['then'])} : ${inner(expression['else'])})';
      case 'let':
        final irLocalId = _text(expression['id']);
        final bodyNode = _object(expression['body']);
        final valueCode = inner(expression['value']);
        if (_referencesLocal(bodyNode, irLocalId)) {
          final dartLocal = '_l${counter[0]++}';
          final nextLocals = Map<String, String>.of(locals)
            ..[irLocalId] = dartLocal;
          final bodyCode = inner(bodyNode, overrideLocals: nextLocals);
          return '(() { final $dartLocal = $valueCode; return $bodyCode; })()';
        }
        final bodyCode = inner(bodyNode);
        return '(() { final _ = $valueCode; return $bodyCode; })()';
      case 'call':
        final args = _objects(
          expression['arguments'],
        ).map((argument) => inner(argument)).join(', ');
        return '${names.definition(_text(expression['definitionId']))}($args)';
      case 'record':
        final typeId = _text(_object(expression['type'])['id']);
        final arguments = _objects(expression['fields'])
            .map((field) {
              final fieldName = names.recordField(typeId, _text(field['name']));
              return '$fieldName: ${inner(field['value'])}';
            })
            .join(', ');
        return '${names.typeClasses[typeId]}($arguments)';
      case 'field':
        final typeId = _text(
          _object(_object(expression['record'])['type'])['id'],
        );
        return '${inner(expression['record'])}.${names.recordField(typeId, _text(expression['name']))}';
      case 'variant':
        final typeId = _text(_object(expression['type'])['id']);
        final tag = _text(expression['tag']);
        final variantCase = _objects(
          _findType(names.ir, typeId)['cases'],
        ).firstWhere((item) => item['tag'] == tag);
        final caseClass = names.variantCase(typeId, tag);
        return _object(variantCase['payload'])['kind'] == 'unit'
            ? 'const $caseClass()'
            : '$caseClass(${inner(expression['payload'])})';
      case 'matchVariant':
        final scrutinee = _object(expression['scrutinee']);
        final variantTypeId = _text(_object(scrutinee['type'])['id']);
        final scrutineeCode = inner(scrutinee);
        final arms = <String>[];
        for (final matchCase in _objects(expression['cases'])) {
          final tag = _text(matchCase['tag']);
          final body = _object(matchCase['body']);
          var pattern = '_';
          var caseLocals = locals;
          if (tag != '_') {
            final caseClass = names.variantCase(variantTypeId, tag);
            final variantCase = _objects(
              _findType(names.ir, variantTypeId)['cases'],
            ).firstWhere((item) => item['tag'] == tag);
            final payload = _object(variantCase['payload']);
            final binding = matchCase['binding'] is String
                ? _text(matchCase['binding'])
                : null;
            if (binding != null && _referencesLocal(body, binding)) {
              if (payload['kind'] == 'unit') {
                caseLocals = {...locals, binding: 'const QuintUnit()'};
                pattern = '$caseClass()';
              } else {
                final dartLocal = '_mv${counter[0]++}';
                caseLocals = {...locals, binding: dartLocal};
                pattern = '$caseClass(value: final $dartLocal)';
              }
            } else {
              pattern = '$caseClass()';
            }
          }
          final bodyCode = _expr(
            body,
            names,
            stateRef: stateRef,
            actionId: actionId,
            definitionId: definitionId,
            topLevel: topLevel,
            paramBindings: paramBindings,
            locals: caseLocals,
            localCounter: counter,
          );
          arms.add('$pattern => $bodyCode');
        }
        return '(switch ($scrutineeCode) { ${arms.join(', ')} })';
    }
    throw StateError('Unsupported validated expression ${expression['kind']}.');
  }

  void _emitIntegerHelpers(StringBuffer out, IrObject ir) {
    if (_usesBinaryOp(ir, 'div')) {
      out.writeln('BigInt _qntgenDiv(BigInt left, BigInt right) {');
      out.writeln('  if (right == BigInt.zero) {');
      out.writeln("    throw StateError('Quint division by zero');");
      out.writeln('  }');
      out.writeln('  return left ~/ right;');
      out.writeln('}');
      out.writeln();
    }
    if (_usesBinaryOp(ir, 'mod')) {
      out.writeln('BigInt _qntgenMod(BigInt left, BigInt right) {');
      out.writeln('  if (right == BigInt.zero) {');
      out.writeln("    throw StateError('Quint modulus by zero');");
      out.writeln('  }');
      out.writeln('  return left.remainder(right);');
      out.writeln('}');
      out.writeln();
    }
    if (_usesBinaryOp(ir, 'pow')) {
      out.writeln('BigInt _qntgenPow(BigInt base, BigInt exponent) {');
      out.writeln('  if (exponent < BigInt.zero) {');
      out.writeln(
        "    throw StateError('Quint exponentiation is undefined for a negative exponent');",
      );
      out.writeln('  }');
      out.writeln('  if (base == BigInt.zero && exponent == BigInt.zero) {');
      out.writeln("    throw StateError('Quint 0^0 is undefined');");
      out.writeln('  }');
      out.writeln('  var result = BigInt.one;');
      out.writeln('  var factor = base;');
      out.writeln('  var remaining = exponent;');
      out.writeln('  while (remaining > BigInt.zero) {');
      out.writeln('    if (remaining.isOdd) {');
      out.writeln('      result *= factor;');
      out.writeln('    }');
      out.writeln('    remaining = remaining ~/ BigInt.from(2);');
      out.writeln('    if (remaining > BigInt.zero) {');
      out.writeln('      factor *= factor;');
      out.writeln('    }');
      out.writeln('  }');
      out.writeln('  return result;');
      out.writeln('}');
      out.writeln();
    }
  }

  bool _usesBinaryOp(Object? raw, String op) {
    if (raw is Map<String, Object?>) {
      if (raw['kind'] == 'binary' && raw['op'] == op) return true;
      return raw.values.any((value) => _usesBinaryOp(value, op));
    }
    if (raw is List<Object?>) {
      return raw.any((value) => _usesBinaryOp(value, op));
    }
    return false;
  }

  void _emitEquality(StringBuffer out, String name, List<String> fields) {
    final comparisons = fields
        .map((field) {
          final receiver = field == 'other' ? 'this.$field' : field;
          return 'other.$field == $receiver';
        })
        .join(' && ');
    final condition = comparisons.isEmpty
        ? 'other is $name'
        : 'other is $name && $comparisons';
    out.writeln('  @override');
    out.writeln(
      '  bool operator ==(Object other) => identical(this, other) || $condition;',
    );
    out.writeln('  @override');
    out.writeln(
      '  int get hashCode => Object.hashAll([${fields.join(', ')}]);',
    );
    out.writeln('  @override');
    if (fields.isEmpty) {
      out.writeln("  String toString() => '$name()';");
    } else {
      out.writeln(
        "  String toString() => '$name(${fields.map((field) => '$field: \$$field').join(', ')})';",
      );
    }
  }

  bool _usesUnit(IrObject ir) {
    bool hasUnit(Object? raw) {
      if (raw is Map<String, Object?>) {
        if (raw['kind'] == 'unit') return true;
        return raw.values.any(hasUnit);
      }
      if (raw is List<Object?>) return raw.any(hasUnit);
      return false;
    }

    return hasUnit(ir['types']) ||
        hasUnit(ir['definitions']) ||
        hasUnit(ir['state']) ||
        hasUnit(ir['initial']) ||
        hasUnit(ir['actions']);
  }

  String _mbt(IrObject ir, DartNames names, String? productionImport) {
    final module = names.module;
    final import = productionImport ?? './${names.moduleSnake}.g.dart';
    final decodeTypeIds = _collectReachableTypeIds(
      _objects(ir['actions'])
          .expand((action) => _objects(action['parameters']))
          .map((parameter) => _object(parameter['type'])),
      ir,
    );
    final encodeTypeIds = _collectReachableTypeIds(
      _objects(ir['state']).map((field) => _object(field['type'])),
      ir,
    );
    final out = StringBuffer()
      ..writeln(_header(ir))
      ..writeln("import '${_escapeDart(import)}';")
      ..writeln("import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;")
      ..writeln()
      ..writeln(
        'final class ${module}ReplayDriver implements qnt_mbt.ReplayDriver<${names.state}, ${names.event}> {',
      )
      ..writeln('  const ${module}ReplayDriver();')
      ..writeln(
        "  @override\n  String get modelName => '${_escapeDart(_text(ir['module']))}';",
      )
      ..writeln(
        '  @override\n  Set<String> get stateKeys => const {${_objects(ir['state']).map((field) => "'${_escapeDart(_text(field['traceKey']))}'").join(', ')}};',
      )
      ..writeln(
        '  @override\n  ${names.state} initial() => const ${names.machine}().initial();',
      )
      ..writeln(
        '  @override\n  ${names.event} decodeEvent(qnt_mbt.RecordedAction action) {',
      )
      ..writeln('    switch (action.name) {');
    for (final action in _objects(ir['actions'])) {
      final actionId = _text(action['id']);
      final traceName = _text(_object(action['trace'])['actionName']);
      final params = _objects(action['parameters']);
      final inputById = <String, String>{};
      for (final binding in _objects(_object(action['trace'])['inputs'])) {
        inputById[_text(binding['parameterId'])] = _text(binding['nondetKey']);
      }
      out.writeln("      case '${_escapeDart(traceName)}':");
      if (params.isEmpty) {
        out.writeln('        return const ${names.actionClass(actionId)}();');
      } else {
        out.writeln('        return ${names.actionClass(actionId)}(');
        for (final parameter in params) {
          final paramId = _text(parameter['id']);
          final paramName = names.actionParameter(actionId, paramId);
          final type = _object(parameter['type']);
          out.writeln(
            "          $paramName: ${_decode(type, "action.requirePick('${_escapeDart(inputById[paramId]!)}')", names)},",
          );
        }
        out.writeln('        );');
      }
    }
    out.writeln(
      "      default: throw qnt_mbt.MbtProtocolException('Unknown action: \${action.name}');",
    );
    out.writeln('    }');
    out.writeln('  }');
    out.writeln('  @override');
    out.writeln(
      '  qnt_mbt.ReplayResult<${names.state}> apply(${names.state} previous, ${names.event} event) {',
    );
    out.writeln(
      '    switch (const ${names.machine}().reduce(previous, event)) {',
    );
    out.writeln(
      '      case Applied(:final state): return qnt_mbt.ReplayApplied(state);',
    );
    out.writeln(
      '      case Rejected(): return const qnt_mbt.ReplayRejected();',
    );
    out.writeln('    }');
    out.writeln('  }');
    out.writeln('  @override');
    out.writeln(
      '  Map<String, qnt_mbt.ItfValue> snapshot(${names.state} actual) => {',
    );
    for (final field in _objects(ir['state'])) {
      final key = _text(field['traceKey']);
      final member = names.stateField(_text(field['id']));
      out.writeln(
        "    '${_escapeDart(key)}': ${_encode(_object(field['type']), 'actual.$member', names)},",
      );
    }
    out.writeln('  };');
    for (final typeId in decodeTypeIds) {
      out.writeln(_emitDecodeHelper(_findType(ir, typeId), names));
    }
    for (final typeId in encodeTypeIds) {
      out.writeln(_emitEncodeHelper(_findType(ir, typeId), names));
    }
    out.writeln('}');
    return out.toString();
  }

  String _mbtTest(IrObject ir, DartNames names, bool allowUncovered) {
    final traceEnvName =
        'QUINT_MBT_TRACE_DIR_${names.moduleSnake.toUpperCase()}';
    final actionNames = _objects(ir['actions'])
        .map(
          (action) =>
              "'${_escapeDart(_text(_object(action['trace'])['actionName']))}'",
        )
        .join(', ');
    return '''${_header(ir)}
import 'dart:io';

import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';
import './${names.moduleSnake}.mbt.g.dart';

void main() {
  test('${_escapeDart(_text(ir['module']))} MBT conformance', () {
    final traceDirectory =
        Platform.environment['$traceEnvName'] ?? Platform.environment['QUINT_MBT_TRACE_DIR'];
    if (traceDirectory == null || traceDirectory.trim().isEmpty) {
      throw StateError('$traceEnvName or QUINT_MBT_TRACE_DIR must name a directory containing official Quint MBT traces.');
    }
    final allowUncovered = ${allowUncovered ? 'true' : 'false'} ||
        Platform.environment['QUINT_MBT_ALLOW_UNCOVERED'] == 'true';
    expectMbtConformanceInDirectory(
      Directory(traceDirectory),
      const ${names.module}ReplayDriver(),
      expectedActions: const {$actionNames},
      requireCoverage: !allowUncovered,
      requireSteps: true,
    );
  });
}
''';
  }

  List<String> _collectReachableTypeIds(Iterable<IrObject> roots, IrObject ir) {
    final visited = <String>{};
    final ordered = <String>[];
    void visitType(IrObject type) {
      if (type['kind'] != 'typeRef') return;
      final typeId = _text(type['id']);
      if (!visited.add(typeId)) return;
      ordered.add(typeId);
      final declaration = _findType(ir, typeId);
      if (declaration['kind'] == 'record') {
        for (final field in _objects(declaration['fields'])) {
          visitType(_object(field['type']));
        }
      } else {
        for (final variantCase in _objects(declaration['cases'])) {
          visitType(_object(variantCase['payload']));
        }
      }
    }

    for (final root in roots) {
      visitType(root);
    }
    return ordered;
  }

  String _emitDecodeHelper(IrObject declaration, DartNames names) {
    final typeId = _text(declaration['id']);
    final className = names.typeClasses[typeId]!;
    if (declaration['kind'] == 'record') {
      final fields = _objects(declaration['fields']);
      final invalidFields = <String>[
        'fields.length != ${fields.length}',
        ...fields.map(
          (field) =>
              "!fields.containsKey('${_escapeDart(_text(field['name']))}')",
        ),
      ];
      final decodedFields = fields
          .map((field) {
            final fieldName = _text(field['name']);
            return '${names.recordField(typeId, fieldName)}: ${_decode(_object(field['type']), "fields['${_escapeDart(fieldName)}']!", names)}';
          })
          .join(', ');
      final ambiguous =
          fields.length == 2 &&
          fields.any((field) => field['name'] == 'tag') &&
          fields.any((field) => field['name'] == 'value');
      return '  $className _decode$className(qnt_mbt.ItfValue value) {\n'
          "${ambiguous ? '    if (value case qnt_mbt.ItfVariant(:final tag, :final payload)) { value = qnt_mbt.ItfRecord({\'tag\': qnt_mbt.ItfString(tag), \'value\': payload}); }\n' : ''}"
          '    if (value case qnt_mbt.ItfRecord(:final fields)) {\n'
          '      if (${invalidFields.join(' || ')}) {\n'
          '        throw qnt_mbt.MbtProtocolException(\'Record field mismatch for ${_escapeDart(_text(declaration['name']))}.\');\n'
          '      }\n'
          '      return $className($decodedFields);\n'
          '    }\n'
          '    throw qnt_mbt.MbtProtocolException(\'Expected record ${_escapeDart(_text(declaration['name']))}.\');\n'
          '  }';
    }
    final cases = StringBuffer();
    for (final variantCase in _objects(declaration['cases'])) {
      final tag = _text(variantCase['tag']);
      final caseName = names.variantCase(typeId, tag);
      final payloadType = _object(variantCase['payload']);
      final decoded = payloadType['kind'] == 'unit'
          ? '(() { if (payload is! qnt_mbt.ItfUnit) { throw qnt_mbt.MbtProtocolException(\'Expected unit.\'); } return const $caseName(); })()'
          : '$caseName(${_decode(payloadType, 'payload', names)})';
      cases.write("        '${_escapeDart(tag)}' => $decoded,\n");
    }
    return '  $className _decode$className(qnt_mbt.ItfValue value) {\n'
        '    if (value case qnt_mbt.ItfVariant(:final tag, :final payload)) {\n'
        '      return switch (tag) {\n'
        '${cases.toString()}'
        '        _ => throw qnt_mbt.MbtProtocolException(\'Unknown variant tag: \$tag\'),\n'
        '      };\n'
        '    }\n'
        '    throw qnt_mbt.MbtProtocolException(\'Expected variant value.\');\n'
        '  }';
  }

  String _emitEncodeHelper(IrObject declaration, DartNames names) {
    final typeId = _text(declaration['id']);
    final className = names.typeClasses[typeId]!;
    if (declaration['kind'] == 'record') {
      final entries = _objects(declaration['fields'])
          .map((field) {
            final sourceName = _text(field['name']);
            final memberName = names.recordField(typeId, sourceName);
            return "'${_escapeDart(sourceName)}': ${_encode(_object(field['type']), 'value.$memberName', names)}";
          })
          .join(', ');
      return '  qnt_mbt.ItfValue _encode$className($className value) => '
          'qnt_mbt.ItfRecord({$entries});';
    }
    final cases = _objects(declaration['cases'])
        .map((variantCase) {
          final tag = _text(variantCase['tag']);
          final caseName = names.variantCase(typeId, tag);
          final payload = _object(variantCase['payload']);
          if (payload['kind'] == 'unit') {
            return '$caseName() => qnt_mbt.ItfVariant(\'${_escapeDart(tag)}\', const qnt_mbt.ItfUnit())';
          }
          return '$caseName(:final value) => qnt_mbt.ItfVariant(\'${_escapeDart(tag)}\', ${_encode(payload, 'value', names)})';
        })
        .join(', ');
    return '  qnt_mbt.ItfValue _encode$className($className value) => '
        'switch (value) { $cases };';
  }

  String _decode(IrObject type, String value, DartNames names) {
    switch (type['kind']) {
      case 'int':
        return _decodeInt(value);
      case 'bool':
        return _decodeBool(value);
      case 'str':
        return _decodeString(value);
      case 'unit':
        return _decodeUnit(value);
      case 'typeRef':
        final className = names.typeClasses[_text(type['id'])]!;
        return '_decode$className($value)';
    }
    throw StateError('Unsupported validated type ${type['kind']}.');
  }

  String _decodePrimitive(String value, String variant, String dartType) =>
      '(() { if ($value case qnt_mbt.$variant(:final value)) { return value; } throw qnt_mbt.MbtProtocolException(\'Expected $dartType.\'); })()';

  String _decodeInt(String value) =>
      _decodePrimitive(value, 'ItfInt', 'integer');
  String _decodeBool(String value) =>
      _decodePrimitive(value, 'ItfBool', 'boolean');
  String _decodeString(String value) =>
      _decodePrimitive(value, 'ItfString', 'string');

  String _decodeUnit(String value) =>
      '(() { if ($value case qnt_mbt.ItfUnit()) { return const QuintUnit(); } throw qnt_mbt.MbtProtocolException(\'Expected unit.\'); })()';

  String _encode(IrObject type, String expression, DartNames names) {
    switch (type['kind']) {
      case 'int':
        return 'qnt_mbt.ItfInt($expression)';
      case 'bool':
        return 'qnt_mbt.ItfBool($expression)';
      case 'str':
        return 'qnt_mbt.ItfString($expression)';
      case 'unit':
        return 'const qnt_mbt.ItfUnit()';
      case 'typeRef':
        final className = names.typeClasses[_text(type['id'])]!;
        return '_encode$className($expression)';
    }
    throw StateError('Unsupported validated type ${type['kind']}.');
  }

  IrObject _findType(IrObject ir, String id) =>
      _objects(ir['types']).firstWhere((type) => type['id'] == id);

  bool _referencesParam(IrObject expression, String paramId) {
    switch (expression['kind']) {
      case 'paramRef':
        return expression['id'] == paramId;
      case 'unary':
        return _referencesParam(_object(expression['operand']), paramId);
      case 'binary':
        return _referencesParam(_object(expression['left']), paramId) ||
            _referencesParam(_object(expression['right']), paramId);
      case 'if':
        return _referencesParam(_object(expression['condition']), paramId) ||
            _referencesParam(_object(expression['then']), paramId) ||
            _referencesParam(_object(expression['else']), paramId);
      case 'let':
        return _referencesParam(_object(expression['value']), paramId) ||
            _referencesParam(_object(expression['body']), paramId);
      case 'call':
        return _objects(
          expression['arguments'],
        ).any((arg) => _referencesParam(arg, paramId));
      case 'record':
        return _objects(
          expression['fields'],
        ).any((field) => _referencesParam(_object(field['value']), paramId));
      case 'field':
        return _referencesParam(_object(expression['record']), paramId);
      case 'variant':
        return _referencesParam(_object(expression['payload']), paramId);
      case 'matchVariant':
        if (_referencesParam(_object(expression['scrutinee']), paramId)) {
          return true;
        }
        return _objects(
          expression['cases'],
        ).any((item) => _referencesParam(_object(item['body']), paramId));
      default:
        return false;
    }
  }

  bool _referencesLocal(IrObject expression, String localId) {
    switch (expression['kind']) {
      case 'localRef':
        return expression['id'] == localId;
      case 'unary':
        return _referencesLocal(_object(expression['operand']), localId);
      case 'binary':
        return _referencesLocal(_object(expression['left']), localId) ||
            _referencesLocal(_object(expression['right']), localId);
      case 'if':
        return _referencesLocal(_object(expression['condition']), localId) ||
            _referencesLocal(_object(expression['then']), localId) ||
            _referencesLocal(_object(expression['else']), localId);
      case 'let':
        if (_referencesLocal(_object(expression['value']), localId)) {
          return true;
        }
        // Shadowed by an inner let with the same id.
        if (expression['id'] == localId) return false;
        return _referencesLocal(_object(expression['body']), localId);
      case 'call':
        return _objects(
          expression['arguments'],
        ).any((arg) => _referencesLocal(arg, localId));
      case 'record':
        return _objects(
          expression['fields'],
        ).any((field) => _referencesLocal(_object(field['value']), localId));
      case 'field':
        return _referencesLocal(_object(expression['record']), localId);
      case 'variant':
        return _referencesLocal(_object(expression['payload']), localId);
      case 'matchVariant':
        if (_referencesLocal(_object(expression['scrutinee']), localId)) {
          return true;
        }
        for (final matchCase in _objects(expression['cases'])) {
          if (matchCase['binding'] == localId) continue;
          if (_referencesLocal(_object(matchCase['body']), localId)) {
            return true;
          }
        }
        return false;
      default:
        return false;
    }
  }
}

String _escapeDart(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll("'", "\\'")
    .replaceAll(r'$', r'\$')
    .replaceAll('\n', '\\n')
    .replaceAll('\r', '\\r');

String _headerValue(Object? value) => (value is String ? value : '').replaceAll(
  RegExp(r'[\r\n\u2028\u2029]'),
  ' ',
);

String _text(Object? value) => value is String ? value : '';
IrObject _object(Object? value) =>
    value is Map<String, Object?> ? value : <String, Object?>{};
List<IrObject> _objects(Object? value) => value is List<Object?>
    ? value.whereType<Map<String, Object?>>().toList()
    : <IrObject>[];
