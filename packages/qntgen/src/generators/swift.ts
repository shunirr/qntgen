import { CompileError, makeDiagnostic } from "../diagnostics.js";
import type {
  IrAction,
  IrDefinition,
  IrDocument,
  IrExpression,
  IrNamedType,
  IrParameter,
  IrType,
} from "../ir/types.js";
import { validateIr } from "../validation/index.js";

export interface SwiftGenerationOptions {
  swiftModule?: string;
  allowUncovered?: boolean;
}

export interface SwiftFilesOutput {
  sourceFileName: string;
  source: string;
  testFileName: string;
  test: string;
}

const swiftKeywords = new Set([
  "associatedtype",
  "class",
  "deinit",
  "enum",
  "extension",
  "fileprivate",
  "func",
  "import",
  "init",
  "inout",
  "internal",
  "let",
  "open",
  "operator",
  "private",
  "precedencegroup",
  "protocol",
  "public",
  "rethrows",
  "static",
  "struct",
  "subscript",
  "typealias",
  "var",
  "break",
  "case",
  "continue",
  "default",
  "defer",
  "do",
  "else",
  "fallthrough",
  "for",
  "guard",
  "if",
  "in",
  "repeat",
  "return",
  "switch",
  "where",
  "while",
  "as",
  "Any",
  "catch",
  "false",
  "is",
  "nil",
  "super",
  "self",
  "Self",
  "throw",
  "throws",
  "true",
  "try",
  "async",
  "await",
  "actor",
  "some",
  "any",
  "package",
  "macro",
]);

class SwiftNames {
  readonly module: string;
  readonly moduleSnake: string;
  readonly namespace: string;
  readonly state: string;
  readonly event: string;
  readonly transition: string;
  readonly machine: string;
  readonly types = new Map<string, string>();
  readonly variantCases = new Map<string, Map<string, string>>();
  readonly definitions = new Map<string, string>();
  readonly stateFields = new Map<string, string>();
  readonly recordFields = new Map<string, Map<string, string>>();
  readonly actions = new Map<string, string>();
  readonly actionParameters = new Map<string, Map<string, string>>();
  readonly definitionParameters = new Map<string, Map<string, string>>();
  private readonly topLevel = new Map<string, string>();

  constructor(private readonly ir: IrDocument) {
    this.claimTop("Swift", "Swift standard library");
    this.module = className(ir.module);
    this.moduleSnake = snakeName(ir.module);
    this.namespace = `${this.module}Model`;
    this.state = `${this.module}State`;
    this.event = `${this.module}Event`;
    this.transition = `${this.module}Transition`;
    this.machine = `${this.module}Machine`;

    for (const generatedName of [this.state, this.event, this.transition, this.machine, "QuintUnit"]) {
      this.claimTop(generatedName, generatedName);
    }
    if (usesBinaryOp(ir, "div")) this.claimTop("qntgenDiv", "generated division helper");
    if (usesBinaryOp(ir, "mod")) this.claimTop("qntgenMod", "generated modulus helper");
    if (usesBinaryOp(ir, "pow")) this.claimTop("qntgenPow", "generated exponentiation helper");
    this.claimTop("qntgenStringEquals", "generated string equality helper");
    for (const type of ir.types) {
      const candidate = this.claimTop(className(type.name), type.name);
      this.types.set(type.id, candidate);
      if (type.kind === "variant") {
        this.variantCases.set(
          type.id,
          this.claimMembers(
            type.cases.map((variantCase) => ({ id: variantCase.tag, name: variantCase.tag })),
            `variant ${type.name}`,
          ),
        );
      }
    }
    for (const definition of ir.definitions) {
      this.definitions.set(
        definition.id,
        this.claimTop(memberName(definition.name), definition.name),
      );
    }
    const stateFields = this.claimMembers(
      ir.state.map((field) => ({ id: field.id, name: field.name })),
      "state",
    );
    for (const [id, name] of stateFields) this.stateFields.set(id, name);
    for (const type of ir.types) {
      if (type.kind === "record") {
        this.recordFields.set(type.id, this.claimMembers(
          type.fields.map((field) => ({ id: field.name, name: field.name })),
          `record ${type.name}`,
        ));
      }
    }
    const actionNames = this.claimMembers(
      ir.actions.map((action) => ({ id: action.id, name: action.name })),
      "events",
    );
    for (const action of ir.actions) {
      this.actions.set(action.id, actionNames.get(action.id)!);
      this.actionParameters.set(
        action.id,
        this.claimParameters(action.parameters, `action ${action.name}`),
      );
    }
    for (const definition of ir.definitions) {
      if (definition.kind === "def") {
        this.definitionParameters.set(
          definition.id,
          this.claimParameters(definition.parameters, `definition ${definition.name}`),
        );
      }
    }
  }

  type(type: IrType): string {
    switch (type.kind) {
      case "int":
        return "BigInt";
      case "bool":
        return "Bool";
      case "str":
        return "String";
      case "unit":
        return this.qualified("QuintUnit");
      case "typeRef":
        return this.qualified(this.types.get(type.id)!);
    }
  }

  qualified(name: string): string {
    return `${this.namespace}.${name}`;
  }

  private claimTop(candidate: string, original: string): string {
    const previous = this.topLevel.get(candidate);
    if (previous !== undefined) {
      throw new CompileError(
        makeDiagnostic(
          "E_SWIFT_IDENTIFIER_COLLISION",
          `Swift identifiers "${previous}" and "${original}" both become "${candidate}".`,
          { module: this.ir.module },
        ),
      );
    }
    this.topLevel.set(candidate, original);
    return candidate;
  }

  private claimParameters(
    parameters: IrParameter[],
    scope: string,
  ): Map<string, string> {
    const claimed = new Map<string, string>();
    const originals = new Map<string, string>();
    for (const parameter of parameters) {
      const candidate = memberName(parameter.name);
      const previous = originals.get(candidate);
      if (previous !== undefined) {
        throw new CompileError(
          makeDiagnostic(
            "E_SWIFT_IDENTIFIER_COLLISION",
            `Swift identifiers "${previous}" and "${parameter.name}" both become "${candidate}" in ${scope}.`,
            { module: this.ir.module },
          ),
        );
      }
      originals.set(candidate, parameter.name);
      claimed.set(parameter.id, candidate);
    }
    return claimed;
  }

  private claimMembers(items: Array<{ id: string; name: string }>, scope: string): Map<string, string> {
    const claimed = new Map<string, string>();
    const originals = new Map<string, string>();
    for (const item of items) {
      const candidate = memberName(item.name);
      const previous = originals.get(candidate);
      if (previous !== undefined) {
        throw this.collision(previous, item.name, candidate, scope);
      }
      originals.set(candidate, item.name);
      claimed.set(item.id, candidate);
    }
    return claimed;
  }

  private collision(previous: string, original: string, candidate: string, scope: string): CompileError {
    return new CompileError(
      makeDiagnostic(
        "E_SWIFT_IDENTIFIER_COLLISION",
        `Swift identifiers "${previous}" and "${original}" both become "${candidate}" in ${scope}.`,
        { module: this.ir.module },
      ),
    );
  }
}

export function generateSwiftFiles(
  ir: IrDocument,
  options: SwiftGenerationOptions = {},
): SwiftFilesOutput {
  const validated = validateIr(ir);
  const names = new SwiftNames(validated);
  const swiftModule = options.swiftModule ?? names.module;
  if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(swiftModule) || swiftKeywords.has(swiftModule)) {
    throw new CompileError(
      makeDiagnostic(
        "E_SWIFT_MODULE_NAME",
        `Swift module name "${swiftModule}" is not a valid Swift identifier.`,
        { module: validated.module },
      ),
    );
  }
  return {
    sourceFileName: `${names.moduleSnake}.swift`,
    source: new SwiftEmitter(validated, names).emit(),
    testFileName: `${names.moduleSnake}_mbt_tests.swift`,
    test: emitMbtTests(validated, names, swiftModule, options.allowUncovered ?? false),
  };
}

class SwiftEmitter {
  constructor(
    private readonly ir: IrDocument,
    private readonly names: SwiftNames,
  ) {}

  emit(): string {
    const out: string[] = [];
    out.push("public struct QuintUnit: Swift.Hashable, Swift.Sendable {", "  public init() {}", "}", "");
    for (const type of this.ir.types) {
      out.push(this.emitType(type), "");
    }
    for (const definition of this.ir.definitions) {
      out.push(this.emitDefinition(definition), "");
    }
    out.push(this.emitState(), "", this.emitEvent(), "", this.emitTransition(), "", this.emitMachine());
    if (usesBinaryOp(this.ir, "div")) {
      out.push(
        "",
        "private static func qntgenDiv(_ left: BigInt, _ right: BigInt) -> BigInt {",
        '  precondition(right != BigInt(0), "Quint division by zero")',
        "  return left / right",
        "}",
      );
    }
    if (usesBinaryOp(this.ir, "mod")) {
      out.push(
        "",
        "private static func qntgenMod(_ left: BigInt, _ right: BigInt) -> BigInt {",
        '  precondition(right != BigInt(0), "Quint modulus by zero")',
        "  return left % right",
        "}",
      );
    }
    if (usesBinaryOp(this.ir, "pow")) {
      out.push(
        "",
        "private static func qntgenPow(_ base: BigInt, _ exponent: BigInt) -> BigInt {",
        '  precondition(exponent >= BigInt(0), "Quint exponentiation requires a non-negative exponent")',
        '  precondition(base != BigInt(0) || exponent != BigInt(0), "Quint 0^0 is undefined")',
        "  var result = BigInt(1)",
        "  var factor = base",
        "  var remaining = exponent",
        "  let two = BigInt(2)",
        "  while remaining > BigInt(0) {",
        "    if remaining % two != BigInt(0) { result *= factor }",
        "    remaining /= two",
        "    if remaining > BigInt(0) { factor *= factor }",
        "  }",
        "  return result",
        "}",
      );
    }
    out.push(
      "",
      "private static func qntgenStringEquals(_ left: String, _ right: String) -> Bool {",
      "  return left.utf8.elementsEqual(right.utf8)",
      "}",
    );
    const body = out.join("\n").split("\n").map((line) => line.length === 0 ? "" : `  ${line}`).join("\n");
    return `${this.header()}\nimport BigInt\n\npublic enum ${this.names.namespace} {\n${body}\n}\n`;
  }

  private header(): string {
    const source = this.ir.source;
    return [
      "// GENERATED CODE - DO NOT MODIFY BY HAND.",
      `// mainFile: ${headerValue(source.mainFile)}`,
      `// quintVersion: ${headerValue(source.quintVersion)}`,
      `// irVersion: ${headerValue(this.ir.irVersion)}`,
      `// generatorVersion: ${headerValue(source.generatorVersion)}`,
      `// fingerprint: ${headerValue(source.fingerprint)}`,
    ].join("\n");
  }

  private emitType(type: IrNamedType): string {
    const name = this.names.types.get(type.id)!;
    if (type.kind === "record") {
      const lines = [`public struct ${name}: Swift.Hashable, Swift.Sendable {`];
      for (const field of type.fields) {
        lines.push(`  public let ${this.recordField(type.id, field.name)}: ${this.names.type(field.type)}`);
      }
      const params = type.fields
        .map((field) => `${this.recordField(type.id, field.name)}: ${this.names.type(field.type)}`)
        .join(", ");
      lines.push(`  public init(${params}) {`);
      for (const field of type.fields) {
        const fieldName = this.recordField(type.id, field.name);
        lines.push(`    self.${fieldName} = ${fieldName}`);
      }
      lines.push("  }", "", `  public static func == (lhs: ${name}, rhs: ${name}) -> Bool {`);
      const comparisons = type.fields.map((field) =>
        this.valueEquality(
          field.type,
          `lhs.${this.recordField(type.id, field.name)}`,
          `rhs.${this.recordField(type.id, field.name)}`,
        ),
      );
      lines.push(`    return ${comparisons.length === 0 ? "true" : comparisons.join(" && ")}`, "  }", "", "  public func hash(into hasher: inout Swift.Hasher) {");
      for (const field of type.fields) {
        lines.push(`    ${this.hashStatement(field.type, `self.${this.recordField(type.id, field.name)}`)}`);
      }
      lines.push("  }", "}");
      return lines.join("\n");
    }
    const cases = type.cases.map((variantCase) => {
      const caseName = this.variantCase(type.id, variantCase.tag);
      return variantCase.payload.kind === "unit"
        ? `  case ${caseName}`
        : `  case ${caseName}(${this.names.type(variantCase.payload)})`;
    });
    const lines = [
      `public enum ${name}: Swift.Hashable, Swift.Sendable {`,
      ...cases,
      "",
      `  public static func == (lhs: ${name}, rhs: ${name}) -> Bool {`,
      "    switch (lhs, rhs) {",
    ];
    type.cases.forEach((variantCase, index) => {
      const caseName = this.variantCase(type.id, variantCase.tag);
      if (variantCase.payload.kind === "unit") {
        lines.push(`    case (.${caseName}, .${caseName}): return true`);
      } else {
        const left = `_qntgenLeft${index}`;
        const right = `_qntgenRight${index}`;
        lines.push(
          `    case (.${caseName}(let ${left}), .${caseName}(let ${right})):`,
          `      return ${this.valueEquality(variantCase.payload, left, right)}`,
        );
      }
    });
    lines.push("    default: return false", "    }", "  }", "", "  public func hash(into hasher: inout Swift.Hasher) {", "    switch self {");
    type.cases.forEach((variantCase, index) => {
      const caseName = this.variantCase(type.id, variantCase.tag);
      if (variantCase.payload.kind === "unit") {
        lines.push(`    case .${caseName}:`, `      hasher.combine(${index})`);
      } else {
        const binding = `_qntgenHash${index}`;
        lines.push(
          `    case .${caseName}(let ${binding}):`,
          `      hasher.combine(${index})`,
          `      ${this.hashStatement(variantCase.payload, binding)}`,
        );
      }
    });
    lines.push("    }", "  }", "}");
    return lines.join("\n");
  }

  private hashStatement(type: IrType, expression: string): string {
    return type.kind === "str"
      ? `hasher.combine(Swift.Array(${expression}.utf8))`
      : `hasher.combine(${expression})`;
  }

  private emitDefinition(definition: IrDefinition): string {
    const name = this.names.definitions.get(definition.id)!;
    if (definition.kind === "val") {
      return `public static let ${name}: ${this.names.type(definition.type)} = ${this.expression(definition.value)}`;
    }
    const parameters = definition.parameters
      .map((parameter) => `_ ${this.definitionParameter(definition.id, parameter.id)}: ${this.names.type(parameter.type)}`)
      .join(", ");
    return [
      `public static func ${name}(${parameters}) -> ${this.names.type(definition.returnType)} {`,
      `  return ${this.expression(definition.body, { definitionId: definition.id })}`,
      "}",
    ].join("\n");
  }

  private emitState(): string {
    const lines = [`public struct ${this.names.state}: Swift.Hashable, Swift.Sendable {`];
    for (const field of this.ir.state) {
      lines.push(`  public let ${this.stateField(field.id)}: ${this.names.type(field.type)}`);
    }
    const params = this.ir.state
      .map((field) => `${this.stateField(field.id)}: ${this.names.type(field.type)}`)
      .join(", ");
    lines.push(`  public init(${params}) {`);
    for (const field of this.ir.state) {
      const name = this.stateField(field.id);
      lines.push(`    self.${name} = ${name}`);
    }
    lines.push("  }", "", `  public static func == (lhs: ${this.names.qualified(this.names.state)}, rhs: ${this.names.qualified(this.names.state)}) -> Bool {`);
    const comparisons = this.ir.state.map((field) =>
      this.valueEquality(
        field.type,
        `lhs.${this.stateField(field.id)}`,
        `rhs.${this.stateField(field.id)}`,
      ),
    );
    lines.push(`    return ${comparisons.length === 0 ? "true" : comparisons.join(" && ")}`, "  }", "", "  public func hash(into hasher: inout Swift.Hasher) {");
    for (const field of this.ir.state) {
      lines.push(`    ${this.hashStatement(field.type, `self.${this.stateField(field.id)}`)}`);
    }
    lines.push("  }", "}");
    return lines.join("\n");
  }

  private emitEvent(): string {
    const lines = [`public enum ${this.names.event}: Swift.Hashable, Swift.Sendable {`];
    for (const action of this.ir.actions) {
      const caseName = this.actionName(action.id);
      if (action.parameters.length === 0) {
        lines.push(`  case ${caseName}`);
      } else {
        const parameters = action.parameters
          .map((parameter) => `${this.actionParameter(action.id, parameter.id)}: ${this.names.type(parameter.type)}`)
          .join(", ");
        lines.push(`  case ${caseName}(${parameters})`);
      }
    }
    lines.push("", `  public static func == (lhs: ${this.names.event}, rhs: ${this.names.event}) -> Bool {`, "    switch (lhs, rhs) {");
    for (const action of this.ir.actions) {
      const caseName = this.actionName(action.id);
      if (action.parameters.length === 0) {
        lines.push(`    case (.${caseName}, .${caseName}): return true`);
        continue;
      }
      const leftBindings = action.parameters.map((_, index) => `_qntgenLeft${index}`);
      const rightBindings = action.parameters.map((_, index) => `_qntgenRight${index}`);
      lines.push(
        `    case (.${caseName}(${leftBindings.map((name) => `let ${name}`).join(", ")}), .${caseName}(${rightBindings.map((name) => `let ${name}`).join(", ")})):`,
        `      return ${action.parameters.map((parameter, index) => this.valueEquality(parameter.type, leftBindings[index]!, rightBindings[index]!)).join(" && ")}`,
      );
    }
    lines.push("    default: return false", "    }", "  }", "", "  public func hash(into hasher: inout Swift.Hasher) {", "    switch self {");
    this.ir.actions.forEach((action, index) => {
      const caseName = this.actionName(action.id);
      if (action.parameters.length === 0) {
        lines.push(`    case .${caseName}:`, `      hasher.combine(${index})`);
        return;
      }
      const bindings = action.parameters.map((_, parameterIndex) => `_qntgenHash${parameterIndex}`);
      lines.push(
        `    case .${caseName}(${bindings.map((name) => `let ${name}`).join(", ")}):`,
        `      hasher.combine(${index})`,
        ...action.parameters.map((parameter, parameterIndex) =>
          `      ${this.hashStatement(parameter.type, bindings[parameterIndex]!)}`,
        ),
      );
    });
    lines.push("    }", "  }", "}");
    return lines.join("\n");
  }

  private emitTransition(): string {
    return [
      `public enum ${this.names.transition}: Swift.Hashable, Swift.Sendable {`,
      `  case applied(${this.names.qualified(this.names.state)})`,
      "  case rejected",
      "}",
    ].join("\n");
  }

  private emitMachine(): string {
    const lines = [
      `public struct ${this.names.machine}: Swift.Hashable, Swift.Sendable {`,
      "  public init() {}",
      `  public func initial() -> ${this.names.qualified(this.names.state)} {`,
      `    return ${this.stateValue(this.ir.initial)}`,
      "  }",
      `  public func reduce(_ state: ${this.names.qualified(this.names.state)}, _ event: ${this.names.qualified(this.names.event)}) -> ${this.names.qualified(this.names.transition)} {`,
      "    switch event {",
    ];
    for (const action of this.ir.actions) {
      lines.push(...this.emitActionCase(action));
    }
    lines.push("    }", "  }", "}");
    return lines.join("\n");
  }

  private emitActionCase(action: IrAction): string[] {
    const actionName = this.actionName(action.id);
    const guardIsFalse = action.guard.kind === "boolean" && !action.guard.value;
    const bindings = new Map<string, string>();
    const patterns = action.parameters.map((parameter, index) => {
      const used = !guardIsFalse &&
        (referencesParameter(action.guard, parameter.id) ||
          action.updates.some((update) => referencesParameter(update.value, parameter.id)));
      if (!used) return `${this.actionParameter(action.id, parameter.id)}: _`;
      const binding = `_qntgenParameter${index}`;
      bindings.set(parameter.id, binding);
      return `${this.actionParameter(action.id, parameter.id)}: let ${binding}`;
    });
    const casePattern = action.parameters.length === 0
      ? `.${actionName}`
      : `.${actionName}(${patterns.join(", ")})`;
    const lines = [`    case ${casePattern}:`];
    if (guardIsFalse) {
      lines.push(`      return .rejected`);
      return lines;
    }
    if (!(action.guard.kind === "boolean" && action.guard.value)) {
      const guard = this.expression(action.guard, {
        stateRef: "state",
        actionId: action.id,
        paramBindings: bindings,
      });
      lines.push(`      if !(${guard}) { return .rejected }`);
    }
    lines.push(`      return .applied(${this.stateValue(action.updates, { stateRef: "state", actionId: action.id, paramBindings: bindings })})`);
    return lines;
  }

  private stateValue(
    assignments: IrDocument["initial"] | IrAction["updates"],
    context: ExpressionContext = {},
  ): string {
    const values = new Map(assignments.map((assignment) => [assignment.fieldId, assignment.value]));
    const args = this.ir.state.map((field) => {
      const value = values.get(field.id)!;
      return `${this.stateField(field.id)}: ${this.expression(value, context)}`;
    });
    return `${this.names.qualified(this.names.state)}(${args.join(", ")})`;
  }

  private expression(expression: IrExpression, context: ExpressionContext = {}): string {
    switch (expression.kind) {
      case "integer":
        return `BigInt(${swiftString(expression.value)})`;
      case "boolean":
        return expression.value ? "true" : "false";
      case "string":
        return swiftString(expression.value);
      case "unit":
        return `${this.names.namespace}.QuintUnit()`;
      case "stateRef":
        return `${context.stateRef ?? "state"}.${this.stateField(expression.id)}`;
      case "paramRef":
        if (context.actionId !== undefined) {
          return context.paramBindings?.get(expression.id) ?? this.actionParameter(context.actionId, expression.id);
        }
        return this.definitionParameter(context.definitionId!, expression.id);
      case "localRef":
        return context.locals?.get(expression.id) ?? memberName(expression.id);
      case "defRef":
        return `${this.names.namespace}.${this.names.definitions.get(expression.id)!}`;
      case "unary": {
        const operand = this.expression(expression.operand, context);
        return expression.op === "neg" ? `-(${operand})` : `!(${operand})`;
      }
      case "binary": {
        const left = this.expression(expression.left, context);
        const right = this.expression(expression.right, context);
        switch (expression.op) {
          case "add": return `(${left} + ${right})`;
          case "sub": return `(${left} - ${right})`;
          case "mul": return `(${left} * ${right})`;
          case "div": return `${this.names.namespace}.qntgenDiv(${left}, ${right})`;
          case "mod": return `${this.names.namespace}.qntgenMod(${left}, ${right})`;
          case "pow": return `${this.names.namespace}.qntgenPow(${left}, ${right})`;
          case "eq": return this.valueEquality(expression.left.type, left, right);
          case "neq": return `!(${this.valueEquality(expression.left.type, left, right)})`;
          case "lt": return `(${left} < ${right})`;
          case "lte": return `(${left} <= ${right})`;
          case "gt": return `(${left} > ${right})`;
          case "gte": return `(${left} >= ${right})`;
          case "and": return `(${left} && ${right})`;
          case "or": return `(${left} || ${right})`;
          case "implies": return `(!(${left}) || (${right}))`;
          case "iff": return `(${left} == ${right})`;
        }
      }
      case "if":
        return `(${this.expression(expression.condition, context)} ? ${this.expression(expression.then, context)} : ${this.expression(expression.else, context)})`;
      case "let": {
        const local = `_qntgenLocal${context.counter?.value ?? 0}`;
        const counter = context.counter ?? { value: 0 };
        counter.value += 1;
        const value = this.expression(expression.value, { ...context, counter });
        const usesLocal = referencesLocal(expression.body, expression.id);
        const locals = new Map(context.locals);
        if (usesLocal) locals.set(expression.id, local);
        const body = this.expression(expression.body, { ...context, locals, counter });
        const valueType = this.names.type(expression.value.type);
        if (usesLocal) {
          return `({ () -> ${this.names.type(expression.type)} in let ${local}: ${valueType} = ${value}; return ${body} })()`;
        }
        return `({ () -> ${this.names.type(expression.type)} in _ = ${value}; return ${body} })()`;
      }
      case "call": {
        const name = this.names.definitions.get(expression.definitionId)!;
        return `${this.names.namespace}.${name}(${expression.arguments.map((arg) => this.expression(arg, context)).join(", ")})`;
      }
      case "record": {
        const type = this.findType(typeReferenceId(expression.type));
        if (type.kind !== "record") throw new Error("Validated record type has a non-record declaration.");
        const args = expression.fields.map((field) => `${this.recordField(type.id, field.name)}: ${this.expression(field.value, context)}`);
        return `${this.names.qualified(this.names.types.get(type.id)!)}(${args.join(", ")})`;
      }
      case "field": {
        const type = this.findType(expression.record.type.kind === "typeRef" ? expression.record.type.id : "");
        if (type.kind !== "record") throw new Error("Validated field expression has a non-record type.");
        return `${this.expression(expression.record, context)}.${this.recordField(type.id, expression.name)}`;
      }
      case "variant": {
        const type = this.findType(typeReferenceId(expression.type));
        if (type.kind !== "variant") throw new Error("Validated variant expression has a non-variant type.");
        const variantCase = type.cases.find((candidate) => candidate.tag === expression.tag)!;
        const caseName = this.variantCase(type.id, expression.tag);
        return variantCase.payload.kind === "unit"
          ? `.${caseName}`
          : `.${caseName}(${this.expression(expression.payload, context)})`;
      }
      case "matchVariant":
        return this.matchExpression(expression, context);
    }
  }

  private matchExpression(
    expression: Extract<IrExpression, { kind: "matchVariant" }>,
    context: ExpressionContext,
  ): string {
    const type = this.findType(expression.scrutinee.type.kind === "typeRef" ? expression.scrutinee.type.id : "");
    if (type.kind !== "variant") throw new Error("Validated match expression has a non-variant type.");
    const counter = context.counter ?? { value: 0 };
    const scrutinee = `_qntgenMatch${counter.value++}`;
    const lines = [
      `({ () -> ${this.names.type(expression.type)} in`,
      `  let ${scrutinee} = ${this.expression(expression.scrutinee, { ...context, counter })}`,
      `  switch ${scrutinee} {`,
    ];
    for (const matchCase of expression.cases) {
      if (matchCase.tag === "_") {
        lines.push("  case _:");
        lines.push(`    return ${this.expression(matchCase.body, { ...context, counter })}`);
        continue;
      }
      const variantCase = type.cases.find((candidate) => candidate.tag === matchCase.tag)!;
      const caseName = this.variantCase(type.id, matchCase.tag);
      const locals = new Map(context.locals);
      let pattern = `.${caseName}`;
      if (variantCase.payload.kind !== "unit") {
        const binding = matchCase.binding;
        if (binding !== undefined && referencesLocal(matchCase.body, binding)) {
          const local = `_qntgenPayload${counter.value++}`;
          locals.set(binding, local);
          pattern += `(let ${local})`;
        } else {
          pattern += "(_)";
        }
      } else if (matchCase.binding !== undefined && referencesLocal(matchCase.body, matchCase.binding)) {
        locals.set(matchCase.binding, `${this.names.namespace}.QuintUnit()`);
      }
      lines.push(`  case ${pattern}:`);
      lines.push(`    return ${this.expression(matchCase.body, { ...context, locals, counter })}`);
    }
    lines.push("  }", "})()");
    return lines.join("\n");
  }

  private findType(id: string): IrNamedType {
    const type = this.ir.types.find((candidate) => candidate.id === id);
    if (type === undefined) throw new Error(`Missing validated type ${id}.`);
    return type;
  }

  private valueEquality(type: IrType, left: string, right: string): string {
    return type.kind === "str" ? `${this.names.namespace}.qntgenStringEquals(${left}, ${right})` : `(${left} == ${right})`;
  }

  private stateField(id: string): string {
    return this.names.stateFields.get(id)!;
  }

  private recordField(typeId: string, sourceName: string): string {
    return this.names.recordFields.get(typeId)!.get(sourceName)!;
  }

  private variantCase(typeId: string, tag: string): string {
    return this.names.variantCases.get(typeId)!.get(tag)!;
  }

  private actionName(id: string): string {
    return this.names.actions.get(id)!;
  }

  private actionParameter(actionId: string, parameterId: string): string {
    return this.names.actionParameters.get(actionId)!.get(parameterId)!;
  }

  private definitionParameter(definitionId: string, parameterId: string): string {
    return this.names.definitionParameters.get(definitionId)!.get(parameterId)!;
  }
}

interface ExpressionContext {
  stateRef?: string;
  actionId?: string;
  definitionId?: string;
  paramBindings?: Map<string, string>;
  locals?: Map<string, string>;
  counter?: { value: number };
}

function emitMbtTests(
  ir: IrDocument,
  names: SwiftNames,
  swiftModule: string,
  allowUncovered: boolean,
): string {
  return new SwiftMbtEmitter(ir, names, swiftModule, allowUncovered).emit();
}

// JSONSerialization validates the syntax but discards duplicate object members.
function emitUniqueKeyValidator(): string[] {
  return `// Foundation accepts repeated keys. Scan the validated UTF-8 JSON before replay.
private func validateUniqueKeys(in data: Data) throws {
  var objects: [Set<String>] = []
  var cursor = data.startIndex
  while cursor < data.endIndex {
    let byte = data[cursor]
    let start = cursor
    cursor += 1
    switch byte {
    case 123: objects.append([])
    case 125: objects.removeLast()
    case 34:
      while cursor < data.endIndex {
        let character = data[cursor]
        cursor += 1
        if character == 34 { break }
        if character == 92 { cursor += 1 }
      }
      let end = cursor
      while cursor < data.endIndex, [9, 10, 13, 32].contains(data[cursor]) { cursor += 1 }
      if cursor < data.endIndex, data[cursor] == 58 {
        let key = try JSONDecoder().decode(String.self, from: data[start..<end])
        guard objects[objects.count - 1].insert(key).inserted else { throw QntgenMbtError("Duplicate ITF object key") }
      }
    default: break
    }
  }
}
`.split("\n");
}

class SwiftMbtEmitter {
  constructor(
    private readonly ir: IrDocument,
    private readonly names: SwiftNames,
    private readonly swiftModule: string,
    private readonly allowUncovered: boolean,
  ) {}

  emit(): string {
    const lines = [
      "import Foundation",
      "import BigInt",
      "import XCTest",
      "import CoreFoundation",
      `@testable import ${this.swiftModule}`,
      "",
      `final class ${this.names.module}MBTTests: XCTestCase {`,
      "  func testOfficialQuintTracesConform() throws {",
      `    let specificDirectory = ProcessInfo.processInfo.environment[${swiftString(`QUINT_MBT_TRACE_DIR_${this.names.moduleSnake.toUpperCase()}`)}]`,
      '    guard let directory = specificDirectory ?? ProcessInfo.processInfo.environment["QUINT_MBT_TRACE_DIR"], !directory.isEmpty else {',
      `      throw XCTSkip("Set QUINT_MBT_TRACE_DIR_${this.names.moduleSnake.toUpperCase()} or QUINT_MBT_TRACE_DIR to replay official Quint traces.")`,
      "    }",
      `    try replayOfficialTraces(in: URL(fileURLWithPath: directory), machine: ${this.names.qualified(this.names.machine)}())`,
      "  }",
      "}",
      "",
      `private func replayOfficialTraces(in directory: URL, machine: ${this.names.qualified(this.names.machine)}) throws {`,
      "  let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])",
      '    .filter { url in',
      '      guard url.pathExtension == "json" else { return false }',
      '      let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])',
      '      return properties.isRegularFile == true && properties.isSymbolicLink != true',
      '    }',
      "    .sorted { $0.lastPathComponent < $1.lastPathComponent }",
      '  guard !entries.isEmpty else { throw QntgenMbtError("No Quint trace JSON files were found in \\(directory.path)") }',
      `  let allowUncovered = ${this.allowUncovered ? "true" : "false"} || ProcessInfo.processInfo.environment["QUINT_MBT_ALLOW_UNCOVERED"] == "true"`,
      "  var coveredActions = Set<String>()",
      "  for file in entries {",
      "    let data = try Data(contentsOf: file)",
      '    guard String(data: data, encoding: .utf8) != nil, !data.contains(0) else { throw QntgenMbtError("Expected UTF-8 ITF JSON") }',
      "    let raw = try JSONSerialization.jsonObject(with: data)",
      "    try validateUniqueKeys(in: data)",
      "    guard let trace = raw as? [String: Any],",
      '      Set(trace.keys) == Set(["#meta", "vars", "states"]),',
      '      let meta = trace["#meta"] as? [String: Any], meta["format"] as? String == "ITF",',
      '      meta["seed"] == nil || meta["seed"] is String,',
      '      let vars = trace["vars"] as? [String],',
      '      vars.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("#") }),',
      '      let rawStates = trace["states"] as? [[String: Any]], !rawStates.isEmpty else {',
      '      throw QntgenMbtError("Malformed ITF trace: \\(file.lastPathComponent)")',
      "    }",
      `    guard Set(vars).subtracting(["mbt::actionTaken", "mbt::nondetPicks"]) == Set([${this.ir.state.map((field) => swiftString(field.traceKey)).join(", ")}]) else {`,
      '      throw QntgenMbtError("ITF vars do not match the generated model")',
      "    }",
      "    for (index, state) in rawStates.enumerated() {",
      "      try validateStateMetadata(state, index: index)",
      "    }",
      '    guard rawStates[0]["mbt::actionTaken"] as? String == "init" else {',
      '      throw QntgenMbtError("The first ITF state is not marked as init in \\(file.lastPathComponent)")',
      "    }",
      `    var state = try decode${this.names.state}(rawStates[0])`,
      '    guard state == machine.initial() else { throw QntgenMbtError("Initial state mismatch in \\(file.lastPathComponent)") }',
      "    for index in 1..<rawStates.count {",
      "      let rawState = rawStates[index]",
      '      guard let actionName = rawState["mbt::actionTaken"] as? String else {',
      '        throw QntgenMbtError("Missing mbt::actionTaken in \\(file.lastPathComponent) at step \\(index)")',
      "      }",
      '      guard let picks = rawState["mbt::nondetPicks"] as? [String: Any] else {',
      '        throw QntgenMbtError("Missing mbt::nondetPicks in \\(file.lastPathComponent) at step \\(index)")',
      "      }",
      `      let event = try decode${this.names.event}(actionName, picks: picks)`,
      "      switch machine.reduce(state, event) {",
      "      case .applied(let next):",
      `        let expected = try decode${this.names.state}(rawState)`,
      '        guard next == expected else { throw QntgenMbtError("State mismatch in \\(file.lastPathComponent) at step \\(index): expected \\(expected), actual \\(next)") }',
      "        state = next",
      "      case .rejected:",
      '        throw QntgenMbtError("Generated implementation rejected Quint action \\(actionName) in \\(file.lastPathComponent) at step \\(index)")',
      "      }",
      "      coveredActions.insert(actionName)",
      "    }",
      "  }",
      '  guard !coveredActions.isEmpty else { throw QntgenMbtError("Quint traces did not replay any steps") }',
      "  if !allowUncovered {",
      `    let expectedActions: Set<String> = [${this.ir.actions.map((action) => swiftString(action.trace.actionName)).join(", ")}]`,
      '    guard expectedActions.isSubset(of: coveredActions) else { throw QntgenMbtError("Quint traces did not cover all actions: \\(expectedActions.subtracting(coveredActions).sorted().joined(separator: ", "))") }',
      "  }",
      "}",
      "",
      "private struct QntgenMbtError: Error, CustomStringConvertible {",
      "  let description: String",
      "  init(_ description: String) { self.description = description }",
      "}",
      "",
      ...emitUniqueKeyValidator(),
      ...this.emitValueDecoders(),
      ...this.emitStateDecoder(),
      ...this.emitEventDecoder(),
    ];
    return `${lines.join("\n")}\n`;
  }

  private emitValueDecoders(): string[] {
    const lines = [
      "private func decodeBigInt(_ raw: Any) throws -> BigInt {",
      '  guard let object = raw as? [String: Any], object.count == 1, let value = object["#bigint"] as? String, let integer = BigInt(value), String(integer) == value else {',
      '    throw QntgenMbtError("Expected ITF arbitrary-precision integer")',
      "  }",
      "  return integer",
      "}",
      "",
      "private func decodeBool(_ raw: Any) throws -> Bool {",
      "  guard let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID(), let value = raw as? Bool else { throw QntgenMbtError(\"Expected ITF boolean\") }",
      "  return value",
      "}",
      "",
      "private func decodeString(_ raw: Any) throws -> String {",
      "  guard let value = raw as? String else { throw QntgenMbtError(\"Expected ITF string\") }",
      "  return value",
      "}",
      "",
      `private func decodeUnit(_ raw: Any) throws -> ${this.names.qualified("QuintUnit")} {`,
      '  guard let object = raw as? [String: Any], object.count == 1, let tuple = object["#tup"] as? [Any], tuple.isEmpty else {',
      '    throw QntgenMbtError("Expected ITF unit")',
      "  }",
      `  return ${this.names.qualified("QuintUnit")}()`,
      "}",
      "",
      "private func validateStateMetadata(_ state: [String: Any], index: Int) throws {",
      '  if let raw = state["#meta"] {',
      '    guard let meta = raw as? [String: Any] else { throw QntgenMbtError("Expected state metadata object") }',
      '    if let position = meta["index"] {',
      '      guard let number = position as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), !["d", "f"].contains(String(cString: number.objCType)), position as? Int == index else { throw QntgenMbtError("Invalid state metadata index") }',
      "    }",
      "  }",
      '  guard let picks = state["mbt::nondetPicks"] as? [String: Any] else { throw QntgenMbtError("Missing mbt::nondetPicks") }',
      "  for (key, raw) in picks {",
      '    guard !key.isEmpty, let option = raw as? [String: Any], option.count == 2, let value = option["value"] else { throw QntgenMbtError("Malformed nondeterministic pick") }',
      '    switch option["tag"] as? String {',
      '    case "Some": try validateItfValue(value)',
      '    case "None": _ = try decodeUnit(value)',
      '    default: throw QntgenMbtError("Invalid pick tag")',
      "    }",
      "  }",
      "}",
      "",
      "private func validateItfValue(_ raw: Any) throws {",
      "  if raw is String { return }",
      "  guard let object = raw as? [String: Any] else { _ = try decodeBool(raw); return }",
      '  if object["#bigint"] != nil { _ = try decodeBigInt(raw); return }',
      '  if object["#tup"] != nil { _ = try decodeUnit(raw); return }',
      '  if let tag = object["tag"] {',
      '    guard let name = tag as? String, !name.isEmpty, object.count == 2, let value = object["value"] else { throw QntgenMbtError("Malformed ITF variant") }',
      "    try validateItfValue(value)",
      "    return",
      "  }",
      '  guard !object.isEmpty, object.keys.allSatisfy({ !$0.isEmpty && !$0.hasPrefix("#") }) else { throw QntgenMbtError("Malformed ITF record") }',
      "  for value in object.values { try validateItfValue(value) }",
      "}",
      "",
      "private func requireSomePick(_ raw: Any?, key: String) throws -> Any {",
      '  guard let object = raw as? [String: Any], Set(object.keys) == Set(["tag", "value"]), object["tag"] as? String == "Some", let value = object["value"] else {',
      '    throw QntgenMbtError("Expected a bound Some value for Quint nondeterministic pick \\(key)")',
      "  }",
      "  return value",
      "}",
      "",
    ];
    for (const type of this.ir.types) {
      if (type.kind === "record") lines.push(...this.emitRecordDecoder(type), "");
      else lines.push(...this.emitVariantDecoder(type), "");
    }
    return lines;
  }

  private emitRecordDecoder(type: Extract<IrNamedType, { kind: "record" }>): string[] {
    const typeName = this.names.types.get(type.id)!;
    const fields = type.fields.map((field) => swiftString(field.name)).join(", ");
    const lines = [
      `private func decode${typeName}(_ raw: Any) throws -> ${this.names.qualified(typeName)} {`,
      '  guard let object = raw as? [String: Any], Set(object.keys) == Set([' + fields + "]) else {",
      `    throw QntgenMbtError(${swiftString(`Expected record ${type.name} with exact fields`)})`,
      "  }",
    ];
    const args = type.fields.map((field) => {
      const fieldName = this.names.recordFields.get(type.id)!.get(field.name)!;
      const decoder = this.decoder(field.type);
      return `${fieldName}: try ${decoder}(object[${swiftString(field.name)}]!)`;
    });
    lines.push(`  return ${this.names.qualified(typeName)}(${args.join(", ")})`, "}");
    return lines;
  }

  private emitVariantDecoder(type: Extract<IrNamedType, { kind: "variant" }>): string[] {
    const typeName = this.names.types.get(type.id)!;
    const lines = [
      `private func decode${typeName}(_ raw: Any) throws -> ${this.names.qualified(typeName)} {`,
      '  guard let object = raw as? [String: Any], object.count == 2, let tag = object["tag"] as? String, let payload = object["value"] else {',
      '    throw QntgenMbtError("Expected ITF variant")',
      "  }",
      "  switch tag {",
    ];
    for (const variantCase of type.cases) {
      const caseName = this.names.variantCases.get(type.id)!.get(variantCase.tag)!;
      const value = variantCase.payload.kind === "unit"
        ? `_ = try decodeUnit(payload); return .${caseName}`
        : `return .${caseName}(try ${this.decoder(variantCase.payload)}(payload))`;
      lines.push(`  case ${swiftString(variantCase.tag)}:`, `    ${value}`);
    }
    lines.push(
      '  default: throw QntgenMbtError("Unknown ITF variant tag: \\(tag)")',
      "  }",
      "}",
    );
    return lines;
  }

  private emitStateDecoder(): string[] {
    const lines = [
      `private func decode${this.names.state}(_ raw: [String: Any]) throws -> ${this.names.qualified(this.names.state)} {`,
      `  guard Set(raw.keys).subtracting(["#meta", "mbt::actionTaken", "mbt::nondetPicks"]) == Set([${this.ir.state.map((field) => swiftString(field.traceKey)).join(", ")}]) else {`,
      '    throw QntgenMbtError("ITF state fields do not match the generated model")',
      "  }",
    ];
    const fields = this.ir.state.map((field) => {
      const name = this.names.stateFields.get(field.id)!;
      return `${name}: try ${this.decoder(field.type)}(raw[${swiftString(field.traceKey)}]!)`;
    });
    lines.push(`  return ${this.names.qualified(this.names.state)}(${fields.join(", ")})`, "}", "");
    return lines;
  }

  private emitEventDecoder(): string[] {
    const lines = [
      `private func decode${this.names.event}(_ name: String, picks: [String: Any]) throws -> ${this.names.qualified(this.names.event)} {`,
      "  switch name {",
    ];
    for (const action of this.ir.actions) {
      const caseName = this.names.actions.get(action.id)!;
      if (action.parameters.length === 0) {
        lines.push(`  case ${swiftString(action.trace.actionName)}: return .${caseName}`);
      } else {
        const inputById = new Map(action.trace.inputs.map((input) => [input.parameterId, input.nondetKey]));
        const args = action.parameters.map((parameter) => {
          const paramName = this.names.actionParameters.get(action.id)!.get(parameter.id)!;
          const inputKey = inputById.get(parameter.id)!;
          return `${paramName}: try ${this.decoder(parameter.type)}(try requireSomePick(picks[${swiftString(inputKey)}], key: ${swiftString(inputKey)}))`;
        });
        lines.push(`  case ${swiftString(action.trace.actionName)}: return .${caseName}(${args.join(", ")})`);
      }
    }
    lines.push(
      '  default: throw QntgenMbtError("Unknown Quint action: \\(name)")',
      "  }",
      "}",
    );
    return lines;
  }

  private decoder(type: IrType): string {
    switch (type.kind) {
      case "int": return "decodeBigInt";
      case "bool": return "decodeBool";
      case "str": return "decodeString";
      case "unit": return "decodeUnit";
      case "typeRef": return `decode${this.names.types.get(type.id)!}`;
    }
  }
}

function referencesParameter(expression: IrExpression, parameterId: string): boolean {
  switch (expression.kind) {
    case "paramRef": return expression.id === parameterId;
    case "unary": return referencesParameter(expression.operand, parameterId);
    case "binary": return referencesParameter(expression.left, parameterId) || referencesParameter(expression.right, parameterId);
    case "if": return referencesParameter(expression.condition, parameterId) || referencesParameter(expression.then, parameterId) || referencesParameter(expression.else, parameterId);
    case "let": return referencesParameter(expression.value, parameterId) || referencesParameter(expression.body, parameterId);
    case "call": return expression.arguments.some((argument) => referencesParameter(argument, parameterId));
    case "record": return expression.fields.some((field) => referencesParameter(field.value, parameterId));
    case "field": return referencesParameter(expression.record, parameterId);
    case "variant": return referencesParameter(expression.payload, parameterId);
    case "matchVariant": return referencesParameter(expression.scrutinee, parameterId) || expression.cases.some((matchCase) => referencesParameter(matchCase.body, parameterId));
    default: return false;
  }
}

function referencesLocal(expression: IrExpression, localId: string): boolean {
  switch (expression.kind) {
    case "localRef": return expression.id === localId;
    case "unary": return referencesLocal(expression.operand, localId);
    case "binary": return referencesLocal(expression.left, localId) || referencesLocal(expression.right, localId);
    case "if": return referencesLocal(expression.condition, localId) || referencesLocal(expression.then, localId) || referencesLocal(expression.else, localId);
    case "let": return referencesLocal(expression.value, localId) || (expression.id !== localId && referencesLocal(expression.body, localId));
    case "call": return expression.arguments.some((argument) => referencesLocal(argument, localId));
    case "record": return expression.fields.some((field) => referencesLocal(field.value, localId));
    case "field": return referencesLocal(expression.record, localId);
    case "variant": return referencesLocal(expression.payload, localId);
    case "matchVariant": return referencesLocal(expression.scrutinee, localId) || expression.cases.some((matchCase) => matchCase.binding !== localId && referencesLocal(matchCase.body, localId));
    default: return false;
  }
}

function usesBinaryOp(ir: IrDocument, op: Extract<IrExpression, { kind: "binary" }>["op"]): boolean {
  return contains(ir, (value) => value.kind === "binary" && value.op === op);
}

function typeReferenceId(type: IrType): string {
  if (type.kind !== "typeRef") throw new Error("Validated expression has no named type reference.");
  return type.id;
}

function contains(value: unknown, predicate: (record: Record<string, unknown>) => boolean): boolean {
  if (Array.isArray(value)) return value.some((child) => contains(child, predicate));
  if (value === null || typeof value !== "object") return false;
  const record = value as Record<string, unknown>;
  return predicate(record) || Object.values(record).some((child) => contains(child, predicate));
}

function className(source: string): string {
  const words = wordsOf(source);
  let result = words.map(capitalize).join("") || "QuintValue";
  if (/^[0-9]/.test(result)) result = `Quint${result}`;
  if (swiftKeywords.has(result) || ["BigInt", "Bool", "String", "QuintUnit"].includes(result)) result += "Value";
  return result;
}

function memberName(source: string): string {
  const words = wordsOf(source);
  let result = words.length === 0
    ? "quintValue"
    : words[0]!.toLowerCase() + words.slice(1).map(capitalize).join("");
  if (/^[0-9]/.test(result)) result = `quint${capitalize(result)}`;
  if (swiftKeywords.has(result)) result += "Value";
  return result;
}

function snakeName(source: string): string {
  const words = wordsOf(source).map((word) => word.toLowerCase());
  return words.length === 0 ? "quint_module" : words.join("_");
}

function wordsOf(source: string): string[] {
  const spaced = source
    .replace(/([a-z0-9])([A-Z])/g, "$1 $2")
    .replace(/([A-Z])([A-Z][a-z])/g, "$1 $2");
  return spaced.match(/[A-Za-z0-9]+/g) ?? [];
}

function capitalize(source: string): string {
  return source.length === 0 ? source : source[0]!.toUpperCase() + source.slice(1).toLowerCase();
}

function swiftString(source: string): string {
  let escaped = "";
  for (const character of source) {
    const codePoint = character.codePointAt(0)!;
    switch (character) {
      case "\\": escaped += "\\\\"; break;
      case '"': escaped += '\\"'; break;
      case "\n": escaped += "\\n"; break;
      case "\r": escaped += "\\r"; break;
      case "\t": escaped += "\\t"; break;
      case "\0": escaped += "\\0"; break;
      default:
        escaped += codePoint < 0x20 || codePoint === 0x7f
          ? `\\u{${codePoint.toString(16)}}`
          : character;
    }
  }
  return `"${escaped}"`;
}

function headerValue(value: string): string {
  return value.replace(/[\r\n\u2028\u2029]/g, " ");
}
