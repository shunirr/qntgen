import 'dart:convert';

import 'codegen/dart_emitter.dart';
import 'codegen/identifiers.dart';
import 'ir/ir_loader.dart';

class QuintDartGenerator {
  const QuintDartGenerator();

  Map<String, String> generateString(
    String source, {
    bool includeMbt = false,
    String? productionImport,
    bool allowUncovered = false,
  }) {
    final ir = const IrLoader().loadString(source);
    return generate(
      ir,
      includeMbt: includeMbt,
      productionImport: productionImport,
      allowUncovered: allowUncovered,
    );
  }

  Map<String, String> generate(
    IrObject ir, {
    bool includeMbt = false,
    String? productionImport,
    bool allowUncovered = false,
  }) {
    final validated = const IrLoader().loadString(jsonEncode(ir));
    final names = DartNames(validated);
    return DartEmitter(names: names).emit(
      validated,
      includeMbt: includeMbt,
      productionImport: productionImport,
      allowUncovered: allowUncovered,
    );
  }
}
