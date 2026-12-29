import { readFileSync } from "node:fs";
import path from "node:path";
import { CompileError, makeDiagnostic, type DiagnosticContext } from "../diagnostics.js";
import {
  GENERATOR_VERSION,
  IR_VERSION,
  type IrAction,
  type IrAssignment,
  type IrDefinition,
  type IrDocument,
  type IrExpression,
  type IrMatchCase,
  type IrNamedType,
  type IrParameter,
  type IrStateField,
  type IrTraceInput,
  type IrType,
} from "../ir/types.js";
import { parseJsonLossless } from "../quint/json.js";
import { computeFingerprint } from "../quint/fingerprint.js";
import { resolveProjectRoot, toProjectRelativePath } from "../quint/project.js";

export interface LowerOptions {
  module?: string;
  init?: string;
  step?: string;
  mainFile?: string;
  projectRoot?: string;
  sourcePath?: string;
  inputPath?: string;
  sourceBytes?: Buffer | string;
  quintVersion?: string;
  generatorVersion?: string;
}

type QuintNode = Record<string, any>;

interface LowerContext {
  contextKind: "initial" | "action" | "def" | "val";
  definitionName: string;
  params: Map<string, { id: string; type: IrType }>;
  locals: Map<string, { id: string; type: IrType }>;
  allowStateRefs: boolean;
  /** Inlined call arguments for nested action composition, keyed by callee param ID. */
  paramExpressions?: Map<string, IrExpression>;
}

interface ActionEffect {
  guards: IrExpression[];
  updates: Map<string, IrExpression>;
}

interface ConstructorInfo {
  typeName: string;
  tag: string;
  payloadType: IrType;
  arity: 0 | 1;
}

interface FunctionParamInfo {
  declParamIdKey: string;
  id: string;
  name: string;
  type: IrType;
}

interface FunctionSignature {
  params: FunctionParamInfo[];
  bodyNode: QuintNode;
}

interface ActionInvocation {
  decl: QuintNode;
  signature: FunctionSignature;
  inputs: IrTraceInput[];
}

function keyOfId(value: unknown): string {
  if (typeof value === "bigint") return value.toString();
  if (typeof value === "number") return String(value);
  if (typeof value === "string") return value;
  throw new Error(`Invalid Quint identifier value: ${String(value)}`);
}

function idToBigInt(value: unknown): bigint {
  if (typeof value === "bigint") return value;
  if (typeof value === "number") {
    if (!Number.isInteger(value)) throw new Error(`Invalid Quint identifier number: ${String(value)}`);
    return BigInt(value);
  }
  if (typeof value === "string" && /^-?[0-9]+$/.test(value)) return BigInt(value);
  throw new Error(`Invalid Quint identifier: ${String(value)}`);
}

function compareIds(a: QuintNode, b: QuintNode): number {
  const left = idToBigInt(a.id);
  const right = idToBigInt(b.id);
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

function nodeIdOf(node: QuintNode | undefined): string | number | undefined {
  if (!node || node.id === undefined) return undefined;
  const id = node.id;
  if (typeof id === "bigint") {
    if (id <= BigInt(Number.MAX_SAFE_INTEGER) && id >= BigInt(Number.MIN_SAFE_INTEGER)) {
      return Number(id);
    }
    return id.toString();
  }
  if (typeof id === "number" || typeof id === "string") return id;
  return String(id);
}

function originalParamName(compiledName: string, lambdaId?: string): string {
  if (lambdaId !== undefined) {
    const exactSuffix = `_${lambdaId}`;
    if (compiledName.endsWith(exactSuffix) && compiledName.length > exactSuffix.length) {
      return compiledName.slice(0, -exactSuffix.length);
    }
    return compiledName;
  }
  const stripped = compiledName.replace(/_[0-9]+$/, "");
  return stripped.length > 0 ? stripped : compiledName;
}

function asRecord(value: unknown): QuintNode | undefined {
  if (value !== null && typeof value === "object" && !Array.isArray(value)) {
    return value as QuintNode;
  }
  return undefined;
}

function asArray(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

function typeSignature(type: IrType): string {
  switch (type.kind) {
    case "int":
    case "bool":
    case "str":
    case "unit":
      return type.kind;
    case "typeRef":
      return `ref:${type.id}`;
  }
}

class QuintLowerer {
  private readonly options: LowerOptions;
  private readonly document: QuintNode;
  private readonly moduleName: string;
  private readonly moduleDecl: QuintNode;
  private readonly fileLabel: string;
  private readonly mainFile: string;
  private readonly table: Record<string, QuintNode>;
  private readonly typesTable: Record<string, QuintNode>;
  private readonly declarations: QuintNode[];
  private readonly declById = new Map<string, QuintNode>();

  private readonly namedTypes: IrNamedType[] = [];
  private readonly namedTypeById = new Map<string, IrNamedType>();
  private readonly namedTypeIdMap = new Map<string, string>();
  private readonly recordFields = new Map<string, Map<string, IrType>>();
  private readonly variantCases = new Map<string, Map<string, IrType>>();
  private readonly namedTypeSignatures = new Map<string, string>();
  private readonly constructorInfoByName = new Map<string, ConstructorInfo>();
  private readonly constructorDeclIds = new Map<string, ConstructorInfo>();

  private readonly stateFields: IrStateField[] = [];
  private readonly stateByDeclId = new Map<string, IrStateField>();
  private readonly stateIds = new Set<string>();

  private readonly defState = new Map<string, "visiting" | "done">();
  private readonly loweredDefs = new Map<string, { decl: QuintNode; ir: IrDefinition }>();
  private readonly definitionIdsByName = new Map<string, string>();

  constructor(document: QuintNode, options: LowerOptions) {
    this.document = document;
    this.options = options;
    const moduleName = this.resolveModuleName();
    this.moduleName = moduleName;
    const moduleDecl = asArray(document.modules)
      .map((m) => asRecord(m))
      .find((m) => m !== undefined && m.name === moduleName);
    if (!moduleDecl) {
      this.fail(
        "E_MODULE_NOT_FOUND",
        `Module "${moduleName}" was not found in Quint compile output.`,
        undefined,
        { module: moduleName },
      );
    }
    this.moduleDecl = moduleDecl!;
    this.mainFile = this.resolveMainFile();
    this.fileLabel = this.mainFile;
    this.table = (asRecord(document.table) ?? {}) as Record<string, QuintNode>;
    this.typesTable = (asRecord(document.types) ?? {}) as Record<string, QuintNode>;
    this.declarations = asArray(this.moduleDecl.declarations).map((d) => asRecord(d)!);
    for (const decl of this.declarations) {
      if (decl && decl.id !== undefined) {
        this.declById.set(keyOfId(decl.id), decl);
      }
    }
  }

  private resolveModuleName(): string {
    if (this.options.module !== undefined) return this.options.module;
    if (typeof this.document.main === "string" && this.document.main.length > 0) {
      return this.document.main;
    }
    const modules = asArray(this.document.modules).map((m) => asRecord(m));
    if (modules.length === 1 && typeof modules[0]?.name === "string") {
      return modules[0].name;
    }
    this.fail(
      "E_MODULE_NOT_FOUND",
      "Unable to determine main module name. Pass --main explicitly or provide a Quint compile document with main.",
    );
  }

  private resolveMainFile(): string {
    if (this.options.mainFile !== undefined) return this.options.mainFile;
    const sourcePath = this.options.sourcePath ?? this.options.inputPath;
    if (sourcePath !== undefined) {
      const root = this.options.projectRoot
        ? path.resolve(this.options.projectRoot)
        : undefined;
      const abs = path.resolve(root ?? process.cwd(), sourcePath);
      const effectiveRoot = root ?? resolveProjectRoot(process.cwd(), abs);
      try {
        return toProjectRelativePath(effectiveRoot, abs);
      } catch {
        return path.basename(abs);
      }
    }
    return `${this.moduleName}.qnt`;
  }

  private diagnosticContext(
    context: Partial<LowerContext> | undefined,
    node?: QuintNode,
    extra: { definition?: string; module?: string } = {},
  ): DiagnosticContext {
    return {
      file: this.fileLabel,
      module: extra.module ?? this.moduleName,
      definition: extra.definition ?? context?.definitionName,
      nodeId: nodeIdOf(node),
    };
  }

  private fail(
    code: string,
    message: string,
    node?: QuintNode,
    extra: { definition?: string; module?: string; context?: Partial<LowerContext> } = {},
  ): never {
    throw new CompileError(
      makeDiagnostic(
        code,
        message,
        this.diagnosticContext(extra.context, node, {
          definition: extra.definition,
          module: extra.module,
        }),
      ),
    );
  }

  private failCtx(code: string, message: string, ctx: LowerContext, node?: QuintNode): never {
    throw new CompileError(
      makeDiagnostic(code, message, {
        file: this.fileLabel,
        module: this.moduleName,
        definition: ctx.definitionName,
        nodeId: nodeIdOf(node),
      }),
    );
  }

  private resolveTarget(node: QuintNode): QuintNode | undefined {
    const entry = this.table[keyOfId(node.id)];
    return asRecord(entry);
  }

  private resolveTopLevelDecl(target: QuintNode | undefined): QuintNode | undefined {
    if (!target || target.id === undefined) return undefined;
    return this.declById.get(keyOfId(target.id)) ?? target;
  }

  private getExprQuintType(node: QuintNode, ctx?: LowerContext): QuintNode {
    const entry = asRecord(this.typesTable[keyOfId(node.id)]);
    const type = asRecord(entry?.type);
    if (!type) {
      this.fail(
        "E_MISSING_TYPE",
        `Missing type information for Quint expression node ${keyOfId(node.id)}.`,
        node,
        { context: ctx },
      );
    }
    return type!;
  }

  private lowerExprType(node: QuintNode, ctx?: LowerContext): IrType {
    const quintType = this.getExprQuintType(node, ctx);
    return this.lowerType(quintType, node, ctx);
  }

  private lowerType(quintType: QuintNode, node?: QuintNode, ctx?: LowerContext): IrType {
    const kind = quintType.kind;
    switch (kind) {
      case "int":
        return { kind: "int" };
      case "bool":
        return { kind: "bool" };
      case "str":
        return { kind: "str" };
      case "tup": {
        const fields = asRecord(quintType.fields);
        if (!fields || fields.kind === "empty") return { kind: "unit" };
        if (fields.kind === "row" && asArray(fields.fields).length === 0) return { kind: "unit" };
        this.fail(
          "E_UNSUPPORTED_TYPE",
          "Tuple types are not supported by Portable Model IR 0.2.",
          node,
          { context: ctx },
        );
      }
      case "rec":
      case "sum": {
        if (quintType.id !== undefined) {
          const mapped = this.namedTypeIdMap.get(keyOfId(quintType.id));
          if (mapped !== undefined) return { kind: "typeRef", id: mapped };
        }
        const signature = this.anonymousTypeSignature(quintType, node, ctx);
        const matches: string[] = [];
        for (const [id, sig] of this.namedTypeSignatures) {
          if (sig === signature) matches.push(id);
        }
        if (matches.length === 1) return { kind: "typeRef", id: matches[0]! };
        if (matches.length > 1) {
          this.fail(
            "E_UNSUPPORTED_TYPE",
            `Anonymous ${kind} type matches multiple named types (${matches.join(", ")}); declare an explicit named type.`,
            node,
            { context: ctx },
          );
        }
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Anonymous ${kind} type does not match any declared named type; all record and variant values must use declared named types.`,
          node,
          { context: ctx },
        );
      }
      default:
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Unsupported Quint type kind "${String(kind)}".`,
          node,
          { context: ctx },
        );
    }
  }

  private anonymousTypeSignature(quintType: QuintNode, node?: QuintNode, ctx?: LowerContext): string {
    const fields = asRecord(quintType.fields);
    if (!fields || fields.kind !== "row") {
      this.fail(
        "E_UNSUPPORTED_TYPE",
        `Open or malformed ${String(quintType.kind)} type is not supported.`,
        node,
        { context: ctx },
      );
    }
    const other = asRecord(fields.other);
    if (other && other.kind !== "empty") {
      this.fail(
        "E_UNSUPPORTED_TYPE",
        `Open row types are not supported.`,
        node,
        { context: ctx },
      );
    }
    const parts: string[] = [];
    for (const rawField of asArray(fields.fields)) {
      const field = asRecord(rawField);
      if (!field) continue;
      const fieldName = String(field.fieldName);
      const fieldType = this.lowerType(asRecord(field.fieldType) ?? {}, node, ctx);
      parts.push(`${fieldName}:${typeSignature(fieldType)}`);
    }
    parts.sort();
    return `${quintType.kind === "rec" ? "rec" : "sum"}{${parts.join(",")}}`;
  }

  private buildNamedTypes(): void {
    const typedefDecls = this.declarations
      .filter((decl) => decl.kind === "typedef")
      .sort(compareIds);

    // Register canonical named types before lowering fields so references
    // resolve independently of declaration order. Quint resolves type aliases
    // in compile JSON to the same type AST id, so aliases reuse the canonical
    // named type instead of declaring a duplicate record/variant.
    const canonicalTypeNameByAstId = new Map<string, string>();
    const canonicalDeclIds = new Set<string>();
    for (const decl of typedefDecls) {
      const name = String(decl.name);
      const typeAst = asRecord(decl.type);
      if (!typeAst) {
        this.fail("E_UNSUPPORTED_TYPE", `Malformed typedef "${name}".`, decl, {
          definition: name,
        });
      }
      const kind = typeAst!.kind;
      if (kind === "rec" || kind === "sum") {
        const astKey = typeAst!.id !== undefined ? keyOfId(typeAst!.id) : undefined;
        let canonical = astKey !== undefined ? canonicalTypeNameByAstId.get(astKey) : undefined;
        if (canonical === undefined) {
          canonical = name;
          if (astKey !== undefined) canonicalTypeNameByAstId.set(astKey, name);
        }
        if (astKey !== undefined) this.namedTypeIdMap.set(astKey, canonical);
        if (decl.id !== undefined) this.namedTypeIdMap.set(keyOfId(decl.id), canonical);
        if (canonical === name) canonicalDeclIds.add(keyOfId(decl.id));
        continue;
      }
      const fields = asRecord(typeAst!.fields);
      const emptyUnit =
        kind === "tup" &&
        fields !== undefined &&
        (fields.kind === "empty" ||
          (fields.kind === "row" && asArray(fields.fields).length === 0));
      if (!(kind === "int" || kind === "bool" || kind === "str" || emptyUnit)) {
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Unsupported typedef "${name}" of kind "${String(kind)}". Only scalar aliases, unit aliases, record and variant types are supported.`,
          decl,
          { definition: name },
        );
      }
      if (decl.id !== undefined) this.namedTypeIdMap.set(keyOfId(decl.id), name);
      if (typeAst!.id !== undefined) this.namedTypeIdMap.set(keyOfId(typeAst!.id), name);
    }

    for (const decl of typedefDecls) {
      if (!canonicalDeclIds.has(keyOfId(decl.id))) continue;
      const name = String(decl.name);
      const typeAst = asRecord(decl.type)!;
      const kind = typeAst.kind;
      if (kind === "rec") {
        const fields = this.extractRowFields(typeAst, decl, name);
        const irFields = fields.map((field) => ({
          name: field.fieldName,
          type: this.lowerType(field.fieldType, decl, undefined),
        }));
        const seen = new Set<string>();
        for (const field of irFields) {
          if (seen.has(field.name)) {
            this.fail(
              "E_DUPLICATE_FIELD",
              `Duplicate field "${field.name}" in record type "${name}".`,
              decl,
              { definition: name },
            );
          }
          seen.add(field.name);
        }
        const irType: IrNamedType = { kind: "record", id: name, name, fields: irFields };
        this.namedTypes.push(irType);
        this.namedTypeById.set(name, irType);
        const map = new Map<string, IrType>();
        for (const field of irFields) map.set(field.name, field.type);
        this.recordFields.set(name, map);
        const sig = `rec{${irFields
          .map((f) => `${f.name}:${typeSignature(f.type)}`)
          .sort()
          .join(",")}}`;
        this.namedTypeSignatures.set(name, sig);
      } else if (kind === "sum") {
        const fields = this.extractRowFields(typeAst, decl, name);
        if (fields.length === 0) {
          this.fail(
            "E_UNSUPPORTED_TYPE",
            `Variant type "${name}" must declare at least one case.`,
            decl,
            { definition: name },
          );
        }
        const cases = fields.map((field) => ({
          tag: field.fieldName,
          payload: this.lowerType(field.fieldType, decl, undefined),
        }));
        const seen = new Set<string>();
        for (const c of cases) {
          if (seen.has(c.tag)) {
            this.fail(
              "E_DUPLICATE_TAG",
              `Duplicate case "${c.tag}" in variant type "${name}".`,
              decl,
              { definition: name },
            );
          }
          seen.add(c.tag);
        }
        const irType: IrNamedType = { kind: "variant", id: name, name, cases };
        this.namedTypes.push(irType);
        this.namedTypeById.set(name, irType);
        const map = new Map<string, IrType>();
        for (const c of cases) map.set(c.tag, c.payload);
        this.variantCases.set(name, map);
        for (const c of cases) {
          if (this.constructorInfoByName.has(c.tag)) {
            this.fail(
              "E_DUPLICATE_TAG",
              `Variant constructor name "${c.tag}" is declared by multiple variant types.`,
              decl,
              { definition: name },
            );
          }
          const info: ConstructorInfo = {
            typeName: name,
            tag: c.tag,
            payloadType: c.payload,
            arity: c.payload.kind === "unit" ? 0 : 1,
          };
          this.constructorInfoByName.set(c.tag, info);
        }
        const sig = `sum{${cases
          .map((c) => `${c.tag}:${typeSignature(c.payload)}`)
          .sort()
          .join(",")}}`;
        this.namedTypeSignatures.set(name, sig);
      } else {
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Unsupported typedef "${name}" of kind "${String(kind)}". Only record and variant types are supported.`,
          decl,
          { definition: name },
        );
      }
    }
  }

  private extractRowFields(
    typeAst: QuintNode,
    decl: QuintNode,
    typeName: string,
  ): Array<{ fieldName: string; fieldType: QuintNode }> {
    const fields = asRecord(typeAst.fields);
    if (!fields || fields.kind !== "row") {
      this.fail(
        "E_UNSUPPORTED_TYPE",
        `Malformed fields in typedef "${typeName}".`,
        decl,
        { definition: typeName },
      );
    }
    const other = asRecord(fields.other);
    if (other && other.kind !== "empty") {
      this.fail(
        "E_UNSUPPORTED_TYPE",
        `Open row type in typedef "${typeName}" is not supported.`,
        decl,
        { definition: typeName },
      );
    }
    const result: Array<{ fieldName: string; fieldType: QuintNode }> = [];
    for (const raw of asArray(fields.fields)) {
      const field = asRecord(raw);
      if (!field) continue;
      const fieldType = asRecord(field.fieldType);
      if (!fieldType) {
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Malformed field "${String(field.fieldName)}" in typedef "${typeName}".`,
          decl,
          { definition: typeName },
        );
      }
      result.push({ fieldName: String(field.fieldName), fieldType: fieldType! });
    }
    return result;
  }

  private buildConstructors(): void {
    for (const decl of this.declarations) {
      if (decl.kind !== "def") continue;
      if (decl.qualifier !== "val" && decl.qualifier !== "def") continue;
      const name = String(decl.name);
      const info = this.constructorInfoByName.get(name);
      if (!info) continue;
      const expr = asRecord(decl.expr);
      if (!expr) continue;
      const body = expr.kind === "lambda" ? asRecord(expr.expr) : expr;
      if (!body || body.kind !== "app" || body.opcode !== "variant") continue;
      const args = asArray(body.args);
      const tagNode = asRecord(args[0]);
      if (!tagNode || tagNode.kind !== "str" || tagNode.value !== info.tag) continue;
      this.constructorDeclIds.set(keyOfId(decl.id), info);
    }
  }

  private buildState(): void {
    const varDecls = this.declarations.filter((decl) => decl.kind === "var").sort(compareIds);
    for (const decl of varDecls) {
      const name = String(decl.name);
      const typeAst = asRecord(decl.typeAnnotation);
      if (!typeAst) {
        this.fail("E_UNSUPPORTED_TYPE", `Missing type annotation for state variable "${name}".`, decl, {
          definition: name,
        });
      }
      const type = this.lowerType(typeAst!, decl, undefined);
      const field: IrStateField = { id: name, name, type, traceKey: name };
      this.stateFields.push(field);
      this.stateIds.add(name);
      this.stateByDeclId.set(keyOfId(decl.id), field);
    }
  }

  private stateIdFromNameNode(node: QuintNode, ctx: LowerContext, purpose: string): string {
    if (node.kind !== "name") {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Assignment target in ${purpose} must be a state variable name.`,
        ctx,
        node,
      );
    }
    const target = this.resolveTarget(node);
    if (!target || target.kind !== "var") {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Assignment target "${String(node.name ?? "?")}" in ${purpose} is not a state variable.`,
        ctx,
        node,
      );
    }
    const fieldId = String(target.name);
    if (!this.stateIds.has(fieldId)) {
      this.failCtx(
        "E_UNKNOWN_STATE_FIELD",
        `Assignment target "${fieldId}" is not a declared state field.`,
        ctx,
        node,
      );
    }
    return fieldId;
  }

  private functionSignature(decl: QuintNode, definitionName: string): FunctionSignature {
    const expr = asRecord(decl.expr);
    let paramsNodes: unknown[] = [];
    let bodyNode: QuintNode | undefined;
    let lambdaId: string | undefined;
    if (expr && expr.kind === "lambda") {
      paramsNodes = asArray(expr.params);
      bodyNode = asRecord(expr.expr);
      lambdaId = expr.id !== undefined ? keyOfId(expr.id) : undefined;
      if (!bodyNode) {
        this.fail(
          "E_UNSUPPORTED_CONSTRUCT",
          `Malformed lambda body for "${definitionName}".`,
          decl,
          { definition: definitionName },
        );
      }
    } else {
      bodyNode = expr;
    }
    if (!bodyNode) {
      this.fail(
        "E_UNSUPPORTED_CONSTRUCT",
        `Missing body expression for definition "${definitionName}".`,
        decl,
        { definition: definitionName },
      );
    }

    const params: FunctionParamInfo[] = [];
    const seenIds = new Set<string>();
    for (const rawParam of paramsNodes) {
      const param = asRecord(rawParam);
      if (!param) continue;
      const rawName = String(param.name);
      const irName = originalParamName(rawName, lambdaId);
      if (irName.length === 0) {
        this.fail(
          "E_UNSUPPORTED_CONSTRUCT",
          `Empty parameter name in definition "${definitionName}".`,
          decl,
          { definition: definitionName },
        );
      }
      if (seenIds.has(irName)) {
        this.fail(
          "E_DUPLICATE_PARAMETER",
          `Duplicate parameter "${irName}" in definition "${definitionName}".`,
          decl,
          { definition: definitionName },
        );
      }
      seenIds.add(irName);
      const typeAst = asRecord(param.typeAnnotation);
      if (!typeAst) {
        this.fail(
          "E_UNSUPPORTED_TYPE",
          `Missing type annotation for parameter "${irName}" in definition "${definitionName}".`,
          decl,
          { definition: definitionName },
        );
      }
      const type = this.lowerType(typeAst!, decl, undefined);
      params.push({
        declParamIdKey: keyOfId(param.id),
        id: irName,
        name: irName,
        type,
      });
    }
    return { params, bodyNode: bodyNode! };
  }

  private lowerExpression(node: QuintNode, ctx: LowerContext): IrExpression {
    if (!node || typeof node !== "object") {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed Quint expression node.", ctx);
    }
    switch (node.kind) {
      case "int":
        return {
          kind: "integer",
          type: this.lowerExprType(node, ctx),
          value: this.canonicalInteger(node.value, node, ctx),
        };
      case "bool":
        return {
          kind: "boolean",
          type: this.lowerExprType(node, ctx),
          value: Boolean(node.value),
        };
      case "str":
        return {
          kind: "string",
          type: this.lowerExprType(node, ctx),
          value: String(node.value),
        };
      case "name":
        return this.lowerName(node, ctx);
      case "app":
        return this.lowerApp(node, ctx);
      case "let":
        return this.lowerLet(node, ctx);
      case "lambda":
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          "Lambda expressions are not supported as nested values.",
          ctx,
          node,
        );
      default:
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `Unsupported Quint expression kind "${String(node.kind)}".`,
          ctx,
          node,
        );
    }
  }

  private canonicalInteger(raw: unknown, node: QuintNode, ctx: LowerContext): string {
    if (typeof raw === "bigint") return raw.toString();
    if (typeof raw === "string") {
      if (!/^-?[0-9]+$/.test(raw)) {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `Non-integer Quint integer literal ${JSON.stringify(raw)}.`,
          ctx,
          node,
        );
      }
      return BigInt(raw).toString();
    }
    if (typeof raw === "number") {
      if (!Number.isSafeInteger(raw)) {
        this.failCtx(
          "E_INTEGER_PRECISION",
          `Integer literal ${String(raw)} is outside the safe integer range and was not parsed losslessly.`,
          ctx,
          node,
        );
      }
      return BigInt(raw).toString();
    }
    this.failCtx(
      "E_UNSUPPORTED_CONSTRUCT",
      `Unsupported Quint integer literal representation: ${String(raw)}.`,
      ctx,
      node,
    );
  }

  private unitExpression(): IrExpression {
    return { kind: "unit", type: { kind: "unit" } };
  }

  private booleanLiteral(value: boolean): IrExpression {
    return { kind: "boolean", type: { kind: "bool" }, value };
  }

  private lowerName(node: QuintNode, ctx: LowerContext): IrExpression {
    const target = this.resolveTarget(node);
    if (!target) {
      this.failCtx(
        "E_UNRESOLVED_NAME",
        `Unable to resolve name "${String(node.name ?? "?")}".`,
        ctx,
        node,
      );
    }
    const targetIdKey = target!.id !== undefined ? keyOfId(target!.id) : undefined;

    if (target!.kind === "var") {
      if (!ctx.allowStateRefs) {
        const code = ctx.contextKind === "initial" ? "E_STATE_REF_IN_INIT" : "E_STATE_REF_NOT_ALLOWED";
        this.failCtx(
          code,
          `State variable "${String(target!.name)}" cannot be referenced in ${ctx.contextKind} context.`,
          ctx,
          node,
        );
      }
      const fieldId = String(target!.name);
      if (!this.stateIds.has(fieldId)) {
        this.failCtx(
          "E_UNKNOWN_STATE_FIELD",
          `Reference to unknown state field "${fieldId}".`,
          ctx,
          node,
        );
      }
      return {
        kind: "stateRef",
        type: this.lowerExprType(node, ctx),
        id: fieldId,
      };
    }

    if (target!.kind === "param") {
      if (targetIdKey !== undefined && ctx.locals.has(targetIdKey)) {
        const local = ctx.locals.get(targetIdKey)!;
        return {
          kind: "localRef",
          type: this.lowerExprType(node, ctx),
          id: local.id,
        };
      }
      if (targetIdKey !== undefined && ctx.paramExpressions?.has(targetIdKey)) {
        return ctx.paramExpressions.get(targetIdKey)!;
      }
      const param = targetIdKey !== undefined ? ctx.params.get(targetIdKey) : undefined;
      if (!param) {
        this.failCtx(
          "E_UNRESOLVED_PARAMETER",
          `Parameter "${String(node.name ?? "?")}" is not in scope in ${ctx.contextKind} context.`,
          ctx,
          node,
        );
      }
      return {
        kind: "paramRef",
        type: this.lowerExprType(node, ctx),
        id: param!.id,
      };
    }

    if (target!.kind === "def") {
      if (targetIdKey !== undefined && ctx.locals.has(targetIdKey)) {
        const local = ctx.locals.get(targetIdKey)!;
        return {
          kind: "localRef",
          type: this.lowerExprType(node, ctx),
          id: local.id,
        };
      }

      const constructorInfo =
        targetIdKey !== undefined ? this.constructorDeclIds.get(targetIdKey) : undefined;
      if (constructorInfo) {
        if (constructorInfo.arity !== 0) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Variant constructor "${constructorInfo.tag}" requires a payload argument.`,
            ctx,
            node,
          );
        }
        return {
          kind: "variant",
          type: { kind: "typeRef", id: constructorInfo.typeName },
          tag: constructorInfo.tag,
          payload: this.unitExpression(),
        };
      }

      const decl = this.resolveTopLevelDecl(target);
      if (decl && decl.kind === "def") {
        const qualifier = decl.qualifier;
        if (qualifier === "val" || qualifier === "pureval") {
          const def = this.ensureDefinition(decl, ctx);
          return {
            kind: "defRef",
            type: this.lowerExprType(node, ctx),
            id: def.name,
          };
        }
        if (qualifier === "puredef" || qualifier === "def") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Function "${String(decl.name)}" cannot be referenced without application (higher-order values are not supported).`,
            ctx,
            node,
          );
        }
        if (qualifier === "action") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Action "${String(decl.name)}" cannot be referenced inside a value expression.`,
            ctx,
            node,
          );
        }
        if (qualifier === "nondet") {
          this.failCtx(
            "E_UNSUPPORTED_NONDET",
            `Nondeterministic binding "${String(decl.name)}" cannot be used in this expression.`,
            ctx,
            node,
          );
        }
      }
    }

    if (target!.kind === "nondet") {
      this.failCtx(
        "E_UNSUPPORTED_NONDET",
        `Nondeterministic binding "${String(node.name ?? "?")}" cannot be used in this expression.`,
        ctx,
        node,
      );
    }

    this.failCtx(
      "E_UNSUPPORTED_CONSTRUCT",
      `Unsupported name reference "${String(node.name ?? "?")}" to ${String(target!.kind)}.`,
      ctx,
      node,
    );
  }

  private lowerApp(node: QuintNode, ctx: LowerContext): IrExpression {
    const opcode = String(node.opcode);
    const args = asArray(node.args).map((arg) => asRecord(arg)!);

    const binary = (
      op:
        | "add"
        | "sub"
        | "mul"
        | "div"
        | "mod"
        | "pow"
        | "eq"
        | "neq"
        | "lt"
        | "lte"
        | "gt"
        | "gte"
        | "and"
        | "or"
        | "implies"
        | "iff",
    ): IrExpression => {
      if (args.length !== 2) {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `Operator "${opcode}" expects 2 arguments, found ${args.length}.`,
          ctx,
          node,
        );
      }
      return {
        kind: "binary",
        type: this.lowerExprType(node, ctx),
        op,
        left: this.lowerExpression(args[0]!, ctx),
        right: this.lowerExpression(args[1]!, ctx),
      };
    };

    const booleanFold = (op: "and" | "or"): IrExpression => {
      if (args.length < 1) {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `Operator "${opcode}" expects at least 1 argument, found ${args.length}.`,
          ctx,
          node,
        );
      }
      let result = this.lowerExpression(args[0]!, ctx);
      for (let i = 1; i < args.length; i += 1) {
        result = {
          kind: "binary",
          type: this.lowerExprType(node, ctx),
          op,
          left: result,
          right: this.lowerExpression(args[i]!, ctx),
        };
      }
      return result;
    };

    switch (opcode) {
      case "iadd":
        return binary("add");
      case "isub":
        return binary("sub");
      case "imul":
        return binary("mul");
      case "idiv":
        return binary("div");
      case "imod":
        return binary("mod");
      case "ipow":
        return binary("pow");
      case "eq":
        return binary("eq");
      case "neq":
        return binary("neq");
      case "ilt":
        return binary("lt");
      case "ilte":
        return binary("lte");
      case "igt":
        return binary("gt");
      case "igte":
        return binary("gte");
      case "and":
        return booleanFold("and");
      case "or":
        return booleanFold("or");
      case "implies":
        return binary("implies");
      case "iff":
        return binary("iff");
      case "iuminus": {
        if (args.length !== 1) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Operator "iuminus" expects 1 argument, found ${args.length}.`,
            ctx,
            node,
          );
        }
        const operand = args[0]!;
        if (operand.kind === "int") {
          const value = BigInt(this.canonicalInteger(operand.value, operand, ctx));
          const negated = -value;
          return {
            kind: "integer",
            type: this.lowerExprType(node, ctx),
            value: negated === 0n ? "0" : negated.toString(),
          };
        }
        return {
          kind: "unary",
          type: this.lowerExprType(node, ctx),
          op: "neg",
          operand: this.lowerExpression(operand, ctx),
        };
      }
      case "not": {
        if (args.length !== 1) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Operator "not" expects 1 argument, found ${args.length}.`,
            ctx,
            node,
          );
        }
        return {
          kind: "unary",
          type: this.lowerExprType(node, ctx),
          op: "not",
          operand: this.lowerExpression(args[0]!, ctx),
        };
      }
      case "ite": {
        if (args.length !== 3) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Operator "ite" expects 3 arguments, found ${args.length}.`,
            ctx,
            node,
          );
        }
        return {
          kind: "if",
          type: this.lowerExprType(node, ctx),
          condition: this.lowerExpression(args[0]!, ctx),
          then: this.lowerExpression(args[1]!, ctx),
          else: this.lowerExpression(args[2]!, ctx),
        };
      }
      case "Rec": {
        if (args.length % 2 !== 0) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Record constructor has an odd number of arguments (${args.length}).`,
            ctx,
            node,
          );
        }
        const fields: Array<{ name: string; value: IrExpression }> = [];
        const seen = new Set<string>();
        for (let i = 0; i < args.length; i += 2) {
          const keyNode = args[i]!;
          const valueNode = args[i + 1]!;
          if (keyNode.kind !== "str") {
            this.failCtx(
              "E_UNSUPPORTED_CONSTRUCT",
              "Record constructor field name must be a string literal.",
              ctx,
              keyNode,
            );
          }
          const fieldName = String(keyNode.value);
          if (seen.has(fieldName)) {
            this.failCtx(
              "E_DUPLICATE_FIELD",
              `Duplicate field "${fieldName}" in record expression.`,
              ctx,
              keyNode,
            );
          }
          seen.add(fieldName);
          fields.push({ name: fieldName, value: this.lowerExpression(valueNode, ctx) });
        }
        return {
          kind: "record",
          type: this.lowerExprType(node, ctx),
          fields,
        };
      }
      case "field": {
        if (args.length !== 2 || args[1]!.kind !== "str") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Field access expects [record, "name"], found malformed arguments.`,
            ctx,
            node,
          );
        }
        return {
          kind: "field",
          type: this.lowerExprType(node, ctx),
          record: this.lowerExpression(args[0]!, ctx),
          name: String(args[1]!.value),
        };
      }
      case "variant": {
        if (args.length !== 2 || args[0]!.kind !== "str") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Variant constructor expects [tag, payload], found malformed arguments.`,
            ctx,
            node,
          );
        }
        return {
          kind: "variant",
          type: this.lowerExprType(node, ctx),
          tag: String(args[0]!.value),
          payload: this.lowerExpression(args[1]!, ctx),
        };
      }
      case "matchVariant":
        return this.lowerMatchVariant(node, args, ctx);
      case "Tup": {
        if (args.length === 0) {
          return { kind: "unit", type: this.lowerExprType(node, ctx) };
        }
        this.failCtx(
          "E_UNSUPPORTED_TYPE",
          `Tuple values with ${args.length} elements are not supported by Portable Model IR 0.2.`,
          ctx,
          node,
        );
      }
      case "oneOf": {
        const code = ctx.contextKind === "initial" ? "E_NONDET_INIT" : "E_UNSUPPORTED_NONDET";
        this.failCtx(
          code,
          `Nondeterministic oneOf is not allowed in ${ctx.contextKind} context.`,
          ctx,
          node,
        );
      }
      case "actionAll":
      case "actionAny":
      case "assign": {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `Action construct "${opcode}" cannot be used inside a value expression.`,
          ctx,
          node,
        );
      }
      case "Set":
      case "List":
      case "Map":
      case "ListAppend": {
        this.failCtx(
          "E_UNSUPPORTED_TYPE",
          `Collection construct "${opcode}" is not supported by Portable Model IR 0.2.`,
          ctx,
          node,
        );
      }
      default:
        break;
    }

    // User-defined function or variant constructor application.
    const target = this.resolveTarget(node);
    if (target && target.kind === "def") {
      const targetIdKey = keyOfId(target.id);
      const constructorInfo = this.constructorDeclIds.get(targetIdKey);
      if (constructorInfo) {
        if (args.length === 0) {
          if (constructorInfo.arity !== 0) {
            this.failCtx(
              "E_UNSUPPORTED_CONSTRUCT",
              `Variant constructor "${constructorInfo.tag}" expects a payload argument.`,
              ctx,
              node,
            );
          }
          return {
            kind: "variant",
            type: { kind: "typeRef", id: constructorInfo.typeName },
            tag: constructorInfo.tag,
            payload: this.unitExpression(),
          };
        }
        if (args.length !== 1) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Variant constructor "${constructorInfo.tag}" expects ${constructorInfo.arity} argument(s), found ${args.length}.`,
            ctx,
            node,
          );
        }
        const payload = this.lowerExpression(args[0]!, ctx);
        return {
          kind: "variant",
          type: { kind: "typeRef", id: constructorInfo.typeName },
          tag: constructorInfo.tag,
          payload,
        };
      }

      const decl = this.resolveTopLevelDecl(target);
      if (decl && decl.kind === "def") {
        if (decl.qualifier === "puredef" || decl.qualifier === "def") {
          const def = this.ensureDefinition(decl, ctx);
          if (def.kind !== "def") {
            this.failCtx(
              "E_UNSUPPORTED_CONSTRUCT",
              `"${String(decl.name)}" is not callable.`,
              ctx,
              node,
            );
          }
          if (def.parameters.length !== args.length) {
            this.failCtx(
              "E_ARITY_MISMATCH",
              `Function "${String(decl.name)}" expects ${def.parameters.length} argument(s), found ${args.length}.`,
              ctx,
              node,
            );
          }
          return {
            kind: "call",
            type: this.lowerExprType(node, ctx),
            definitionId: def.id,
            arguments: args.map((arg) => this.lowerExpression(arg, ctx)),
          };
        }
        if (decl.qualifier === "action") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Action "${String(decl.name)}" cannot be called inside a value expression.`,
            ctx,
            node,
          );
        }
        if (decl.qualifier === "nondet") {
          this.failCtx(
            "E_UNSUPPORTED_NONDET",
            `Nondeterministic binding "${String(decl.name)}" cannot be called.`,
            ctx,
            node,
          );
        }
      }
    }

    this.failCtx(
      "E_UNSUPPORTED_OPCODE",
      `Unsupported Quint operator or opcode "${opcode}".`,
      ctx,
      node,
    );
  }

  private lowerMatchVariant(
    node: QuintNode,
    args: QuintNode[],
    ctx: LowerContext,
  ): IrExpression {
    if (args.length < 3 || args.length % 2 !== 1) {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Operator "matchVariant" expects a scrutinee followed by tag/eliminator pairs, found ${args.length} argument(s).`,
        ctx,
        node,
      );
    }
    const scrutinee = this.lowerExpression(args[0]!, ctx);
    if (scrutinee.type.kind !== "typeRef") {
      this.failCtx(
        "E_TYPE_MISMATCH",
        `matchVariant scrutinee must have a named variant type, found ${scrutinee.type.kind}.`,
        ctx,
        args[0]!,
      );
    }
    const typeId = scrutinee.type.id;
    const named = this.namedTypeById.get(typeId);
    if (!named || named.kind !== "variant") {
      this.failCtx(
        "E_TYPE_MISMATCH",
        `matchVariant scrutinee type "${typeId}" is not a variant type.`,
        ctx,
        args[0]!,
      );
    }
    const declaredCases = this.variantCases.get(typeId)!;
    const cases: IrMatchCase[] = [];
    const seenTags = new Set<string>();
    let sawWildcard = false;
    for (let i = 1; i < args.length; i += 2) {
      const labelNode = args[i]!;
      const lambdaNode = args[i + 1]!;
      if (labelNode.kind !== "str") {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `matchVariant case label must be a string literal.`,
          ctx,
          labelNode,
        );
      }
      const tag = String(labelNode.value);
      if (tag === "_") {
        if (sawWildcard) {
          this.failCtx(
            "E_DUPLICATE_TAG",
            `Duplicate wildcard "_" case in matchVariant.`,
            ctx,
            labelNode,
          );
        }
        if (i !== args.length - 2) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Wildcard "_" case in matchVariant must be last.`,
            ctx,
            labelNode,
          );
        }
        sawWildcard = true;
      } else {
        if (!declaredCases.has(tag)) {
          this.failCtx(
            "E_UNKNOWN_TAG",
            `Unknown variant tag "${tag}" for type "${typeId}" in matchVariant.`,
            ctx,
            labelNode,
          );
        }
        if (seenTags.has(tag)) {
          this.failCtx(
            "E_DUPLICATE_TAG",
            `Duplicate case "${tag}" in matchVariant.`,
            ctx,
            labelNode,
          );
        }
        seenTags.add(tag);
      }
      if (lambdaNode.kind !== "lambda") {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `matchVariant case "${tag}" must be a single-parameter lambda.`,
          ctx,
          lambdaNode,
        );
      }
      const lambdaParams = asArray(lambdaNode.params)
        .map((raw) => asRecord(raw))
        .filter((raw): raw is QuintNode => raw !== undefined);
      if (lambdaParams.length !== 1) {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `matchVariant case "${tag}" must have exactly one lambda parameter, found ${lambdaParams.length}.`,
          ctx,
          lambdaNode,
        );
      }
      const param = lambdaParams[0]!;
      const bodyNode = asRecord(lambdaNode.expr);
      if (!bodyNode) {
        this.failCtx(
          "E_UNSUPPORTED_CONSTRUCT",
          `matchVariant case "${tag}" has a malformed body.`,
          ctx,
          lambdaNode,
        );
      }
      const caseLocals = new Map(ctx.locals);
      let binding: string | undefined;
      if (tag !== "_") {
        const payloadType = declaredCases.get(tag)!;
        const lambdaId = lambdaNode.id !== undefined ? keyOfId(lambdaNode.id) : undefined;
        binding = originalParamName(String(param.name), lambdaId);
        caseLocals.set(keyOfId(param.id), { id: binding, type: payloadType });
      }
      const body = this.lowerExpression(bodyNode!, { ...ctx, locals: caseLocals });
      const matchCase: IrMatchCase = { tag, body };
      if (binding !== undefined) matchCase.binding = binding;
      cases.push(matchCase);
    }
    if (!sawWildcard) {
      const missing = [...declaredCases.keys()].filter((tag) => !seenTags.has(tag));
      if (missing.length > 0) {
        this.failCtx(
          "E_INCOMPLETE_MATCH",
          `matchVariant is missing case(s) for tag(s): ${missing.join(", ")}. Add the cases or a trailing wildcard "_".`,
          ctx,
          node,
        );
      }
    }
    return {
      kind: "matchVariant",
      type: this.lowerExprType(node, ctx),
      scrutinee,
      cases,
    };
  }

  private lowerLet(node: QuintNode, ctx: LowerContext): IrExpression {
    const opdef = asRecord(node.opdef);
    if (!opdef) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding.", ctx, node);
    }
    const qualifier = String(opdef!.qualifier ?? "");
    if (qualifier === "nondet") {
      const code = ctx.contextKind === "initial" ? "E_NONDET_INIT" : "E_UNSUPPORTED_NONDET";
      this.failCtx(
        code,
        `Nondeterministic let binding is not allowed in ${ctx.contextKind} context.`,
        ctx,
        node,
      );
    }
    if (qualifier !== "val") {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Only pure val let bindings are supported (found qualifier "${qualifier}").`,
        ctx,
        node,
      );
    }
    const valueNode = asRecord(opdef!.expr);
    const bodyNode = asRecord(node.expr);
    if (!valueNode || !bodyNode) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding expression.", ctx, node);
    }
    const localId = String(opdef!.name);
    if (localId.length === 0) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Let binding has an empty name.", ctx, node);
    }
    const value = this.lowerExpression(valueNode!, ctx);
    const newLocals = new Map(ctx.locals);
    newLocals.set(keyOfId(opdef!.id), { id: localId, type: value.type });
    const bodyCtx: LowerContext = { ...ctx, locals: newLocals };
    const body = this.lowerExpression(bodyNode!, bodyCtx);
    return {
      kind: "let",
      type: body.type,
      id: localId,
      value,
      body,
    };
  }

  private ensureDefinition(decl: QuintNode, ctx: LowerContext): IrDefinition {
    const key = keyOfId(decl.id);
    if (this.constructorDeclIds.has(key)) {
      this.failCtx(
        "E_INTERNAL",
        `Variant constructor "${String(decl.name)}" was requested as a function definition.`,
        ctx,
      );
    }
    const state = this.defState.get(key);
    if (state === "visiting") {
      this.failCtx(
        "E_RECURSIVE_DEF",
        `Recursive definition dependency involving "${String(decl.name)}" is not supported.`,
        ctx,
      );
    }
    if (state === "done") {
      return this.loweredDefs.get(key)!.ir;
    }

    const name = String(decl.name);
    const existingOwner = this.definitionIdsByName.get(name);
    if (existingOwner !== undefined && existingOwner !== key) {
      this.failCtx(
        "E_DUPLICATE_DEFINITION",
        `Duplicate definition identifier "${name}".`,
        ctx,
      );
    }
    this.definitionIdsByName.set(name, key);
    this.defState.set(key, "visiting");
    try {
      const ir = this.lowerDefinition(decl);
      this.loweredDefs.set(key, { decl, ir });
      this.defState.set(key, "done");
      return ir;
    } catch (error) {
      this.defState.delete(key);
      throw error;
    }
  }

  private lowerDefinition(decl: QuintNode): IrDefinition {
    const name = String(decl.name);
    const qualifier = String(decl.qualifier);
    const fileContext = { definition: name };

    if (qualifier === "val" || qualifier === "pureval") {
      const valueNode = asRecord(decl.expr);
      if (!valueNode) {
        this.fail("E_UNSUPPORTED_CONSTRUCT", `Missing expression for val "${name}".`, decl, fileContext);
      }
      const ctx: LowerContext = {
        contextKind: "val",
        definitionName: name,
        params: new Map(),
        locals: new Map(),
        allowStateRefs: false,
      };
      const value = this.lowerExpression(valueNode!, ctx);
      return {
        kind: "val",
        id: name,
        name,
        type: value.type,
        value,
      };
    }

    if (qualifier === "puredef" || qualifier === "def") {
      const signature = this.functionSignature(decl, name);
      const ctx: LowerContext = {
        contextKind: "def",
        definitionName: name,
        params: new Map(
          signature.params.map((param) => [
            param.declParamIdKey,
            { id: param.id, type: param.type },
          ]),
        ),
        locals: new Map(),
        allowStateRefs: false,
      };
      const body = this.lowerExpression(signature.bodyNode, ctx);
      const returnTypeAst = asRecord(asRecord(decl.typeAnnotation)?.res);
      const returnType = returnTypeAst ? this.lowerType(returnTypeAst, decl, ctx) : body.type;
      const parameters: IrParameter[] = signature.params.map((param) => ({
        id: param.id,
        name: param.name,
        type: param.type,
      }));
      return {
        kind: "def",
        id: name,
        name,
        parameters,
        returnType,
        body,
      };
    }

    this.fail(
      "E_UNSUPPORTED_CONSTRUCT",
      `Unsupported reachable definition "${name}" with qualifier "${qualifier}". Only pure val/def definitions are supported.`,
      decl,
      fileContext,
    );
  }

  private parseAssignment(node: QuintNode, ctx: LowerContext, purpose: string): IrAssignment {
    const args = asArray(node.args).map((arg) => asRecord(arg)!);
    if (args.length !== 2) {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Malformed assignment in ${purpose}: expected [field, value].`,
        ctx,
        node,
      );
    }
    const fieldId = this.stateIdFromNameNode(args[0]!, ctx, purpose);
    const value = this.lowerExpression(args[1]!, ctx);
    return { fieldId, value };
  }

  private flattenActionAll(node: QuintNode, ctx: LowerContext, out: QuintNode[]): void {
    if (node.kind === "app" && node.opcode === "actionAll") {
      for (const raw of asArray(node.args)) {
        const arg = asRecord(raw);
        if (!arg) {
          this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed actionAll argument.", ctx, node);
        }
        this.flattenActionAll(arg!, ctx, out);
      }
      return;
    }
    out.push(node);
  }

  private checkCoverage(
    assignments: IrAssignment[],
    ctx: LowerContext,
    what: string,
  ): void {
    const seen = new Set<string>();
    for (const assignment of assignments) {
      if (seen.has(assignment.fieldId)) {
        this.failCtx(
          "E_DUPLICATE_UPDATE",
          `Multiple ${what} for state field "${assignment.fieldId}".`,
          ctx,
        );
      }
      seen.add(assignment.fieldId);
    }
    const missing = this.stateFields
      .map((field) => field.id)
      .filter((id) => !seen.has(id));
    if (missing.length > 0) {
      this.failCtx(
        "E_MISSING_UPDATE",
        `Missing ${what} for state field(s): ${missing.join(", ")}. Every state field must be assigned exactly once.`,
        ctx,
      );
    }
  }

  private lowerInitial(decl: QuintNode): IrAssignment[] {
    if (decl.qualifier !== "action") {
      this.fail(
        "E_UNSUPPORTED_CONSTRUCT",
        `Entrypoint "${String(decl.name)}" must be an action.`,
        decl,
        { definition: String(decl.name) },
      );
    }
    const signature = this.functionSignature(decl, String(decl.name));
    if (signature.params.length > 0) {
      this.fail(
        "E_UNSUPPORTED_INIT",
        `Parameterized init "${String(decl.name)}" is not supported; init must be deterministic and parameter-free.`,
        decl,
        { definition: String(decl.name) },
      );
    }
    const ctx: LowerContext = {
      contextKind: "initial",
      definitionName: String(decl.name),
      params: new Map(),
      locals: new Map(),
      allowStateRefs: false,
    };
    let initBody = signature.bodyNode;
    const localBindings: Array<{ id: string; value: IrExpression }> = [];
    while (initBody.kind === "let") {
      const opdef = asRecord(initBody.opdef);
      if (!opdef) {
        this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding in init.", ctx, initBody);
      }
      const qualifier = String(opdef!.qualifier ?? "");
      if (qualifier === "nondet") {
        this.failCtx(
          "E_NONDET_INIT",
          "Nondeterministic let binding is not allowed in init.",
          ctx,
          initBody,
        );
      }
      if (qualifier !== "val") {
        this.failCtx(
          "E_UNSUPPORTED_INIT",
          `Only pure val let bindings are supported in init (found qualifier "${qualifier}").`,
          ctx,
          initBody,
        );
      }
      const valueNode = asRecord(opdef!.expr);
      const nextBody = asRecord(initBody.expr);
      if (!valueNode || !nextBody) {
        this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding expression in init.", ctx, initBody);
      }
      const value = this.lowerExpression(valueNode!, ctx);
      const id = String(opdef!.name);
      if (id.length === 0) {
        this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Let binding in init has an empty name.", ctx, initBody);
      }
      localBindings.push({ id, value });
      ctx.locals.set(keyOfId(opdef!.id), { id, type: value.type });
      initBody = nextBody!;
    }
    const items: QuintNode[] = [];
    this.flattenActionAll(initBody, ctx, items);
    const assignments: IrAssignment[] = [];
    for (const item of items) {
      if (item.kind === "app" && item.opcode === "assign") {
        assignments.push(this.parseAssignment(item, ctx, "initial state"));
        continue;
      }
      if (item.kind === "app" && item.opcode === "actionAny") {
        this.failCtx(
          "E_NONDET_INIT",
          "Nondeterministic any/choice is not allowed in init.",
          ctx,
          item,
        );
      }
      if (
        item.kind === "let" &&
        asRecord(item.opdef)?.qualifier === "nondet"
      ) {
        this.failCtx(
          "E_NONDET_INIT",
          "Nondeterministic let binding is not allowed in init.",
          ctx,
          item,
        );
      }
      if (item.kind === "let" && asRecord(item.opdef)?.qualifier === "val") {
        this.failCtx(
          "E_UNSUPPORTED_INIT",
          "Local let bindings must wrap the whole init action.",
          ctx,
          item,
        );
      }
      if (item.kind === "app" && item.opcode === "ite") {
        this.failCtx(
          "E_INIT_GUARD",
          "Conditional init expressions are not allowed; init must be deterministic.",
          ctx,
          item,
        );
      }
      this.failCtx(
        "E_INIT_GUARD",
        "Guards are not allowed in init; init must only assign every state field once.",
        ctx,
        item,
      );
    }
    for (const assignment of assignments) {
      let value = assignment.value;
      for (let i = localBindings.length - 1; i >= 0; i -= 1) {
        const binding = localBindings[i]!;
        value = {
          kind: "let",
          type: value.type,
          id: binding.id,
          value: binding.value,
          body: value,
        };
      }
      assignment.value = value;
    }
    this.checkCoverage(assignments, ctx, "initial assignment");
    return assignments;
  }

  private emptyActionEffect(): ActionEffect {
    return { guards: [], updates: new Map() };
  }

  private actionConjunction(guards: IrExpression[]): IrExpression {
    if (guards.length === 0) return this.booleanLiteral(true);
    let guard = guards[0]!;
    for (let i = 1; i < guards.length; i += 1) {
      guard = {
        kind: "binary",
        type: { kind: "bool" },
        op: "and",
        left: guard,
        right: guards[i]!,
      };
    }
    return guard;
  }

  private mergeActionEffects(
    target: ActionEffect,
    incoming: ActionEffect,
    ctx: LowerContext,
    actionName: string,
    node: QuintNode,
  ): void {
    for (const guard of incoming.guards) target.guards.push(guard);
    for (const [fieldId, value] of incoming.updates) {
      if (target.updates.has(fieldId)) {
        this.failCtx(
          "E_DUPLICATE_UPDATE",
          `Multiple updates to state field "${fieldId}" in action "${actionName}".`,
          ctx,
          node,
        );
      }
      target.updates.set(fieldId, value);
    }
  }

  private wrapLetAround(expression: IrExpression, id: string, value: IrExpression): IrExpression {
    return {
      kind: "let",
      type: expression.type,
      id,
      value,
      body: expression,
    };
  }

  private mergeConditionalEffect(
    condition: IrExpression,
    thenEffect: ActionEffect,
    elseEffect: ActionEffect,
    ctx: LowerContext,
    actionName: string,
    node: QuintNode,
  ): ActionEffect {
    const thenFields = [...thenEffect.updates.keys()];
    const elseFields = new Set(elseEffect.updates.keys());
    if (
      thenFields.length !== elseFields.size ||
      thenFields.some((fieldId) => !elseFields.has(fieldId))
    ) {
      this.failCtx(
        "E_CONDITIONAL_UPDATE",
        `Conditional action branches in action "${actionName}" must update the same state fields.`,
        ctx,
        node,
      );
    }
    const thenGuard = this.actionConjunction(thenEffect.guards);
    const elseGuard = this.actionConjunction(elseEffect.guards);
    const isTrueLiteral = (expression: IrExpression): boolean =>
      expression.kind === "boolean" && expression.value === true;
    const guards: IrExpression[] = [];
    if (!(isTrueLiteral(thenGuard) && isTrueLiteral(elseGuard))) {
      guards.push({
        kind: "if",
        type: { kind: "bool" },
        condition,
        then: thenGuard,
        else: elseGuard,
      });
    }
    const updates = new Map<string, IrExpression>();
    for (const fieldId of thenFields) {
      const thenValue = thenEffect.updates.get(fieldId)!;
      const elseValue = elseEffect.updates.get(fieldId)!;
      updates.set(fieldId, {
        kind: "if",
        type: thenValue.type,
        condition,
        then: thenValue,
        else: elseValue,
      });
    }
    return { guards, updates };
  }

  private lowerActionLet(
    node: QuintNode,
    ctx: LowerContext,
    actionName: string,
    actionStack: Set<string>,
  ): ActionEffect {
    const opdef = asRecord(node.opdef);
    if (!opdef) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding in action.", ctx, node);
    }
    const qualifier = String(opdef!.qualifier ?? "");
    if (qualifier === "nondet") {
      this.failCtx(
        "E_UNSUPPORTED_NONDET",
        `Nondeterministic bindings are only supported in step actions, not in action "${actionName}".`,
        ctx,
        node,
      );
    }
    if (qualifier !== "val") {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Only pure val let bindings are supported in action "${actionName}" (found qualifier "${qualifier}").`,
        ctx,
        node,
      );
    }
    const valueNode = asRecord(opdef!.expr);
    const bodyNode = asRecord(node.expr);
    if (!valueNode || !bodyNode) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding expression in action.", ctx, node);
    }
    const localId = String(opdef!.name);
    if (localId.length === 0) {
      this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Let binding in action has an empty name.", ctx, node);
    }
    const value = this.lowerExpression(valueNode!, ctx);
    const newLocals = new Map(ctx.locals);
    newLocals.set(keyOfId(opdef!.id), { id: localId, type: value.type });
    const bodyCtx: LowerContext = { ...ctx, locals: newLocals };
    const effect = this.lowerActionNode(bodyNode!, bodyCtx, actionName, actionStack);
    return {
      guards: effect.guards.map((guard) => this.wrapLetAround(guard, localId, value)),
      updates: new Map(
        [...effect.updates].map(([fieldId, updateValue]) => [
          fieldId,
          this.wrapLetAround(updateValue, localId, value),
        ]),
      ),
    };
  }

  private resolveActionCallTarget(
    node: QuintNode,
  ): { decl: QuintNode; args: QuintNode[] } | undefined {
    let target: QuintNode | undefined;
    let args: QuintNode[] = [];
    if (node.kind === "name") {
      target = this.resolveTarget(node);
    } else if (node.kind === "app") {
      const opcode = String(node.opcode);
      if (
        opcode === "actionAny" ||
        opcode === "actionAll" ||
        opcode === "assign" ||
        opcode === "ite" ||
        opcode === "oneOf"
      ) {
        return undefined;
      }
      target = this.resolveTarget(node);
      args = asArray(node.args)
        .map((arg) => asRecord(arg))
        .filter((arg): arg is QuintNode => arg !== undefined);
    } else {
      return undefined;
    }
    if (!target || target.kind !== "def" || target.qualifier !== "action") return undefined;
    const decl = this.resolveTopLevelDecl(target);
    if (!decl || decl.kind !== "def" || decl.qualifier !== "action") return undefined;
    return { decl, args };
  }

  private lowerActionCall(
    node: QuintNode,
    decl: QuintNode,
    args: QuintNode[],
    ctx: LowerContext,
    actionName: string,
    actionStack: Set<string>,
  ): ActionEffect {
    const calleeName = String(decl.name);
    const calleeKey = decl.id !== undefined ? keyOfId(decl.id) : calleeName;
    if (actionStack.has(calleeKey)) {
      this.failCtx(
        "E_RECURSIVE_DEF",
        `Recursive action composition involving "${calleeName}" is not supported.`,
        ctx,
        node,
      );
    }
    const signature = this.functionSignature(decl, calleeName);
    if (args.length !== signature.params.length) {
      this.failCtx(
        "E_ARITY_MISMATCH",
        `Action "${calleeName}" expects ${signature.params.length} argument(s), found ${args.length}.`,
        ctx,
        node,
      );
    }
    const paramExpressions = new Map<string, IrExpression>();
    for (let i = 0; i < signature.params.length; i += 1) {
      const param = signature.params[i]!;
      paramExpressions.set(param.declParamIdKey, this.lowerExpression(args[i]!, ctx));
    }
    const calleeCtx: LowerContext = {
      contextKind: "action",
      definitionName: calleeName,
      params: new Map(),
      locals: new Map(),
      allowStateRefs: true,
      paramExpressions,
    };
    const nextStack = new Set(actionStack);
    nextStack.add(calleeKey);
    return this.lowerActionNode(signature.bodyNode, calleeCtx, calleeName, nextStack);
  }

  private lowerActionNode(
    node: QuintNode,
    ctx: LowerContext,
    actionName: string,
    actionStack: Set<string>,
  ): ActionEffect {
    if (node.kind === "let") {
      return this.lowerActionLet(node, ctx, actionName, actionStack);
    }
    if (node.kind === "lambda") {
      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Nested lambda in action "${actionName}" is not supported.`,
        ctx,
        node,
      );
    }
    if (node.kind === "app") {
      const opcode = String(node.opcode);
      if (opcode === "actionAll") {
        const effect = this.emptyActionEffect();
        for (const raw of asArray(node.args)) {
          const arg = asRecord(raw);
          if (!arg) {
            this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed actionAll argument.", ctx, node);
          }
          const incoming = this.lowerActionNode(arg!, ctx, actionName, actionStack);
          this.mergeActionEffects(effect, incoming, ctx, actionName, arg!);
        }
        return effect;
      }
      if (opcode === "assign") {
        const assignment = this.parseAssignment(node, ctx, `action "${actionName}"`);
        const effect = this.emptyActionEffect();
        effect.updates.set(assignment.fieldId, assignment.value);
        return effect;
      }
      if (opcode === "ite") {
        const args = asArray(node.args).map((arg) => asRecord(arg)!);
        if (args.length !== 3) {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Conditional action expects 3 arguments, found ${args.length}.`,
            ctx,
            node,
          );
        }
        const condition = this.lowerExpression(args[0]!, ctx);
        if (condition.type.kind !== "bool") {
          this.failCtx(
            "E_TYPE_MISMATCH",
            `Conditional action condition in action "${actionName}" must have type bool, found ${condition.type.kind}.`,
            ctx,
            args[0]!,
          );
        }
        const thenEffect = this.lowerActionNode(args[1]!, ctx, actionName, actionStack);
        const elseEffect = this.lowerActionNode(args[2]!, ctx, actionName, actionStack);
        return this.mergeConditionalEffect(
          condition,
          thenEffect,
          elseEffect,
          ctx,
          actionName,
          node,
        );
      }
      if (opcode === "actionAny") {
        this.failCtx(
          "E_NESTED_ANY",
          `Nested any is not supported in action "${actionName}".`,
          ctx,
          node,
        );
      }
      if (opcode === "oneOf") {
        this.failCtx(
          "E_UNSUPPORTED_NONDET",
          "Nondeterministic oneOf is not allowed in an action body.",
          ctx,
          node,
        );
      }
    }
    const actionCall = this.resolveActionCallTarget(node);
    if (actionCall) {
      return this.lowerActionCall(
        node,
        actionCall.decl,
        actionCall.args,
        ctx,
        actionName,
        actionStack,
      );
    }
    const guard = this.lowerExpression(node, ctx);
    if (guard.type.kind !== "bool") {
      this.failCtx(
        "E_TYPE_MISMATCH",
        `Guard expression in action "${actionName}" must have type bool, found ${guard.type.kind}.`,
        ctx,
        node,
      );
    }
    const effect = this.emptyActionEffect();
    effect.guards.push(guard);
    return effect;
  }

  private lowerActionBody(decl: QuintNode, inputs: IrTraceInput[]): IrAction {
    const actionName = String(decl.name);
    const signature = this.functionSignature(decl, actionName);
    const parameters: IrParameter[] = signature.params.map((param) => ({
      id: param.id,
      name: param.name,
      type: param.type,
    }));
    const ctx: LowerContext = {
      contextKind: "action",
      definitionName: actionName,
      params: new Map(
        signature.params.map((param) => [
          param.declParamIdKey,
          { id: param.id, type: param.type },
        ]),
      ),
      locals: new Map(),
      allowStateRefs: true,
    };
    const actionStack = new Set<string>();
    if (decl.id !== undefined) actionStack.add(keyOfId(decl.id));
    else actionStack.add(actionName);
    const effect = this.lowerActionNode(signature.bodyNode, ctx, actionName, actionStack);
    const updates: IrAssignment[] = [...effect.updates].map(([fieldId, value]) => ({
      fieldId,
      value,
    }));
    this.checkCoverage(updates, ctx, "update");
    const guard = this.actionConjunction(effect.guards);

    return {
      id: actionName,
      name: actionName,
      parameters,
      guard,
      updates,
      trace: {
        actionName,
        inputs,
      },
    };
  }

  private resolveActionInvocation(
    decl: QuintNode,
    args: QuintNode[],
    scope: Map<string, string>,
    node: QuintNode,
    ctx: LowerContext,
  ): ActionInvocation {
    const actionName = String(decl.name);
    const signature = this.functionSignature(decl, actionName);
    if (args.length !== signature.params.length) {
      this.failCtx(
        "E_ARITY_MISMATCH",
        `Action "${actionName}" expects ${signature.params.length} argument(s), found ${args.length}.`,
        ctx,
        node,
      );
    }
    const inputs: IrTraceInput[] = [];
    for (let i = 0; i < signature.params.length; i += 1) {
      const param = signature.params[i]!;
      const arg = args[i]!;
      if (arg.kind !== "name") {
        this.failCtx(
          "E_AMBIGUOUS_NONDET",
          `Argument ${i + 1} of action "${actionName}" must be a direct nondet binding reference; derived expressions cannot be reconstructed from trace metadata.`,
          ctx,
          arg,
        );
      }
      const target = this.resolveTarget(arg);
      if (!target || target.id === undefined) {
        this.failCtx(
          "E_AMBIGUOUS_NONDET",
          `Unable to resolve argument "${String(arg.name ?? "?")}" of action "${actionName}" to a nondet binding.`,
          ctx,
          arg,
        );
      }
      const targetKey = keyOfId(target!.id);
      let nondetKey = scope.get(targetKey);
      if (nondetKey === undefined && target!.kind === "def" && target!.qualifier === "nondet") {
        const topDecl = this.resolveTopLevelDecl(target);
        const expr = asRecord(topDecl?.expr);
        if (topDecl && expr && expr.kind === "app" && expr.opcode === "oneOf") {
          nondetKey = String(topDecl.name);
        } else {
          this.failCtx(
            "E_UNSUPPORTED_NONDET",
            `Top-level nondet binding "${String(target!.name)}" must be defined with oneOf(...).`,
            ctx,
            arg,
          );
        }
      }
      if (nondetKey === undefined) {
        this.failCtx(
          "E_AMBIGUOUS_NONDET",
          `Argument "${String(arg.name ?? "?")}" of action "${actionName}" is not bound to a nondet input in this branch.`,
          ctx,
          arg,
        );
      }
      inputs.push({ parameterId: param.id, nondetKey: nondetKey! });
    }
    return { decl, signature, inputs };
  }

  private resolveActionCallNode(
    node: QuintNode,
    scope: Map<string, string>,
    ctx: LowerContext,
  ): ActionInvocation | undefined {
    let target: QuintNode | undefined;
    let args: QuintNode[] = [];
    if (node.kind === "name") {
      target = this.resolveTarget(node);
    } else if (node.kind === "app") {
      const opcode = String(node.opcode);
      if (
        opcode === "actionAny" ||
        opcode === "actionAll" ||
        opcode === "assign" ||
        opcode === "ite"
      ) {
        return undefined;
      }
      target = this.resolveTarget(node);
      args = asArray(node.args).map((arg) => asRecord(arg)!);
    } else {
      return undefined;
    }
    if (!target || target.kind !== "def" || target.qualifier !== "action") {
      return undefined;
    }
    const decl = this.resolveTopLevelDecl(target);
    if (!decl || decl.kind !== "def" || decl.qualifier !== "action") {
      return undefined;
    }
    return this.resolveActionInvocation(decl, args, scope, node, ctx);
  }

  private validateNondetDomain(expr: QuintNode, ctx: LowerContext, node: QuintNode): void {
    if (expr.kind !== "app" || expr.opcode !== "oneOf") {
      this.failCtx(
        "E_UNSUPPORTED_NONDET",
        `Nondet binding "${String(asRecord(node.opdef)?.name ?? "?")}" must use oneOf(...) with a finite choice domain.`,
        ctx,
        node,
      );
    }
    const args = asArray(expr.args).map((arg) => asRecord(arg));
    const domain = args.length === 1 ? args[0] : undefined;
    if (!domain || domain.kind !== "app" || domain.opcode !== "Set") {
      this.failCtx(
        "E_UNSUPPORTED_NONDET",
        `Nondet binding "${String(asRecord(node.opdef)?.name ?? "?")}" requires oneOf(Set(...)) with literal choices in Portable Model IR 0.2.`,
        ctx,
        node,
      );
    }
    const checkLiteral = (value: QuintNode | undefined): void => {
      if (!value) {
        this.failCtx("E_UNSUPPORTED_NONDET", "Malformed nondet choice domain.", ctx, node);
      }
      if (this.isFiniteLiteralChoice(value!, ctx)) {
        this.lowerExpression(value!, ctx);
        return;
      }
      this.failCtx(
        "E_UNSUPPORTED_NONDET",
        `Unsupported choice in nondet domain (kind "${String(value!.kind)}"). ` +
          "Only finite literal int/bool/str/unit/variant/record choices are supported.",
        ctx,
        value!,
      );
    };
    for (const choice of asArray(domain.args)) {
      checkLiteral(asRecord(choice));
    }
  }

  private isFiniteLiteralChoice(value: QuintNode, ctx: LowerContext): boolean {
    if (value.kind === "int") {
      this.canonicalInteger(value.value, value, ctx);
      return true;
    }
    if (value.kind === "bool" || value.kind === "str") return true;
    if (value.kind === "name") {
      const target = this.resolveTarget(value);
      if (!target || target.kind !== "def" || target.id === undefined) return false;
      const constructor = this.constructorDeclIds.get(keyOfId(target.id));
      return constructor !== undefined && constructor.arity === 0;
    }
    if (value.kind !== "app") return false;

    const args = asArray(value.args).map((arg) => asRecord(arg));
    if (value.opcode === "iuminus") {
      if (args.length !== 1 || args[0]?.kind !== "int") return false;
      this.canonicalInteger(args[0].value, args[0], ctx);
      return true;
    }
    if (value.opcode === "Tup") return args.length === 0;
    if (value.opcode === "Rec") {
      if (args.length === 0 || args.length % 2 !== 0) return false;
      const names = new Set<string>();
      for (let index = 0; index < args.length; index += 2) {
        const key = args[index];
        const fieldValue = args[index + 1];
        if (!key || key.kind !== "str" || !fieldValue) return false;
        const name = String(key.value);
        if (names.has(name)) return false;
        names.add(name);
        if (!this.isFiniteLiteralChoice(fieldValue, ctx)) return false;
      }
      return true;
    }
    if (value.opcode === "variant") {
      return (
        args.length === 2 &&
        args[0]?.kind === "str" &&
        args[1] !== undefined &&
        this.isFiniteLiteralChoice(args[1], ctx)
      );
    }

    const target = this.resolveTarget(value);
    if (!target || target.kind !== "def" || target.id === undefined) return false;
    const constructor = this.constructorDeclIds.get(keyOfId(target.id));
    if (!constructor) return false;
    if (constructor.arity === 0) return args.length === 0;
    return (
      constructor.arity === 1 &&
      args.length === 1 &&
      args[0] !== undefined &&
      this.isFiniteLiteralChoice(args[0], ctx)
    );
  }

  private extractStep(decl: QuintNode): ActionInvocation[] {
    if (decl.qualifier !== "action") {
      this.fail(
        "E_UNSUPPORTED_CONSTRUCT",
        `Step entrypoint "${String(decl.name)}" must be an action.`,
        decl,
        { definition: String(decl.name) },
      );
    }
    const signature = this.functionSignature(decl, String(decl.name));
    if (signature.params.length > 0) {
      this.fail(
        "E_UNSUPPORTED_CONSTRUCT",
        `Parameterized step "${String(decl.name)}" is not supported.`,
        decl,
        { definition: String(decl.name) },
      );
    }
    const ctx: LowerContext = {
      contextKind: "action",
      definitionName: String(decl.name),
      params: new Map(),
      locals: new Map(),
      allowStateRefs: true,
    };
    const invocations: ActionInvocation[] = [];
    const seenActionIds = new Set<string>();

    const recordInvocation = (invocation: ActionInvocation): void => {
      const key = keyOfId(invocation.decl.id);
      if (seenActionIds.has(key)) {
        this.failCtx(
          "E_AMBIGUOUS_NONDET",
          `Action "${String(invocation.decl.name)}" is referenced more than once in step; trace actionName must be unique.`,
          ctx,
          invocation.decl,
        );
      }
      seenActionIds.add(key);
      invocations.push(invocation);
    };

    const visit = (node: QuintNode, scope: Map<string, string>, branchMode: boolean): void => {
      if (node.kind === "let") {
        const opdef = asRecord(node.opdef);
        if (!opdef) {
          this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let binding in step.", ctx, node);
        }
        if (opdef!.qualifier !== "nondet") {
          this.failCtx(
            "E_UNSUPPORTED_CONSTRUCT",
            `Only nondet bindings are supported in step (found "${String(opdef!.qualifier)}").`,
            ctx,
            node,
          );
        }
        const expr = asRecord(opdef!.expr);
        if (!expr || expr.kind !== "app" || expr.opcode !== "oneOf") {
          this.failCtx(
            "E_UNSUPPORTED_NONDET",
            `Nondet binding "${String(opdef!.name)}" must use oneOf(...) with a finite choice domain.`,
            ctx,
            node,
          );
        }
        this.validateNondetDomain(expr!, ctx, node);
        // Quint suffixes a nondet binding with the enclosing let node id when
        // the source name shadows another binding. Trace metadata still keys
        // picks by the source name, so recover it and reject the ambiguity.
        const letNodeId = keyOfId(node.id);
        let nondetKey = String(opdef!.name);
        const shadowSuffix = `_${letNodeId}`;
        if (nondetKey.endsWith(shadowSuffix) && nondetKey.length > shadowSuffix.length) {
          nondetKey = nondetKey.slice(0, -shadowSuffix.length);
        }
        for (const existingKey of scope.values()) {
          if (existingKey === nondetKey) {
            this.failCtx(
              "E_AMBIGUOUS_NONDET",
              `Duplicate nondet binding name "${nondetKey}" creates an ambiguous trace input mapping.`,
              ctx,
              node,
            );
          }
        }
        const newScope = new Map(scope);
        newScope.set(keyOfId(opdef!.id), nondetKey);
        const body = asRecord(node.expr);
        if (!body) {
          this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed let body in step.", ctx, node);
        }
        visit(body!, newScope, branchMode);
        return;
      }

      if (node.kind === "app" && node.opcode === "actionAny") {
        if (branchMode) {
          this.failCtx(
            "E_NESTED_ANY",
            "Nested any is not supported in step.",
            ctx,
            node,
          );
        }
        for (const raw of asArray(node.args)) {
          const branch = asRecord(raw);
          if (!branch) {
            this.failCtx("E_UNSUPPORTED_CONSTRUCT", "Malformed actionAny branch.", ctx, node);
          }
          visit(branch!, scope, true);
        }
        return;
      }

      if (node.kind === "app" && (node.opcode === "actionAll" || node.opcode === "ite")) {
        this.failCtx(
          "E_ANONYMOUS_STEP_ACTION",
          `Anonymous inline action ("${String(node.opcode)}") in step is not supported; reference a named action.`,
          ctx,
          node,
        );
      }

      if (node.kind === "app" && node.opcode === "assign") {
        this.failCtx(
          "E_ANONYMOUS_STEP_ACTION",
          "Anonymous inline updates in step are not supported; reference a named action.",
          ctx,
          node,
        );
      }

      if (!branchMode && node.kind === "app") {
        // A top-level single action call is permitted.
        const invocation = this.resolveActionCallNode(node, scope, ctx);
        if (invocation) {
          recordInvocation(invocation);
          return;
        }
        const opcode = String(node.opcode);
        if (opcode === "oneOf") {
          this.failCtx("E_UNSUPPORTED_NONDET", "oneOf is not valid as a step action.", ctx, node);
        }
        this.failCtx(
          "E_ANONYMOUS_STEP_ACTION",
          `Step must select named actions via any { ... } or a single action (found opcode "${opcode}").`,
          ctx,
          node,
        );
      }

      if (node.kind === "name" || node.kind === "app") {
        const invocation = this.resolveActionCallNode(node, scope, ctx);
        if (invocation) {
          recordInvocation(invocation);
          return;
        }
        this.failCtx(
          "E_ANONYMOUS_STEP_ACTION",
          branchMode
            ? `Step branch ${JSON.stringify(node.name ?? node.opcode ?? "?")} does not reference a named action.`
            : `Step ${JSON.stringify(node.name ?? node.opcode ?? "?")} does not reference a named action.`,
          ctx,
          node,
        );
      }

      this.failCtx(
        "E_UNSUPPORTED_CONSTRUCT",
        `Unsupported construct in step expression (kind "${String(node.kind)}").`,
        ctx,
        node,
      );
    };

    visit(signature.bodyNode, new Map(), false);
    return invocations;
  }

  private findEntrypoint(name: string, role: "initial" | "step"): QuintNode {
    const matching = this.declarations.filter(
      (decl) => decl.kind === "def" && decl.name === name,
    );
    if (matching.length === 0) {
      this.fail(
        "E_MISSING_ENTRYPOINT",
        `Entrypoint ${role} action "${name}" was not found in module "${this.moduleName}".`,
        undefined,
        { definition: name },
      );
    }
    if (matching.length > 1) {
      this.fail(
        "E_AMBIGUOUS_ENTRYPOINT",
        `Entrypoint ${role} action "${name}" is declared more than once.`,
        matching[1],
        { definition: name },
      );
    }
    const decl = matching[0]!;
    if (decl.qualifier !== "action") {
      this.fail(
        "E_UNSUPPORTED_CONSTRUCT",
        `Entrypoint ${role} "${name}" must be an action (found qualifier "${String(decl.qualifier)}").`,
        decl,
        { definition: name },
      );
    }
    return decl;
  }

  private readSourceBytes(): Buffer {
    if (this.options.sourceBytes !== undefined) {
      return typeof this.options.sourceBytes === "string"
        ? Buffer.from(this.options.sourceBytes, "utf8")
        : this.options.sourceBytes;
    }
    const sourcePath = this.options.sourcePath ?? this.options.inputPath;
    const root = this.options.projectRoot ? path.resolve(this.options.projectRoot) : process.cwd();
    if (sourcePath !== undefined) {
      const abs = path.resolve(root, sourcePath);
      try {
        return readFileSync(abs);
      } catch {
        // Fall through to trying mainFile relative to the project root.
      }
    }
    const candidate = path.resolve(root, this.mainFile);
    try {
      return readFileSync(candidate);
    } catch {
      return Buffer.alloc(0);
    }
  }

  lower(): IrDocument {
    this.buildNamedTypes();
    this.buildConstructors();
    this.buildState();

    const initName = this.options.init ?? "init";
    const stepName = this.options.step ?? "step";
    const initDecl = this.findEntrypoint(initName, "initial");
    const stepDecl = this.findEntrypoint(stepName, "step");

    const initial = this.lowerInitial(initDecl);
    const invocations = this.extractStep(stepDecl);
    const actions: IrAction[] = [];
    for (const invocation of invocations) {
      actions.push(this.lowerActionBody(invocation.decl, invocation.inputs));
    }

    const definitions: IrDefinition[] = [...this.loweredDefs.values()]
      .sort((a, b) => compareIds(a.decl, b.decl))
      .map((entry) => entry.ir);

    const quintVersion = this.options.quintVersion ?? "0.35.1";
    const generatorVersion = this.options.generatorVersion ?? GENERATOR_VERSION;
    const fingerprint = computeFingerprint({
      irVersion: IR_VERSION,
      quintVersion,
      generatorVersion,
      module: this.moduleName,
      mainFile: this.mainFile,
      init: initName,
      step: stepName,
      files: [{ path: this.mainFile, bytes: this.readSourceBytes() }],
    });

    return {
      irVersion: IR_VERSION,
      module: this.moduleName,
      source: {
        quintVersion,
        generatorVersion,
        fingerprint,
        mainFile: this.mainFile,
      },
      types: this.namedTypes,
      definitions,
      state: this.stateFields,
      initial,
      actions,
    };
  }
}

/**
 * Lower a Quint compile JSON document (raw text or losslessly parsed object)
 * into Portable Model IR 0.2. Throws CompileError with structured diagnostics
 * for any unsupported or ambiguous Quint construct.
 */
export function lowerQuintJson(
  quintJson: string | Record<string, unknown>,
  options: LowerOptions = {},
): IrDocument {
  let document: QuintNode;
  if (typeof quintJson === "string") {
    const sourcePath = options.sourcePath ?? options.inputPath;
    document = parseJsonLossless(quintJson, { file: sourcePath ?? options.mainFile }) as QuintNode;
  } else {
    document = quintJson as QuintNode;
  }
  if (!document || typeof document !== "object" || Array.isArray(document)) {
    throw new CompileError(
      makeDiagnostic("E_INVALID_QUINT_JSON", "Quint compile input must be a JSON object.", {
        file: options.sourcePath ?? options.inputPath ?? options.mainFile,
      }),
    );
  }
  const lowerer = new QuintLowerer(document, options);
  return lowerer.lower();
}
