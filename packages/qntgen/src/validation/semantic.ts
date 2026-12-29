import { CompileError, makeDiagnostic, type Diagnostic } from "../diagnostics.js";
import {
  IR_VERSION,
  type IrAction,
  type IrAssignment,
  type IrDefinition,
  type IrDocument,
  type IrExpression,
  type IrNamedType,
  type IrParameter,
  type IrStateField,
  type IrType,
} from "../ir/types.js";
import { parseJsonStrict } from "../quint/json.js";
import { validateSchema } from "./schema.js";

function sameType(a: IrType, b: IrType): boolean {
  if (a.kind !== b.kind) return false;
  if (a.kind === "typeRef" && b.kind === "typeRef") return a.id === b.id;
  return true;
}

function showType(type: IrType): string {
  return type.kind === "typeRef" ? `typeRef(${type.id})` : type.kind;
}

interface Scope {
  allowState: boolean;
  params?: Map<string, IrType>;
  locals: Array<{ id: string; type: IrType }>;
}

class SemanticValidator {
  private readonly diagnostics: Diagnostic[] = [];
  private readonly file?: string;
  private readonly ir: IrDocument;

  private readonly typesById = new Map<string, IrNamedType>();
  private readonly defsById = new Map<string, IrDefinition>();
  private readonly stateById = new Map<string, IrStateField>();
  private readonly actionsById = new Map<string, IrAction>();
  private readonly dependencyEdges = new Map<string, Set<string>>();
  private currentOwnerDefinitionId: string | undefined;
  private actionNames = new Map<string, string>();

  constructor(ir: IrDocument, file?: string) {
    this.ir = ir;
    this.file = file;
  }

  private report(
    code: string,
    message: string,
    context: { definition?: string; nodeId?: string | number; path?: string } = {},
  ): void {
    this.diagnostics.push(
      makeDiagnostic(code, message, {
        file: this.file,
        module: this.ir.module,
        definition: context.definition,
        nodeId: context.nodeId,
        path: context.path,
      }),
    );
  }

  private validateType(type: IrType, path: string, definition?: string): void {
    if (!type || typeof type !== "object") return;
    if (type.kind === "typeRef") {
      if (!this.typesById.has(type.id)) {
        this.report(
          "E_UNKNOWN_TYPE_REF",
          `Unknown named type reference "${type.id}".`,
          { path, definition },
        );
      }
    }
  }

  private expectType(
    expression: IrExpression,
    expected: IrType,
    path: string,
    description: string,
    definition?: string,
  ): void {
    if (!sameType(expression.type, expected)) {
      this.report(
        "E_TYPE_MISMATCH",
        `${description} at ${path} has type ${showType(expression.type)}, expected ${showType(expected)}.`,
        { path, definition },
      );
    }
  }

  private validateExpression(
    expression: IrExpression,
    scope: Scope,
    path: string,
    definition?: string,
  ): void {
    this.validateType(expression.type, `${path}.type`, definition);
    const kind = expression.kind;
    switch (kind) {
      case "integer":
        this.expectType(expression, { kind: "int" }, path, "Integer literal", definition);
        break;
      case "boolean":
        this.expectType(expression, { kind: "bool" }, path, "Boolean literal", definition);
        break;
      case "string":
        this.expectType(expression, { kind: "str" }, path, "String literal", definition);
        break;
      case "unit":
        this.expectType(expression, { kind: "unit" }, path, "Unit literal", definition);
        break;
      case "stateRef": {
        if (!scope.allowState) {
          this.report(
            "E_SCOPE_STATE_REF",
            `State reference "${expression.id}" at ${path} is only allowed in action guards and updates.`,
            { path, definition },
          );
        }
        const field = this.stateById.get(expression.id);
        if (!field) {
          this.report(
            "E_UNKNOWN_REF",
            `Unknown state field reference "${expression.id}" at ${path}.`,
            { path, definition },
          );
        } else {
          this.expectType(expression, field.type, path, `State reference "${expression.id}"`, definition);
        }
        break;
      }
      case "paramRef": {
        const paramType = scope.params?.get(expression.id);
        if (paramType === undefined) {
          this.report(
            "E_SCOPE_PARAM_REF",
            `Parameter "${expression.id}" at ${path} is not in scope.`,
            { path, definition },
          );
        } else {
          this.expectType(expression, paramType, path, `Parameter reference "${expression.id}"`, definition);
        }
        break;
      }
      case "localRef": {
        let found: { id: string; type: IrType } | undefined;
        for (let i = scope.locals.length - 1; i >= 0; i -= 1) {
          const local = scope.locals[i]!;
          if (local.id === expression.id) {
            found = local;
            break;
          }
        }
        if (!found) {
          this.report(
            "E_SCOPE_LOCAL_REF",
            `Local "${expression.id}" at ${path} does not resolve to an enclosing let binding.`,
            { path, definition },
          );
        } else {
          this.expectType(expression, found.type, path, `Local reference "${expression.id}"`, definition);
        }
        break;
      }
      case "defRef": {
        const def = this.defsById.get(expression.id);
        if (!def) {
          this.report(
            "E_UNKNOWN_REF",
            `defRef "${expression.id}" at ${path} does not reference a definition.`,
            { path, definition },
          );
        } else if (def.kind !== "val") {
          this.report(
            "E_INVALID_REF",
            `defRef "${expression.id}" at ${path} must reference a val definition, found ${def.kind}.`,
            { path, definition },
          );
        } else {
          this.expectType(expression, def.type, path, `Val reference "${expression.id}"`, definition);
          this.addDependency(expression.id);
        }
        break;
      }
      case "call": {
        const def = this.defsById.get(expression.definitionId);
        if (!def) {
          this.report(
            "E_UNKNOWN_REF",
            `call at ${path} references unknown definition "${expression.definitionId}".`,
            { path, definition },
          );
        } else if (def.kind !== "def") {
          this.report(
            "E_INVALID_REF",
            `call at ${path} must reference a def definition, found ${def.kind}.`,
            { path, definition },
          );
        } else {
          this.addDependency(expression.definitionId);
          if (expression.arguments.length !== def.parameters.length) {
            this.report(
              "E_ARITY_MISMATCH",
              `Call to "${expression.definitionId}" at ${path} passed ${expression.arguments.length} argument(s), expected ${def.parameters.length}.`,
              { path, definition },
            );
          }
          const count = Math.min(expression.arguments.length, def.parameters.length);
          for (let i = 0; i < count; i += 1) {
            const arg = expression.arguments[i]!;
            const param = def.parameters[i]!;
            this.validateExpression(arg, scope, `${path}.arguments[${i}]`, definition);
            this.expectType(
              arg,
              param.type,
              `${path}.arguments[${i}]`,
              `Argument ${i + 1} of "${expression.definitionId}"`,
              definition,
            );
          }
          for (let i = count; i < expression.arguments.length; i += 1) {
            this.validateExpression(expression.arguments[i]!, scope, `${path}.arguments[${i}]`, definition);
          }
          this.expectType(
            expression,
            def.returnType,
            path,
            `Call to "${expression.definitionId}"`,
            definition,
          );
        }
        break;
      }
      case "unary": {
        this.validateExpression(expression.operand, scope, `${path}.operand`, definition);
        if (expression.op === "neg") {
          this.expectType(expression.operand, { kind: "int" }, `${path}.operand`, "neg operand", definition);
          this.expectType(expression, { kind: "int" }, path, "neg expression", definition);
        } else if (expression.op === "not") {
          this.expectType(expression.operand, { kind: "bool" }, `${path}.operand`, "not operand", definition);
          this.expectType(expression, { kind: "bool" }, path, "not expression", definition);
        }
        break;
      }
      case "binary": {
        this.validateExpression(expression.left, scope, `${path}.left`, definition);
        this.validateExpression(expression.right, scope, `${path}.right`, definition);
        const op = expression.op;
        if (
          op === "add" ||
          op === "sub" ||
          op === "mul" ||
          op === "div" ||
          op === "mod" ||
          op === "pow"
        ) {
          this.expectType(expression.left, { kind: "int" }, `${path}.left`, `left operand of ${op}`, definition);
          this.expectType(expression.right, { kind: "int" }, `${path}.right`, `right operand of ${op}`, definition);
          this.expectType(expression, { kind: "int" }, path, `${op} expression`, definition);
        } else if (op === "lt" || op === "lte" || op === "gt" || op === "gte") {
          this.expectType(expression.left, { kind: "int" }, `${path}.left`, `left operand of ${op}`, definition);
          this.expectType(expression.right, { kind: "int" }, `${path}.right`, `right operand of ${op}`, definition);
          this.expectType(expression, { kind: "bool" }, path, `${op} expression`, definition);
        } else if (op === "eq" || op === "neq") {
          if (!sameType(expression.left.type, expression.right.type)) {
            this.report(
              "E_TYPE_MISMATCH",
              `${op} operands at ${path} must have the same type, found ${showType(expression.left.type)} and ${showType(expression.right.type)}.`,
              { path, definition },
            );
          }
          this.expectType(expression, { kind: "bool" }, path, `${op} expression`, definition);
        } else if (op === "and" || op === "or" || op === "implies" || op === "iff") {
          this.expectType(expression.left, { kind: "bool" }, `${path}.left`, `left operand of ${op}`, definition);
          this.expectType(expression.right, { kind: "bool" }, `${path}.right`, `right operand of ${op}`, definition);
          this.expectType(expression, { kind: "bool" }, path, `${op} expression`, definition);
        }
        break;
      }
      case "if": {
        this.validateExpression(expression.condition, scope, `${path}.condition`, definition);
        this.expectType(expression.condition, { kind: "bool" }, `${path}.condition`, "if condition", definition);
        this.validateExpression(expression.then, scope, `${path}.then`, definition);
        this.validateExpression(expression.else, scope, `${path}.else`, definition);
        if (!sameType(expression.then.type, expression.else.type)) {
          this.report(
            "E_TYPE_MISMATCH",
            `if branches at ${path} have different types: ${showType(expression.then.type)} vs ${showType(expression.else.type)}.`,
            { path, definition },
          );
        }
        this.expectType(expression, expression.then.type, path, "if expression", definition);
        break;
      }
      case "let": {
        this.validateExpression(expression.value, scope, `${path}.value`, definition);
        const innerScope: Scope = {
          allowState: scope.allowState,
          params: scope.params,
          locals: [...scope.locals, { id: expression.id, type: expression.value.type }],
        };
        this.validateExpression(expression.body, innerScope, `${path}.body`, definition);
        this.expectType(expression, expression.body.type, path, "let expression", definition);
        break;
      }
      case "record": {
        const typeRef = expression.type;
        if (typeRef.kind !== "typeRef") {
          this.report(
            "E_TYPE_MISMATCH",
            `Record expression at ${path} must have a named record type, found ${showType(typeRef)}.`,
            { path, definition },
          );
          for (let i = 0; i < expression.fields.length; i += 1) {
            this.validateExpression(expression.fields[i]!.value, scope, `${path}.fields[${i}].value`, definition);
          }
          break;
        }
        const named = this.typesById.get(typeRef.id);
        if (!named || named.kind !== "record") {
          this.report(
            "E_TYPE_MISMATCH",
            `Record expression at ${path} references "${typeRef.id}", which is not a record type.`,
            { path, definition },
          );
          for (let i = 0; i < expression.fields.length; i += 1) {
            this.validateExpression(expression.fields[i]!.value, scope, `${path}.fields[${i}].value`, definition);
          }
          break;
        }
        const declared = new Map(named.fields.map((f) => [f.name, f.type]));
        const seen = new Set<string>();
        for (let i = 0; i < expression.fields.length; i += 1) {
          const field = expression.fields[i]!;
          const fieldPath = `${path}.fields[${i}]`;
          if (seen.has(field.name)) {
            this.report(
              "E_DUPLICATE_FIELD",
              `Duplicate field "${field.name}" in record expression at ${path}.`,
              { path: fieldPath, definition },
            );
          }
          seen.add(field.name);
          const fieldType = declared.get(field.name);
          if (fieldType === undefined) {
            this.report(
              "E_UNKNOWN_FIELD",
              `Unknown field "${field.name}" for record type "${named.id}" at ${fieldPath}.`,
              { path: fieldPath, definition },
            );
          }
          this.validateExpression(field.value, scope, `${fieldPath}.value`, definition);
          if (fieldType !== undefined) {
            this.expectType(
              field.value,
              fieldType,
              `${fieldPath}.value`,
              `Field "${field.name}" of "${named.id}"`,
              definition,
            );
          }
        }
        for (const field of named.fields) {
          if (!seen.has(field.name)) {
            this.report(
              "E_MISSING_FIELD",
              `Record expression at ${path} is missing declared field "${field.name}" of "${named.id}".`,
              { path, definition },
            );
          }
        }
        break;
      }
      case "field": {
        this.validateExpression(expression.record, scope, `${path}.record`, definition);
        const recordType = expression.record.type;
        if (recordType.kind !== "typeRef") {
          this.report(
            "E_TYPE_MISMATCH",
            `Field access at ${path} requires a named record type, found ${showType(recordType)}.`,
            { path, definition },
          );
          break;
        }
        const named = this.typesById.get(recordType.id);
        if (!named || named.kind !== "record") {
          this.report(
            "E_TYPE_MISMATCH",
            `Field access at ${path} requires a record type, but "${recordType.id}" is not a record.`,
            { path, definition },
          );
          break;
        }
        const declared = named.fields.find((f) => f.name === expression.name);
        if (!declared) {
          this.report(
            "E_UNKNOWN_FIELD",
            `Unknown field "${expression.name}" on record type "${named.id}" at ${path}.`,
            { path, definition },
          );
          break;
        }
        this.expectType(expression, declared.type, path, `Field access "${expression.name}"`, definition);
        break;
      }
      case "variant": {
        const typeRef = expression.type;
        if (typeRef.kind !== "typeRef") {
          this.report(
            "E_TYPE_MISMATCH",
            `Variant expression at ${path} must have a named variant type, found ${showType(typeRef)}.`,
            { path, definition },
          );
          this.validateExpression(expression.payload, scope, `${path}.payload`, definition);
          break;
        }
        const named = this.typesById.get(typeRef.id);
        if (!named || named.kind !== "variant") {
          this.report(
            "E_TYPE_MISMATCH",
            `Variant expression at ${path} references "${typeRef.id}", which is not a variant type.`,
            { path, definition },
          );
          this.validateExpression(expression.payload, scope, `${path}.payload`, definition);
          break;
        }
        const variantCase = named.cases.find((c) => c.tag === expression.tag);
        if (!variantCase) {
          this.report(
            "E_UNKNOWN_TAG",
            `Unknown tag "${expression.tag}" for variant type "${named.id}" at ${path}.`,
            { path, definition },
          );
          this.validateExpression(expression.payload, scope, `${path}.payload`, definition);
          break;
        }
        this.validateExpression(expression.payload, scope, `${path}.payload`, definition);
        this.expectType(
          expression.payload,
          variantCase.payload,
          `${path}.payload`,
          `Payload of variant "${named.id}.${expression.tag}"`,
          definition,
        );
        break;
      }
      case "matchVariant": {
        this.validateExpression(expression.scrutinee, scope, `${path}.scrutinee`, definition);
        const scrutineeType = expression.scrutinee.type;
        let variant: IrNamedType | undefined;
        if (scrutineeType.kind !== "typeRef") {
          this.report(
            "E_TYPE_MISMATCH",
            `matchVariant at ${path} requires a named variant scrutinee, found ${showType(scrutineeType)}.`,
            { path: `${path}.scrutinee`, definition },
          );
        } else {
          const named = this.typesById.get(scrutineeType.id);
          if (!named || named.kind !== "variant") {
            this.report(
              "E_TYPE_MISMATCH",
              `matchVariant at ${path} requires a variant scrutinee, but "${scrutineeType.id}" is not a variant type.`,
              { path: `${path}.scrutinee`, definition },
            );
          } else {
            variant = named;
          }
        }
        const declaredCases = variant && variant.kind === "variant"
          ? new Map(variant.cases.map((item) => [item.tag, item.payload]))
          : new Map<string, IrType>();
        const seenTags = new Set<string>();
        let hasWildcard = false;
        for (let i = 0; i < expression.cases.length; i += 1) {
          const matchCase = expression.cases[i]!;
          const casePath = `${path}.cases[${i}]`;
          if (matchCase.tag === "_") {
            if (hasWildcard) {
              this.report(
                "E_DUPLICATE_TAG",
                `Duplicate wildcard "_" case in matchVariant at ${casePath}.`,
                { path: casePath, definition },
              );
            }
            hasWildcard = true;
            if (matchCase.binding !== undefined) {
              this.report(
                "E_INVALID_MATCH_BINDING",
                `Wildcard matchVariant case at ${casePath} cannot bind a payload.`,
                { path: casePath, definition },
              );
            }
          } else {
            if (seenTags.has(matchCase.tag)) {
              this.report(
                "E_DUPLICATE_TAG",
                `Duplicate matchVariant case "${matchCase.tag}" at ${casePath}.`,
                { path: casePath, definition },
              );
            }
            seenTags.add(matchCase.tag);
            if (variant && variant.kind === "variant" && !declaredCases.has(matchCase.tag)) {
              this.report(
                "E_UNKNOWN_TAG",
                `Unknown matchVariant tag "${matchCase.tag}" for type "${variant.id}" at ${casePath}.`,
                { path: casePath, definition },
              );
            }
            if (variant && matchCase.binding === undefined) {
              this.report(
                "E_INVALID_MATCH_BINDING",
                `matchVariant case "${matchCase.tag}" at ${casePath} must declare a payload binding.`,
                { path: casePath, definition },
              );
            }
          }
          const caseLocals = [...scope.locals];
          if (matchCase.tag !== "_" && matchCase.binding !== undefined) {
            const payloadType = declaredCases.get(matchCase.tag) ?? expression.type;
            caseLocals.push({ id: matchCase.binding, type: payloadType });
          }
          this.validateExpression(
            matchCase.body,
            { ...scope, locals: caseLocals },
            `${casePath}.body`,
            definition,
          );
          this.expectType(
            matchCase.body,
            expression.type,
            `${casePath}.body`,
            `matchVariant case "${matchCase.tag}"`,
            definition,
          );
        }
        if (!hasWildcard && variant) {
          const missing = [...declaredCases.keys()].filter((tag) => !seenTags.has(tag));
          if (missing.length > 0) {
            this.report(
              "E_INCOMPLETE_MATCH",
              `matchVariant at ${path} is missing case(s) for tag(s): ${missing.join(", ")}.`,
              { path, definition },
            );
          }
        }
        break;
      }
      default:
        this.report(
          "E_UNSUPPORTED_CONSTRUCT",
          `Unsupported expression kind "${String((expression as { kind?: unknown }).kind)}" at ${path}.`,
          { path, definition },
        );
        break;
    }
  }

  private addDependency(targetId: string): void {
    if (this.currentOwnerDefinitionId === undefined) return;
    let set = this.dependencyEdges.get(this.currentOwnerDefinitionId);
    if (!set) {
      set = new Set();
      this.dependencyEdges.set(this.currentOwnerDefinitionId, set);
    }
    set.add(targetId);
  }

  private validateUniquenessAndTypes(): void {
    // Named types
    for (let i = 0; i < this.ir.types.length; i += 1) {
      const named = this.ir.types[i]!;
      const path = `types[${i}]`;
      if (this.typesById.has(named.id)) {
        this.report("E_DUPLICATE_ID", `Duplicate type id "${named.id}".`, {
          path,
          definition: named.name,
        });
      } else {
        this.typesById.set(named.id, named);
      }
    }
    for (let i = 0; i < this.ir.types.length; i += 1) {
      const named = this.ir.types[i]!;
      const path = `types[${i}]`;
      if (named.kind === "record") {
        const seen = new Set<string>();
        for (let j = 0; j < named.fields.length; j += 1) {
          const field = named.fields[j]!;
          const fieldPath = `${path}.fields[${j}]`;
          if (seen.has(field.name)) {
            this.report("E_DUPLICATE_FIELD", `Duplicate field "${field.name}" in record type "${named.id}".`, {
              path: fieldPath,
              definition: named.name,
            });
          }
          seen.add(field.name);
          this.validateType(field.type, `${fieldPath}.type`, named.name);
        }
      } else if (named.kind === "variant") {
        const seen = new Set<string>();
        for (let j = 0; j < named.cases.length; j += 1) {
          const variantCase = named.cases[j]!;
          const casePath = `${path}.cases[${j}]`;
          if (seen.has(variantCase.tag)) {
            this.report(
              "E_DUPLICATE_TAG",
              `Duplicate tag "${variantCase.tag}" in variant type "${named.id}".`,
              { path: casePath, definition: named.name },
            );
          }
          seen.add(variantCase.tag);
          this.validateType(variantCase.payload, `${casePath}.payload`, named.name);
        }
      }
    }

    // Definitions
    for (let i = 0; i < this.ir.definitions.length; i += 1) {
      const def = this.ir.definitions[i]!;
      const path = `definitions[${i}]`;
      if (this.defsById.has(def.id)) {
        this.report("E_DUPLICATE_ID", `Duplicate definition id "${def.id}".`, {
          path,
          definition: def.name,
        });
      } else {
        this.defsById.set(def.id, def);
      }
      this.dependencyEdges.set(def.id, new Set());
      if (def.kind === "val") {
        this.validateType(def.type, `${path}.type`, def.name);
      } else {
        this.validateParameterList(def.parameters, `${path}.parameters`, def.name);
        this.validateType(def.returnType, `${path}.returnType`, def.name);
      }
    }

    // State
    const traceKeys = new Map<string, string>();
    for (let i = 0; i < this.ir.state.length; i += 1) {
      const field = this.ir.state[i]!;
      const path = `state[${i}]`;
      if (this.stateById.has(field.id)) {
        this.report("E_DUPLICATE_ID", `Duplicate state id "${field.id}".`, {
          path,
          definition: field.name,
        });
      } else {
        this.stateById.set(field.id, field);
      }
      if (field.traceKey === "#meta" || field.traceKey.startsWith("mbt::")) {
        this.report(
          "E_RESERVED_TRACE_KEY",
          `State field "${field.id}" uses reserved traceKey "${field.traceKey}".`,
          { path: `${path}.traceKey`, definition: field.name },
        );
      }
      const existing = traceKeys.get(field.traceKey);
      if (existing !== undefined) {
        this.report(
          "E_DUPLICATE_TRACE_KEY",
          `Duplicate traceKey "${field.traceKey}" used by state fields "${existing}" and "${field.id}".`,
          { path: `${path}.traceKey`, definition: field.name },
        );
      } else {
        traceKeys.set(field.traceKey, field.id);
      }
      this.validateType(field.type, `${path}.type`, field.name);
    }

    // Actions (uniqueness and type annotations)
    for (let i = 0; i < this.ir.actions.length; i += 1) {
      const action = this.ir.actions[i]!;
      const path = `actions[${i}]`;
      if (this.actionsById.has(action.id)) {
        this.report("E_DUPLICATE_ID", `Duplicate action id "${action.id}".`, {
          path,
          definition: action.name,
        });
      } else {
        this.actionsById.set(action.id, action);
      }
      this.validateParameterList(action.parameters, `${path}.parameters`, action.name);
    }
  }

  private validateParameterList(params: IrParameter[], path: string, definition: string): void {
    const seen = new Set<string>();
    for (let i = 0; i < params.length; i += 1) {
      const param = params[i]!;
      if (seen.has(param.id)) {
        this.report("E_DUPLICATE_ID", `Duplicate parameter id "${param.id}" in "${definition}".`, {
          path: `${path}[${i}]`,
          definition,
        });
      }
      seen.add(param.id);
      this.validateType(param.type, `${path}[${i}].type`, definition);
    }
  }

  private validateDefinitions(): void {
    for (let i = 0; i < this.ir.definitions.length; i += 1) {
      const def = this.ir.definitions[i]!;
      const path = `definitions[${i}]`;
      const previousOwner = this.currentOwnerDefinitionId;
      this.currentOwnerDefinitionId = def.id;
      try {
        if (def.kind === "val") {
          const scope: Scope = { allowState: false, locals: [] };
          this.validateExpression(def.value, scope, `${path}.value`, def.name);
          if (!sameType(def.type, def.value.type)) {
            this.report(
              "E_TYPE_MISMATCH",
              `Val "${def.name}" declares type ${showType(def.type)} but its value has type ${showType(def.value.type)}.`,
              { path: `${path}.value`, definition: def.name },
            );
          }
        } else {
          const params = new Map<string, IrType>();
          for (const param of def.parameters) {
            if (!params.has(param.id)) params.set(param.id, param.type);
          }
          const scope: Scope = { allowState: false, params, locals: [] };
          this.validateExpression(def.body, scope, `${path}.body`, def.name);
          if (!sameType(def.returnType, def.body.type)) {
            this.report(
              "E_TYPE_MISMATCH",
              `Definition "${def.name}" declares return type ${showType(def.returnType)} but its body has type ${showType(def.body.type)}.`,
              { path: `${path}.body`, definition: def.name },
            );
          }
        }
      } finally {
        this.currentOwnerDefinitionId = previousOwner;
      }
    }
  }

  private validateAcyclic(): void {
    const color = new Map<string, "visiting" | "done">();
    const stack: string[] = [];

    const visit = (id: string): void => {
      const state = color.get(id);
      if (state === "done") return;
      if (state === "visiting") {
        const start = stack.indexOf(id);
        const cycle = [...stack.slice(start), id].join(" -> ");
        const def = this.defsById.get(id);
        this.report(
          "E_CYCLE",
          `Cyclic definition dependency detected: ${cycle}.`,
          { definition: def?.name },
        );
        return;
      }
      color.set(id, "visiting");
      stack.push(id);
      const targets = this.dependencyEdges.get(id);
      if (targets) {
        for (const target of targets) {
          if (this.defsById.has(target)) visit(target);
        }
      }
      stack.pop();
      color.set(id, "done");
    };

    for (const def of this.ir.definitions) {
      if (!color.has(def.id)) visit(def.id);
    }
  }

  private validateAssignments(
    assignments: IrAssignment[],
    scope: Scope,
    definition: string | undefined,
    basePath: string,
    codeMissing: string,
    codeDuplicate: string,
    what: string,
  ): void {
    const seen = new Set<string>();
    for (let i = 0; i < assignments.length; i += 1) {
      const assignment = assignments[i]!;
      const path = `${basePath}[${i}]`;
      const field = this.stateById.get(assignment.fieldId);
      if (!field) {
        this.report(
          "E_UNKNOWN_REF",
          `Unknown state field "${assignment.fieldId}" in ${what} at ${path}.`,
          { path, definition },
        );
      }
      if (seen.has(assignment.fieldId)) {
        this.report(
          codeDuplicate,
          `Duplicate assignment to state field "${assignment.fieldId}" in ${what}.`,
          { path, definition },
        );
      }
      seen.add(assignment.fieldId);
      this.validateExpression(assignment.value, scope, `${path}.value`, definition);
      if (field) {
        this.expectType(
          assignment.value,
          field.type,
          `${path}.value`,
          `Assignment to "${assignment.fieldId}"`,
          definition,
        );
      }
    }
    const missing = this.ir.state.filter((field) => !seen.has(field.id)).map((field) => field.id);
    if (missing.length > 0) {
      this.report(
        codeMissing,
        `Missing assignment for state field(s) in ${what}: ${missing.join(", ")}.`,
        { path: basePath, definition },
      );
    }
  }

  private validateInitial(): void {
    const scope: Scope = { allowState: false, locals: [] };
    this.validateAssignments(
      this.ir.initial,
      scope,
      undefined,
      "initial",
      "E_MISSING_INITIAL",
      "E_DUPLICATE_INITIAL",
      "initial state",
    );
  }

  private validateActions(): void {
    this.actionNames = new Map();
    for (let i = 0; i < this.ir.actions.length; i += 1) {
      const action = this.ir.actions[i]!;
      const path = `actions[${i}]`;
      const existingName = this.actionNames.get(action.trace.actionName);
      if (existingName !== undefined) {
        this.report(
          "E_DUPLICATE_ACTION_NAME",
          `Duplicate trace.actionName "${action.trace.actionName}" used by actions "${existingName}" and "${action.id}".`,
          { path: `${path}.trace.actionName`, definition: action.name },
        );
      } else {
        this.actionNames.set(action.trace.actionName, action.id);
      }

      const params = new Map<string, IrType>();
      for (const param of action.parameters) {
        if (!params.has(param.id)) params.set(param.id, param.type);
      }
      const scope: Scope = { allowState: true, params, locals: [] };
      this.validateExpression(action.guard, scope, `${path}.guard`, action.name);
      this.expectType(action.guard, { kind: "bool" }, `${path}.guard`, "Action guard", action.name);
      this.validateAssignments(
        action.updates,
        scope,
        action.name,
        `${path}.updates`,
        "E_MISSING_UPDATE",
        "E_DUPLICATE_UPDATE",
        `action "${action.name}"`,
      );

      const boundParams = new Set<string>();
      for (let j = 0; j < action.trace.inputs.length; j += 1) {
        const input = action.trace.inputs[j]!;
        const inputPath = `${path}.trace.inputs[${j}]`;
        if (!params.has(input.parameterId)) {
          this.report(
            "E_UNKNOWN_REF",
            `Trace input at ${inputPath} references unknown parameter "${input.parameterId}" of action "${action.name}".`,
            { path: inputPath, definition: action.name },
          );
        }
        if (boundParams.has(input.parameterId)) {
          this.report(
            "E_DUPLICATE_TRACE_INPUT",
            `Trace inputs for action "${action.name}" bind parameter "${input.parameterId}" more than once.`,
            { path: inputPath, definition: action.name },
          );
        }
        boundParams.add(input.parameterId);
      }
      const unbound = action.parameters.filter((param) => !boundParams.has(param.id)).map((p) => p.id);
      if (unbound.length > 0) {
        this.report(
          "E_MISSING_TRACE_INPUT",
          `Trace inputs for action "${action.name}" do not bind parameter(s): ${unbound.join(", ")}.`,
          { path: `${path}.trace.inputs`, definition: action.name },
        );
      }
    }
  }

  validate(): Diagnostic[] {
    this.validateUniquenessAndTypes();
    this.validateDefinitions();
    this.validateInitial();
    this.validateActions();
    this.validateAcyclic();
    return this.diagnostics;
  }
}

export interface ValidateIrOptions {
  file?: string;
}

/**
 * Validate a Portable Model IR 0.2 document or raw JSON text.
 * Checks duplicate JSON object keys, exact irVersion, JSON Schema, and all
 * static/semantic rules from ir/SEMANTICS.md. Throws CompileError on failure
 * and returns the validated document on success.
 */
export function validateIr(
  ir: unknown,
  options: ValidateIrOptions = {},
): IrDocument {
  let document: unknown = ir;
  if (typeof ir === "string") {
    document = parseJsonStrict(ir, { file: options.file });
  }
  if (document === null || typeof document !== "object" || Array.isArray(document)) {
    throw new CompileError(
      makeDiagnostic("E_SCHEMA_INVALID", "IR document must be a JSON object.", {
        file: options.file,
        path: "/",
      }),
    );
  }
  const record = document as Record<string, unknown>;
  if (record.irVersion !== IR_VERSION) {
    const found = record.irVersion === undefined ? "missing" : JSON.stringify(record.irVersion);
    throw new CompileError(
      makeDiagnostic(
        "E_INVALID_IR_VERSION",
        `Unsupported IR version: expected "${IR_VERSION}", found ${found}.`,
        {
          file: options.file,
          path: "/irVersion",
        },
      ),
    );
  }
  const schemaDiagnostics = validateSchema(document, options.file);
  if (schemaDiagnostics.length > 0) {
    throw new CompileError(schemaDiagnostics);
  }
  const semanticDiagnostics = new SemanticValidator(document as IrDocument, options.file).validate();
  if (semanticDiagnostics.length > 0) {
    throw new CompileError(semanticDiagnostics);
  }
  return document as IrDocument;
}

export function validateIrDiagnostics(
  ir: unknown,
  options: ValidateIrOptions = {},
): { ok: boolean; diagnostics: Diagnostic[]; ir?: IrDocument } {
  try {
    const validated = validateIr(ir, options);
    return { ok: true, diagnostics: [], ir: validated };
  } catch (error) {
    if (error instanceof CompileError) {
      return { ok: false, diagnostics: error.diagnostics };
    }
    return {
      ok: false,
      diagnostics: [
        makeDiagnostic("E_INTERNAL", error instanceof Error ? error.message : String(error), {
          file: options.file,
        }),
      ],
    };
  }
}
