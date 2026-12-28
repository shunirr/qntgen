import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import {
  CompileError,
  compileQuintFile,
  parseJsonLossless,
  parseJsonStrict,
  validateIr,
  validateIrDiagnostics,
} from "../dist/index.js";
import {
  assertRunSucceeded,
  cleanupTempDir,
  createTempDir,
  runDartAnalyze,
  runDartGenerator,
  runDartTestAsync,
  runQuintMbt,
  writeDartPackage,
} from "./e2e-helpers.js";

export const PBT_SEED = 0x5eed1234;

function readConfiguredCount(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw.trim() === "") return fallback;
  const parsed = Number.parseInt(raw, 10);
  if (!Number.isInteger(parsed) || parsed <= 0) {
    throw new Error(`${name} must be a positive integer, found ${JSON.stringify(raw)}`);
  }
  return parsed;
}

const PBT_RUNS = readConfiguredCount("QNTGEN_PBT_RUNS", 256);
const PBT_SPECS = readConfiguredCount("QNTGEN_PBT_SPECS", 15);

function createRng(seed) {
  let state = seed >>> 0;
  return {
    next() {
      state = (state + 0x6d2b79f5) | 0;
      let t = Math.imul(state ^ (state >>> 15), 1 | state);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    },
    int(min, max) {
      return min + Math.floor(this.next() * (max - min + 1));
    },
    pick(values) {
      assert.ok(values.length > 0, "Cannot pick from an empty array");
      return values[Math.floor(this.next() * values.length)];
    },
    bool(probability = 0.5) {
      return this.next() < probability;
    },
    chance(probability) {
      return this.next() < probability;
    },
  };
}

function clone(value) {
  return structuredClone(value);
}

function plainify(value) {
  if (value === null || typeof value !== "object") return value;
  if (Array.isArray(value)) return value.map(plainify);
  const result = {};
  for (const [key, item] of Object.entries(value)) {
    result[key] = plainify(item);
  }
  return result;
}

function intType() {
  return { kind: "int" };
}
function boolType() {
  return { kind: "bool" };
}
function strType() {
  return { kind: "str" };
}
function unitType() {
  return { kind: "unit" };
}
function refType(id) {
  return { kind: "typeRef", id };
}

const SPECIAL_STRINGS = [
  "",
  "plain",
  'quote"inside',
  "back\\slash",
  "line\nbreak\ttab",
  "unicodé β → λ 🚀",
  "control\u0001char",
];

const HUGE_INTEGERS = [
  "0",
  "1",
  "-1",
  "42",
  "-99999999999999999999",
  "10000000000000000000000000000000000000000",
  "-10000000000000000000000000000000000000000",
];

function typeKey(type) {
  return type.kind === "typeRef" ? `ref:${type.id}` : type.kind;
}

// ---------------------------------------------------------------------------
// Random valid Portable Model IR AST generator.
// ---------------------------------------------------------------------------

function createIrScope(overrides = {}) {
  return {
    allowState: false,
    state: [],
    params: [],
    locals: [],
    defs: [],
    ...overrides,
  };
}

function visibleLocals(scope) {
  const seen = new Set();
  const result = [];
  for (let i = scope.locals.length - 1; i >= 0; i -= 1) {
    const local = scope.locals[i];
    if (!seen.has(local.id)) {
      seen.add(local.id);
      result.push(local);
    }
  }
  return result;
}

function generateIrExpression(rng, type, scope, depth) {
  const nonLeaf = depth > 0 && rng.chance(0.58);
  if (!nonLeaf) {
    return generateIrLeaf(rng, type, scope, depth);
  }
  const key = typeKey(type);
  if (key === "int") {
    const choice = rng.int(0, 8);
    if (choice <= 3) {
      return {
        kind: "binary",
        type: intType(),
        op: rng.pick(["add", "sub", "mul"]),
        left: generateIrExpression(rng, intType(), scope, depth - 1),
        right: generateIrExpression(rng, intType(), scope, depth - 1),
      };
    }
    if (choice === 4) {
      return {
        kind: "unary",
        type: intType(),
        op: "neg",
        operand: generateIrExpression(rng, intType(), scope, depth - 1),
      };
    }
    if (choice === 5 || choice === 6) {
      return {
        kind: "if",
        type: intType(),
        condition: generateIrExpression(rng, boolType(), scope, depth - 1),
        then: generateIrExpression(rng, intType(), scope, depth - 1),
        else: generateIrExpression(rng, intType(), scope, depth - 1),
      };
    }
    if (choice === 7) {
      const localId = rng.pick(["shadow", "x", "tmp", `l${rng.int(0, 4)}`]);
      return {
        kind: "let",
        type: intType(),
        id: localId,
        value: generateIrExpression(rng, intType(), scope, depth - 1),
        body: generateIrExpression(
          rng,
          intType(),
          { ...scope, locals: [...scope.locals, { id: localId, type: intType() }] },
          depth - 1,
        ),
      };
    }
    return generateIrCallOrLeaf(rng, intType(), scope, depth);
  }
  if (key === "bool") {
    const choice = rng.int(0, 7);
    if (choice <= 2) {
      return {
        kind: "binary",
        type: boolType(),
        op: rng.pick(["and", "or", "implies", "iff"]),
        left: generateIrExpression(rng, boolType(), scope, depth - 1),
        right: generateIrExpression(rng, boolType(), scope, depth - 1),
      };
    }
    if (choice === 3) {
      return {
        kind: "binary",
        type: boolType(),
        op: rng.pick(["lt", "lte", "gt", "gte"]),
        left: generateIrExpression(rng, intType(), scope, depth - 1),
        right: generateIrExpression(rng, intType(), scope, depth - 1),
      };
    }
    if (choice === 4) {
      const comparedType = rng.pick([
        intType(),
        boolType(),
        strType(),
      ]);
      return {
        kind: "binary",
        type: boolType(),
        op: rng.pick(["eq", "neq"]),
        left: generateIrExpression(rng, comparedType, scope, depth - 1),
        right: generateIrExpression(rng, comparedType, scope, depth - 1),
      };
    }
    if (choice === 5) {
      return {
        kind: "unary",
        type: boolType(),
        op: "not",
        operand: generateIrExpression(rng, boolType(), scope, depth - 1),
      };
    }
    if (choice === 6) {
      return {
        kind: "if",
        type: boolType(),
        condition: generateIrExpression(rng, boolType(), scope, depth - 1),
        then: generateIrExpression(rng, boolType(), scope, depth - 1),
        else: generateIrExpression(rng, boolType(), scope, depth - 1),
      };
    }
    const localId = rng.pick(["flagLocal", "tmp", "b"]);
    return {
      kind: "let",
      type: boolType(),
      id: localId,
      value: generateIrExpression(rng, boolType(), scope, depth - 1),
      body: generateIrExpression(
        rng,
        boolType(),
        { ...scope, locals: [...scope.locals, { id: localId, type: boolType() }] },
        depth - 1,
      ),
    };
  }
  if (key === "str") {
    const choice = rng.int(0, 2);
    if (choice === 0) {
      return {
        kind: "if",
        type: strType(),
        condition: generateIrExpression(rng, boolType(), scope, depth - 1),
        then: generateIrExpression(rng, strType(), scope, depth - 1),
        else: generateIrExpression(rng, strType(), scope, depth - 1),
      };
    }
    if (choice === 1) {
      const localId = rng.pick(["labelLocal", "s"]);
      return {
        kind: "let",
        type: strType(),
        id: localId,
        value: generateIrExpression(rng, strType(), scope, depth - 1),
        body: generateIrExpression(
          rng,
          strType(),
          { ...scope, locals: [...scope.locals, { id: localId, type: strType() }] },
          depth - 1,
        ),
      };
    }
    return generateIrCallOrLeaf(rng, strType(), scope, depth);
  }
  if (key === "unit") {
    return { kind: "unit", type: unitType() };
  }
  if (key.startsWith("ref:")) {
    const named = scope.namedTypes.get(type.id);
    assert.ok(named, `Unknown named type ${type.id}`);
    if (named.kind === "record") {
      if (rng.chance(0.65)) {
        return {
          kind: "record",
          type: refType(type.id),
          fields: named.fields.map((field) => ({
            name: field.name,
            value: generateIrExpression(rng, field.type, scope, Math.max(0, depth - 1)),
          })),
        };
      }
      return {
        kind: "if",
        type: refType(type.id),
        condition: generateIrExpression(rng, boolType(), scope, depth - 1),
        then: generateIrExpression(rng, refType(type.id), scope, depth - 1),
        else: generateIrExpression(rng, refType(type.id), scope, depth - 1),
      };
    }
    if (rng.chance(0.65)) {
      const variantCase = rng.pick(named.cases);
      return {
        kind: "variant",
        type: refType(type.id),
        tag: variantCase.tag,
        payload: generateIrExpression(rng, variantCase.payload, scope, Math.max(0, depth - 1)),
      };
    }
    return {
      kind: "if",
      type: refType(type.id),
      condition: generateIrExpression(rng, boolType(), scope, depth - 1),
      then: generateIrExpression(rng, refType(type.id), scope, depth - 1),
      else: generateIrExpression(rng, refType(type.id), scope, depth - 1),
    };
  }
  throw new Error(`Unsupported type key ${key}`);
}

function generateIrCallOrLeaf(rng, type, scope, depth) {
  if (depth > 0 && rng.chance(0.35)) {
    const callable = scope.defs.filter(
      (definition) =>
        definition.kind === "def" && typeKey(definition.returnType) === typeKey(type),
    );
    if (callable.length > 0) {
      const target = rng.pick(callable);
      return {
        kind: "call",
        type: clone(type),
        definitionId: target.id,
        arguments: target.parameters.map((parameter) =>
          generateIrExpression(rng, parameter.type, scope, depth - 1),
        ),
      };
    }
  }
  return generateIrLeaf(rng, type, scope, depth);
}

function matchingVariables(scope, type, kind) {
  const wanted = typeKey(type);
  if (kind === "state") {
    if (!scope.allowState) return [];
    return scope.state.filter((variable) => typeKey(variable.type) === wanted);
  }
  if (kind === "param") {
    return scope.params.filter((variable) => typeKey(variable.type) === wanted);
  }
  return visibleLocals(scope).filter((variable) => typeKey(variable.type) === wanted);
}

function generateIrLeaf(rng, type, scope, depth) {
  const key = typeKey(type);
  const literals = [];
  if (key === "int") {
    literals.push(
      { kind: "integer", type: intType(), value: rng.pick(HUGE_INTEGERS) },
    );
  } else if (key === "bool") {
    literals.push(
      { kind: "boolean", type: boolType(), value: rng.bool() },
    );
  } else if (key === "str") {
    literals.push({
      kind: "string",
      type: strType(),
      value: rng.pick(SPECIAL_STRINGS),
    });
  } else if (key === "unit") {
    literals.push({ kind: "unit", type: unitType() });
  }

  const choices = [];
  for (const literal of literals) choices.push(() => literal);
  for (const variable of matchingVariables(scope, type, "state")) {
    choices.push(() => ({ kind: "stateRef", type: clone(type), id: variable.id }));
  }
  for (const variable of matchingVariables(scope, type, "param")) {
    choices.push(() => ({ kind: "paramRef", type: clone(type), id: variable.id }));
  }
  for (const variable of matchingVariables(scope, type, "local")) {
    choices.push(() => ({ kind: "localRef", type: clone(type), id: variable.id }));
  }
  const valDefinitions = scope.defs.filter(
    (definition) => definition.kind === "val" && typeKey(definition.type) === key,
  );
  if (valDefinitions.length > 0) {
    choices.push(() => {
      const target = rng.pick(valDefinitions);
      return { kind: "defRef", type: clone(type), id: target.id };
    });
  }
  if (key.startsWith("ref:")) {
    const named = scope.namedTypes.get(type.id);
    if (named?.kind === "record") {
      choices.push(() => ({
        kind: "record",
        type: refType(type.id),
        fields: named.fields.map((field) => ({
          name: field.name,
          value: generateIrExpression(rng, field.type, scope, Math.max(0, depth - 1)),
        })),
      }));
    } else if (named?.kind === "variant") {
      choices.push(() => {
        const variantCase = rng.pick(named.cases);
        return {
          kind: "variant",
          type: refType(type.id),
          tag: variantCase.tag,
          payload: generateIrExpression(rng, variantCase.payload, scope, Math.max(0, depth - 1)),
        };
      });
    }
  }
  const factory = rng.pick(choices);
  return factory();
}

function generateValidIr(rng, index) {
  const moduleName = `ir_fuzz_${index}`;
  const recordId = `Record${index}`;
  const variantId = `Choice${index}`;
  const recordFields = [
    { name: "field_a", type: intType() },
    { name: "field_b", type: boolType() },
    { name: "field_c", type: strType() },
  ];
  const variantCases = [
    { tag: "Empty", payload: unitType() },
    { tag: "Number", payload: intType() },
    { tag: "Flag", payload: boolType() },
    { tag: "Text", payload: strType() },
  ];
  const types = [
    { kind: "record", id: recordId, name: recordId, fields: recordFields },
    { kind: "variant", id: variantId, name: variantId, cases: variantCases },
  ];
  const namedTypes = new Map(types.map((named) => [named.id, named]));

  const definitions = [];
  const baseValId = `base_${index}`;
  const baseValType = rng.pick([intType(), boolType(), strType()]);
  const baseValValue = generateIrExpression(
    rng,
    baseValType,
    createIrScope({ namedTypes }),
    1,
  );
  definitions.push({
    kind: "val",
    id: baseValId,
    name: baseValId,
    type: baseValType,
    value: baseValValue,
  });

  const availableDefinitions = () => definitions;
  const paramPool = [
    ["arg_1", intType()],
    ["flag_2", boolType()],
    ["text_3", strType()],
  ];

  const defName = `fn_${index}`;
  const defParamCount = rng.int(0, 2);
  const defParameters = [];
  for (let i = 0; i < defParamCount; i += 1) {
    const [name, type] = paramPool[i];
    defParameters.push({ id: name, name, type: clone(type) });
  }
  const defReturnType = rng.pick([intType(), boolType(), strType(), refType(recordId), refType(variantId)]);
  const defScope = createIrScope({
    namedTypes,
    params: defParameters,
    defs: availableDefinitions(),
  });
  definitions.push({
    kind: "def",
    id: defName,
    name: defName,
    parameters: defParameters,
    returnType: defReturnType,
    body: generateIrExpression(rng, defReturnType, defScope, 4),
  });
  if (rng.chance(0.6)) {
    const secondName = `fn2_${index}`;
    const secondReturn = rng.pick([intType(), boolType(), strType()]);
    const secondParams = [
      { id: "v_20", name: "v_20", type: intType() },
    ];
    const secondScope = createIrScope({
      namedTypes,
      params: secondParams,
      defs: availableDefinitions(),
    });
    definitions.push({
      kind: "def",
      id: secondName,
      name: secondName,
      parameters: secondParams,
      returnType: secondReturn,
      body: generateIrExpression(rng, secondReturn, secondScope, 3),
    });
  }

  const state = [
    { id: "n0", name: "n0", type: intType(), traceKey: "n0" },
    { id: "flag", name: "flag", type: boolType(), traceKey: "flag" },
    { id: "text", name: "text", type: strType(), traceKey: "text" },
    { id: "rec", name: "rec", type: refType(recordId), traceKey: "rec" },
    { id: "choice", name: "choice", type: refType(variantId), traceKey: "choice" },
  ];

  const baseScope = createIrScope({
    namedTypes,
    state,
    defs: definitions,
  });

  const initial = state.map((field) => ({
    fieldId: field.id,
    value: generateIrExpression(
      rng,
      field.type,
      createIrScope({
        namedTypes,
        allowState: false,
        state: [],
        defs: definitions,
      }),
      2,
    ),
  }));

  const actionCount = rng.int(1, 3);
  const actions = [];
  for (let actionIndex = 0; actionIndex < actionCount; actionIndex += 1) {
    const paramCount = rng.int(0, 2);
    const parameters = [];
    for (let j = 0; j < paramCount; j += 1) {
      const base = paramPool[j];
      const id = `${base[0]}_${actionIndex}`;
      parameters.push({ id, name: id, type: clone(base[1]) });
    }
    const actionId = `act_${actionIndex}`;
    const actionScope = createIrScope({
      namedTypes,
      allowState: true,
      state,
      params: parameters,
      defs: definitions,
    });
    const updates = state.map((field) => ({
      fieldId: field.id,
      value: generateIrExpression(rng, field.type, actionScope, 3),
    }));
    if (actionIndex === 0 && index % 4 === 0) {
      // Force deeply nested let expressions and shadowed local names.
      const intField = state[0];
      let nested = generateIrExpression(rng, intType(), actionScope, 1);
      for (let depth = 0; depth < 18; depth += 1) {
        nested = {
          kind: "let",
          type: intType(),
          id: "shadow",
          value: { kind: "integer", type: intType(), value: String(depth) },
          body: nested,
        };
      }
      updates[0] = { fieldId: intField.id, value: nested };
    }
    actions.push({
      id: actionId,
      name: actionId,
      parameters,
      guard: generateIrExpression(rng, boolType(), actionScope, 3),
      updates,
      trace: {
        actionName: `trace_${actionIndex}`,
        inputs: parameters.map((parameter, paramIndex) => ({
          parameterId: parameter.id,
          nondetKey: `nondet_${actionIndex}_${paramIndex}`,
        })),
      },
    });
  }

  return {
    irVersion: "0.1",
    module: moduleName,
    source: {
      quintVersion: "0.35.1",
      generatorVersion: "0.1.0",
      fingerprint: "0123456789abcdef".repeat(4),
      mainFile: `${moduleName}.qnt`,
    },
    types,
    definitions,
    state,
    initial,
    actions,
  };
}

// ---------------------------------------------------------------------------
// Structural IR mutation generators.
// ---------------------------------------------------------------------------

function assertCleanCompileError(action, expectedCodes, label) {
  let caught;
  try {
    action();
  } catch (error) {
    caught = error;
  }
  assert.ok(caught instanceof CompileError, `${label}: expected CompileError, got ${caught}`);
  assert.ok(Array.isArray(caught.diagnostics) && caught.diagnostics.length > 0, label);
  for (const diagnostic of caught.diagnostics) {
    assert.equal(typeof diagnostic.code, "string", label);
    assert.match(diagnostic.code, /^E_[A-Z0-9_]+$/, label);
    assert.notEqual(diagnostic.code, "E_INTERNAL", `${label}: internal error ${diagnostic.message}`);
    assert.equal(typeof diagnostic.message, "string", label);
    assert.ok(diagnostic.message.length > 0, label);
  }
  if (expectedCodes && expectedCodes.length > 0) {
    assert.ok(
      caught.diagnostics.some((diagnostic) => expectedCodes.includes(diagnostic.code)),
      `${label}: expected one of ${expectedCodes.join(", ")}, got ${caught.diagnostics
        .map((diagnostic) => diagnostic.code)
        .join(", ")}`,
    );
  }
}

function collectExpressionNodes(ir) {
  const expressions = [];
  const visit = (value) => {
    if (value === null || typeof value !== "object") return;
    if (Array.isArray(value)) {
      for (const item of value) visit(item);
      return;
    }
    if (typeof value.kind === "string" && value.type && typeof value.type === "object") {
      expressions.push(value);
    }
    for (const child of Object.values(value)) visit(child);
  };
  visit(ir);
  return expressions;
}

const IR_MUTATIONS = [
  {
    name: "drop-required-field",
    mutate(doc, rng) {
      const options = [
        () => {
          delete doc.module;
        },
        () => {
          delete doc.source.fingerprint;
        },
        () => {
          delete doc.actions[0].updates;
        },
        () => {
          delete doc.actions[0].trace.inputs;
        },
        () => {
          delete doc.state[0].traceKey;
        },
        () => {
          delete doc.initial[0].fieldId;
        },
        () => {
          const expression = rng.pick(collectExpressionNodes(doc));
          delete expression.kind;
        },
        () => {
          delete doc.types[0].kind;
        },
      ];
      rng.pick(options)();
      return { expectedCodes: ["E_SCHEMA_INVALID"] };
    },
  },
  {
    name: "add-unknown-field",
    mutate(doc, rng) {
      const expression = rng.pick(collectExpressionNodes(doc));
      if (rng.chance(0.5)) {
        expression.unexpectedField = true;
      } else if (rng.chance(0.5)) {
        doc.actions[0].unexpected = 1;
      } else {
        doc.source.unexpected = "x";
      }
      return { expectedCodes: ["E_SCHEMA_INVALID"] };
    },
  },
  {
    name: "swap-type-annotation",
    mutate(doc) {
      const target = doc.initial[0].value;
      const wrong = target.type.kind === "str" ? boolType() : strType();
      target.type = wrong;
      return { expectedCodes: ["E_TYPE_MISMATCH"] };
    },
  },
  {
    name: "duplicate-json-key",
    mutate(doc, rng) {
      const text = JSON.stringify(doc);
      const patterns = [
        /"irVersion":"0\.1"/,
        /"module":"[^"]*"/,
        /"kind":"int"/,
        /"traceKey":"[^"]*"/,
      ];
      const pattern = rng.pick(patterns);
      const match = pattern.exec(text);
      assert.ok(match, `Pattern ${pattern} not found in serialized IR`);
      const duplicated = text.replace(match[0], `${match[0]},${match[0]}`);
      return { text: duplicated, expectedCodes: ["E_DUPLICATE_KEY"] };
    },
  },
  {
    name: "invalid-ir-version",
    mutate(doc, rng) {
      const badValues = ["0.2", "1.0", "", 0, null, ["0.1"]];
      if (rng.chance(0.25)) {
        delete doc.irVersion;
      } else {
        doc.irVersion = rng.pick(badValues);
      }
      return { expectedCodes: ["E_INVALID_IR_VERSION"] };
    },
  },
  {
    name: "break-update-coverage",
    mutate(doc, rng) {
      const action = doc.actions[0];
      if (rng.chance(0.5)) {
        action.updates = action.updates.slice(1);
        return { expectedCodes: ["E_MISSING_UPDATE"] };
      }
      action.updates.push(clone(action.updates[0]));
      return { expectedCodes: ["E_DUPLICATE_UPDATE"] };
    },
  },
  {
    name: "introduce-def-cycle",
    mutate(doc) {
      const definition = doc.definitions[0];
      assert.ok(definition, "Expected at least one definition");
      if (definition.kind === "def") {
        definition.body = {
          kind: "call",
          type: clone(definition.returnType),
          definitionId: definition.id,
          arguments: definition.parameters.map((parameter) => ({
            kind: "paramRef",
            type: clone(parameter.type),
            id: parameter.id,
          })),
        };
      } else {
        definition.value = {
          kind: "defRef",
          type: clone(definition.type),
          id: definition.id,
        };
      }
      return { expectedCodes: ["E_CYCLE"] };
    },
  },
  {
    name: "state-ref-in-initial",
    mutate(doc, rng) {
      const fieldIndex = rng.int(0, doc.state.length - 1);
      const field = doc.state[fieldIndex];
      const assignment = doc.initial.find((entry) => entry.fieldId === field.id);
      assert.ok(assignment, `Expected initial assignment for ${field.id}`);
      assignment.value = {
        kind: "stateRef",
        type: clone(field.type),
        id: field.id,
      };
      return { expectedCodes: ["E_SCOPE_STATE_REF"] };
    },
  },
];

// ---------------------------------------------------------------------------
// JSON lossless parser fuzz helpers.
// ---------------------------------------------------------------------------

function serializeJsonWithBigInts(value) {
  if (typeof value === "bigint") return value.toString();
  if (value === null) return "null";
  if (typeof value === "number" || typeof value === "boolean") return String(value);
  if (typeof value === "string") return JSON.stringify(value);
  if (Array.isArray(value)) {
    return `[${value.map((item) => serializeJsonWithBigInts(item)).join(",")}]`;
  }
  const entries = Object.entries(value);
  return `{${entries
    .map(([key, item]) => `${JSON.stringify(key)}:${serializeJsonWithBigInts(item)}`)
    .join(",")}}`;
}

function generateRandomJsonValue(rng, depth) {
  if (depth <= 0 || rng.chance(0.45)) {
    const kind = rng.int(0, 5);
    if (kind === 0) return rng.pick([0n, 1n, -1n, 10n ** 40n, -(10n ** 40n)]);
    if (kind === 1) return rng.pick([0, 1, -7, 12345]);
    if (kind === 2) return rng.bool();
    if (kind === 3) return null;
    if (kind === 4) return rng.pick(SPECIAL_STRINGS);
    return rng.pick(["key", "ü", 'a"b', "back\\slash"]);
  }
  if (rng.chance(0.45)) {
    const length = rng.int(0, 3);
    return Array.from({ length }, () => generateRandomJsonValue(rng, depth - 1));
  }
  const object = {};
  const count = rng.int(0, 3);
  for (let i = 0; i < count; i += 1) {
    const key = rng.pick(["k", "nested", "quote\"key", "ümlaut", `k${i}`]);
    object[key] = generateRandomJsonValue(rng, depth - 1);
  }
  return object;
}

function transformJsonExpected(value) {
  if (typeof value === "bigint") return value;
  if (typeof value === "number") return BigInt(value);
  if (Array.isArray(value)) return value.map(transformJsonExpected);
  if (value !== null && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, transformJsonExpected(item)]),
    );
  }
  return value;
}

// ---------------------------------------------------------------------------
// Random valid Quint state machine generator.
// ---------------------------------------------------------------------------

const QUINT_INT_LITERALS = [
  "0",
  "1",
  "-1",
  "2",
  "-2",
  "7",
  "-13",
  "100000000000000000000",
  "-100000000000000000000",
  "1000000000000000000000000000000",
];

const QUINT_STR_LITERALS = ["", "alpha", "beta", "β", "ok", "bad", "label-7"];

function createQuintGenerator(rng, index) {
  const moduleName = `pbt_spec_${index}`;
  const recordType = `Rec${index}`;
  const choiceType = `Choice${index}`;
  const defs = [];
  const recFields = { a: "int", b: "bool", c: "str" };
  const choiceCases = {
    Empty: "unit",
    Num: "int",
    Flag: "bool",
    Text: "str",
  };

  function variablesOfType(env, type) {
    const result = [];
    for (const group of [env.state ?? [], env.params ?? [], env.locals ?? [], env.vals ?? []]) {
      for (const variable of group) {
        if (variable.type === type) result.push(variable.name);
      }
    }
    return result;
  }

  function recordVars(env) {
    return variablesOfType(env, "rec");
  }

  function defsReturning(env, type) {
    return (env.defs ?? []).filter((definition) => definition.returnType === type);
  }

  function generateLeaf(type, env, depth) {
    const vars = variablesOfType(env, type);
    if (type === "int") {
      const options = [...QUINT_INT_LITERALS, ...vars];
      const recs = recordVars(env);
      if (recs.length > 0 && rng.chance(0.25)) {
        options.push(`${rng.pick(recs)}.a`);
      }
      return { code: rng.pick(options), type };
    }
    if (type === "bool") {
      const options = ["true", "false", ...vars];
      const recs = recordVars(env);
      if (recs.length > 0 && rng.chance(0.25)) {
        options.push(`${rng.pick(recs)}.b`);
      }
      if (options.length === 0) options.push("true", "false");
      return { code: rng.pick(options), type };
    }
    if (type === "str") {
      const options = [
        ...QUINT_STR_LITERALS.map((value) => `"${value}"`),
        ...vars,
      ];
      const recs = recordVars(env);
      if (recs.length > 0 && rng.chance(0.25)) {
        options.push(`${rng.pick(recs)}.c`);
      }
      return { code: rng.pick(options), type };
    }
    if (type === "rec") {
      const options = [];
      for (const varName of vars) options.push(() => varName);
      options.push(() => {
        const a = generateExpr("int", env, Math.max(0, depth - 1));
        const b = generateExpr("bool", env, Math.max(0, depth - 1));
        const c = generateExpr("str", env, Math.max(0, depth - 1));
        return `{ a: ${a.code}, b: ${b.code}, c: ${c.code} }`;
      });
      const makeRec = defsReturning(env, "rec").find((definition) => definition.name.startsWith("makeRec"));
      if (makeRec) {
        options.push(() => {
          const args = makeRec.params.map((param) =>
            generateExpr(param.type, env, Math.max(0, depth - 1)).code,
          );
          return `${makeRec.name}(${args.join(", ")})`;
        });
      }
      return { code: rng.pick(options)(), type };
    }
    if (type === "choice") {
      const options = [];
      for (const varName of vars) options.push(() => varName);
      options.push(() => "Empty");
      options.push(() =>
        `Num(${generateExpr("int", env, Math.max(0, depth - 1)).code})`,
      );
      options.push(() =>
        `Flag(${generateExpr("bool", env, Math.max(0, depth - 1)).code})`,
      );
      options.push(() =>
        `Text(${generateExpr("str", env, Math.max(0, depth - 1)).code})`,
      );
      const wrapChoice = defsReturning(env, "choice").find((definition) =>
        definition.name.startsWith("wrapChoice"),
      );
      if (wrapChoice) {
        options.push(() => {
          const args = wrapChoice.params.map((param) =>
            generateExpr(param.type, env, Math.max(0, depth - 1)).code,
          );
          return `${wrapChoice.name}(${args.join(", ")})`;
        });
      }
      return { code: rng.pick(options)(), type };
    }
    throw new Error(`Unsupported Quint expression type ${type}`);
  }

  function generateCall(type, env, depth) {
    const defsForType = defsReturning(env, type);
    if (defsForType.length === 0) return undefined;
    const definition = rng.pick(defsForType);
    const args = definition.params.map(
      (param) => generateExpr(param.type, env, Math.max(0, depth - 1)).code,
    );
    return { code: `${definition.name}(${args.join(", ")})`, type };
  }

  function generateExpr(type, env, depth) {
    if (depth <= 0 || rng.chance(0.36)) {
      return generateLeaf(type, env, depth);
    }
    if (type === "int") {
      const choice = rng.int(0, 6);
      if (choice <= 2) {
        const op = rng.pick(["+", "-", "*"]);
        const left = generateExpr("int", env, depth - 1);
        const right = generateExpr("int", env, depth - 1);
        return { code: `(${left.code} ${op} ${right.code})`, type };
      }
      if (choice === 3) {
        const operand = generateExpr("int", env, depth - 1);
        return { code: `-(${operand.code})`, type };
      }
      if (choice === 4) {
        const cond = generateExpr("bool", env, depth - 1);
        const thenExpr = generateExpr("int", env, depth - 1);
        const elseExpr = generateExpr("int", env, depth - 1);
        return {
          code: `(if (${cond.code}) (${thenExpr.code}) else (${elseExpr.code}))`,
          type,
        };
      }
      if (choice === 5) {
        const call = generateCall("int", env, depth);
        if (call) return call;
      }
      return generateLeaf("int", env, depth);
    }
    if (type === "bool") {
      const choice = rng.int(0, 8);
      if (choice <= 2) {
        const op = rng.pick(["and", "or", "implies", "iff"]);
        const left = generateExpr("bool", env, depth - 1);
        const right = generateExpr("bool", env, depth - 1);
        return { code: `(${left.code}) ${op} (${right.code})`, type };
      }
      if (choice === 3 || choice === 4) {
        const op = rng.pick(["<", "<=", ">", ">=", "==", "!="]);
        const left = generateExpr("int", env, depth - 1);
        const right = generateExpr("int", env, depth - 1);
        return { code: `(${left.code} ${op} ${right.code})`, type };
      }
      if (choice === 5) {
        const comparedType = rng.pick(["str", "bool"]);
        const op = rng.pick(["==", "!="]);
        const left = generateExpr(comparedType, env, depth - 1);
        const right = generateExpr(comparedType, env, depth - 1);
        return { code: `(${left.code} ${op} ${right.code})`, type };
      }
      if (choice === 6) {
        const operand = generateExpr("bool", env, depth - 1);
        return { code: `not(${operand.code})`, type };
      }
      if (choice === 7) {
        const cond = generateExpr("bool", env, depth - 1);
        const thenExpr = generateExpr("bool", env, depth - 1);
        const elseExpr = generateExpr("bool", env, depth - 1);
        return {
          code: `(if (${cond.code}) (${thenExpr.code}) else (${elseExpr.code}))`,
          type,
        };
      }
      const call = generateCall("bool", env, depth);
      if (call) return call;
      return generateLeaf("bool", env, depth);
    }
    if (type === "str") {
      if (rng.chance(0.55)) {
        const cond = generateExpr("bool", env, depth - 1);
        const thenExpr = generateExpr("str", env, depth - 1);
        const elseExpr = generateExpr("str", env, depth - 1);
        return {
          code: `(if (${cond.code}) (${thenExpr.code}) else (${elseExpr.code}))`,
          type,
        };
      }
      if (rng.chance(0.55)) {
        const call = generateCall("str", env, depth);
        if (call) return call;
      }
      return generateLeaf("str", env, depth);
    }
    if (type === "rec") {
      if (rng.chance(0.5)) {
        const cond = generateExpr("bool", env, depth - 1);
        const thenExpr = generateExpr("rec", env, depth - 1);
        const elseExpr = generateExpr("rec", env, depth - 1);
        return {
          code: `(if (${cond.code}) (${thenExpr.code}) else (${elseExpr.code}))`,
          type,
        };
      }
      return generateLeaf("rec", env, depth);
    }
    if (type === "choice") {
      if (rng.chance(0.4)) {
        const cond = generateExpr("bool", env, depth - 1);
        const thenExpr = generateExpr("choice", env, depth - 1);
        const elseExpr = generateExpr("choice", env, depth - 1);
        return {
          code: `(if (${cond.code}) (${thenExpr.code}) else (${elseExpr.code}))`,
          type,
        };
      }
      return generateLeaf("choice", env, depth);
    }
    throw new Error(`Unsupported Quint type ${type}`);
  }

  // Action integer expressions avoid multiplying state values with themselves,
  // preventing arbitrary-precision blow-up across long traces.
  function generateActionInt(env, depth = 2) {
    if (depth <= 0 || rng.chance(0.4)) {
      return generateLeaf("int", env, 0).code;
    }
    const choice = rng.int(0, 4);
    if (choice <= 1) {
      const op = rng.pick(["+", "-"]);
      const left = generateActionInt(env, depth - 1);
      const right = generateActionInt(env, depth - 1);
      return `(${left} ${op} ${right})`;
    }
    if (choice === 2) {
      return `-(${generateActionInt(env, depth - 1)})`;
    }
    if (choice === 3) {
      const cond = generateActionBool(env, depth - 1);
      return `(if (${cond}) (${generateActionInt(env, depth - 1)}) else (${generateActionInt(env, depth - 1)}))`;
    }
    const intParams = (env.params ?? []).filter((param) => param.type === "int");
    const firstArg = intParams.length > 0 && rng.chance(0.7)
      ? rng.pick(intParams).name
      : rng.pick(["1", "2", "-1"]);
    const secondArg = rng.pick(["1", "2", "-1"]);
    return `adjust(${firstArg}, ${secondArg})`;
  }

  function generateActionBool(env, depth = 2) {
    if (depth <= 0 || rng.chance(0.35)) {
      const options = variablesOfType(env, "bool");
      options.push("true", "false");
      const recs = recordVars(env);
      if (recs.length > 0) options.push(`${rng.pick(recs)}.b`);
      return rng.pick(options);
    }
    const choice = rng.int(0, 7);
    if (choice <= 2) {
      const op = rng.pick(["and", "or", "implies", "iff"]);
      return `((${generateActionBool(env, depth - 1)}) ${op} (${generateActionBool(env, depth - 1)}))`;
    }
    if (choice <= 5) {
      const op = rng.pick(["<", "<=", ">", ">=", "==", "!="]);
      return `(${generateActionInt(env, depth - 1)} ${op} ${generateActionInt(env, depth - 1)})`;
    }
    if (choice === 6) {
      return `not(${generateActionBool(env, depth - 1)})`;
    }
    return `(if (${generateActionBool(env, depth - 1)}) (${generateActionBool(env, depth - 1)}) else (${generateActionBool(env, depth - 1)}))`;
  }

  function generateActionStr(env, depth = 2) {
    if (depth <= 0 || rng.chance(0.5)) {
      return generateLeaf("str", env, 0).code;
    }
    if (rng.chance(0.5)) {
      const cond = generateActionBool(env, depth - 1);
      return `(if (${cond}) (${generateActionStr(env, depth - 1)}) else (${generateActionStr(env, depth - 1)}))`;
    }
    return `pickText(${generateActionStr(env, depth - 1)}, ${generateActionBool(env, depth - 1)}, ${generateActionInt(env, depth - 1)})`;
  }

  function generateActionRec(env, depth = 1) {
    if (rng.chance(0.45)) {
      const cond = generateActionBool(env, depth);
      return `(if (${cond}) (${generateActionRec(env, depth)}) else (makeRec(${generateActionInt(env, 1)}, ${generateActionBool(env, 1)}, ${generateActionStr(env, 1)})))`;
    }
    if (rng.chance(0.5)) {
      const stateRec = (env.state ?? []).find((variable) => variable.type === "rec");
      if (stateRec) return stateRec.name;
    }
    return `makeRec(${generateActionInt(env, 1)}, ${generateActionBool(env, 1)}, ${generateActionStr(env, 1)})`;
  }

  function generateActionChoice(env, depth = 1) {
    if (rng.chance(0.4)) {
      const cond = generateActionBool(env, depth);
      return `(if (${cond}) (${generateActionChoice(env, depth)}) else (wrapChoice(${generateActionBool(env, 1)}, ${generateActionInt(env, 1)})))`;
    }
    if (rng.chance(0.5)) {
      const stateChoice = (env.state ?? []).find((variable) => variable.type === "choice");
      if (stateChoice) return stateChoice.name;
    }
    const variant = rng.int(0, 3);
    if (variant === 0) return "Empty";
    if (variant === 1) return `Num(${generateActionInt(env, 1)})`;
    if (variant === 2) return `Flag(${generateActionBool(env, 1)})`;
    return `Text(${generateActionStr(env, 1)})`;
  }

  const baseVal = [
    "100000000000000000000",
    "-100000000000000000000",
    "0",
    "1000000000000000000000000000000",
  ][index % 4];
  const tagVal = rng.pick(["tag-0", "tag-β", "label", "ok"]);
  const lines = [
    `module ${moduleName} {`,
    `  type ${recordType} = { a: int, b: bool, c: str }`,
    `  type ${choiceType} = Empty | Num(int) | Flag(bool) | Text(str)`,
    "",
    `  val baseVal = ${baseVal}`,
    `  val tagVal = "${tagVal}"`,
    "",
    "  var a: int",
    "  var b: int",
    "  var flag: bool",
    "  var label: str",
    `  var rec: ${recordType}`,
    `  var choice: ${choiceType}`,
    "",
  ];

  const vals = [
    { name: "baseVal", type: "int" },
    { name: "tagVal", type: "str" },
  ];
  defs.push({ name: "baseVal", kind: "val", type: "int" });
  defs.push({ name: "tagVal", kind: "val", type: "str" });

  // 1. adjust(arg_1: int, v_20: int): int with nested let and parameter shadowing.
  const adjustEnvBase = {
    params: [
      { name: "arg_1", type: "int" },
      { name: "v_20", type: "int" },
    ],
    locals: [],
    vals,
    defs: [],
    state: [],
  };
  const tempExpr = generateExpr("int", adjustEnvBase, 2).code;
  const shadowEnv = {
    params: [{ name: "arg_1", type: "int" }],
    locals: [{ name: "temp_1", type: "int" }],
    vals,
    defs: [],
    state: [],
  };
  const shadowRight = generateExpr("int", shadowEnv, 1).code;
  const shadowValue = `(temp_1 * ${rng.pick(["2", "3", "-2"])}) + ${shadowRight}`;
  const finalEnv = {
    params: [{ name: "arg_1", type: "int" }],
    locals: [
      { name: "temp_1", type: "int" },
      { name: "v_20", type: "int" },
    ],
    vals,
    defs: [],
    state: [],
  };
  const finalExpr = generateExpr("int", finalEnv, 2).code;
  lines.push(
    "  pure def adjust(arg_1: int, v_20: int): int = {",
    `    val temp_1 = ${tempExpr}`,
    `    val v_20 = ${shadowValue}`,
    `    (${finalExpr} + v_20) + (-arg_1)`,
    "  }",
    "",
  );
  defs.push({
    name: "adjust",
    kind: "def",
    params: [
      { type: "int" },
      { type: "int" },
    ],
    returnType: "int",
  });

  // 2. check(v_20: int, flag_1: bool): bool covering every boolean/comparison operator.
  const checkEnv = {
    params: [
      { name: "v_20", type: "int" },
      { name: "flag_1", type: "bool" },
    ],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
    state: [],
  };
  const int1 = generateExpr("int", checkEnv, 1).code;
  const int2 = generateExpr("int", checkEnv, 1).code;
  const bool1 = generateExpr("bool", checkEnv, 1).code;
  const bool2 = generateExpr("bool", checkEnv, 1).code;
  const checkBody = [
    `((${int1} <= ${int2}) and (${int1} >= ${int2}))`,
    `and (((v_20 - 1) <= (v_20 + 1)))`,
    `implies ((${int1} != ${int2}) or (${int1} < ${int2}) or (${int1} > ${int2}) or (${int1} == ${int2}))`,
    `and (not(${bool1}) or ${bool1})`,
    `and ((${bool2}) iff (${bool2}))`,
  ].join(" ");
  const flagShadowEnv = {
    params: [{ name: "v_20", type: "int" }],
    locals: [{ name: "nonneg", type: "bool" }],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
    state: [],
  };
  const flagShadowRight = generateExpr("bool", flagShadowEnv, 1).code;
  lines.push(
    "  pure def checkPred(v_20: int, flag_1: bool): bool = {",
    `    val nonneg = (v_20 >= 0)`,
    `    val flag_1 = (nonneg or not(${flagShadowRight}))`,
    `    (${checkBody})`,
    "  }",
    "",
  );
  defs.push({
    name: "checkPred",
    kind: "def",
    params: [{ type: "int" }, { type: "bool" }],
    returnType: "bool",
  });

  // 3. pickText(label_1: str, flag_1: bool, arg_1: int): str.
  const pickTextEnv = {
    params: [
      { name: "label_1", type: "str" },
      { name: "flag_1", type: "bool" },
      { name: "arg_1", type: "int" },
    ],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
    state: [],
  };
  const pickTextCond = generateExpr("bool", pickTextEnv, 1).code;
  const pickTextThen = generateExpr("str", pickTextEnv, 1).code;
  const pickTextElse = generateExpr("str", pickTextEnv, 1).code;
  lines.push(
    "  pure def pickText(label_1: str, flag_1: bool, arg_1: int): str = {",
    `    (if (${pickTextCond}) (${pickTextThen}) else (${pickTextElse}))`,
    "  }",
    "",
  );
  defs.push({
    name: "pickText",
    kind: "def",
    params: [{ type: "str" }, { type: "bool" }, { type: "int" }],
    returnType: "str",
  });

  // 4. makeRec and wrapChoice helpers.
  lines.push(
    `  pure def makeRec(rec_a: int, rec_b: bool, rec_c: str): ${recordType} = {`,
    "    a: rec_a,",
    "    b: rec_b,",
    "    c: rec_c,",
    "  }",
    "",
  );
  defs.push({
    name: "makeRec",
    kind: "def",
    params: [{ type: "int" }, { type: "bool" }, { type: "str" }],
    returnType: "rec",
  });
  lines.push(
    `  pure def wrapChoice(flag_1: bool, arg_1: int): ${choiceType} =`,
    "    if (flag_1) Num(arg_1) else Empty",
    "",
  );
  defs.push({
    name: "wrapChoice",
    kind: "def",
    params: [{ type: "bool" }, { type: "int" }],
    returnType: "choice",
  });

  const stateVars = [
    { name: "a", type: "int" },
    { name: "b", type: "int" },
    { name: "flag", type: "bool" },
    { name: "label", type: "str" },
    { name: "rec", type: "rec" },
    { name: "choice", type: "choice" },
  ];
  const defEnv = {
    state: [],
    params: [],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
  };
  const initA = generateExpr("int", defEnv, 2).code;
  const initB = generateExpr("int", defEnv, 2).code;
  const initFlag = generateExpr("bool", defEnv, 1).code;
  const initLabel = generateExpr("str", defEnv, 1).code;
  const initChoice = generateExpr("choice", defEnv, 1).code;
  lines.push(
    "  action init = all {",
    `    a' = (${initA}),`,
    `    b' = (${initB}),`,
    `    flag' = (${initFlag}),`,
    `    label' = (${initLabel}),`,
    `    rec' = ({ a: ${generateExpr("int", defEnv, 1).code}, b: ${generateExpr("bool", defEnv, 1).code}, c: ${generateExpr("str", defEnv, 1).code} }),`,
    `    choice' = (${initChoice}),`,
    "  }",
    "",
  );

  const threshold = rng.pick([-1, 0, 1]);
  const calcEnv = {
    state: stateVars,
    params: [{ name: "arg_1", type: "int" }],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
  };
  lines.push(
    "  action doCalc(arg_1: int): bool = all {",
    `    arg_1 >= ${threshold},`,
    "    flag or not(flag),",
    "    checkPred(arg_1, flag) or not(checkPred(arg_1, flag)),",
    "    (arg_1 >= 0) implies (flag iff flag),",
    `    a' = (${generateActionInt(calcEnv, 2)} + adjust(arg_1, ${rng.pick(["1", "2", "-1"])})),`,
    `    b' = (${generateActionInt(calcEnv, 2)}),`,
    `    flag' = (${generateActionBool(calcEnv, 2)}),`,
    `    label' = (pickText(label, flag, arg_1)),`,
    `    rec' = (makeRec(${generateActionInt(calcEnv, 1)}, ${generateActionBool(calcEnv, 1)}, ${generateActionStr(calcEnv, 1)})),`,
    `    choice' = (wrapChoice(${generateActionBool(calcEnv, 1)}, ${generateActionInt(calcEnv, 1)})),`,
    "  }",
    "",
  );

  const swapEnv = {
    state: stateVars,
    params: [{ name: "seed_7", type: "int" }],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
  };
  lines.push(
    "  action doSwap(seed_7: int): bool = all {",
    "    seed_7 >= -100000000000000000000000000000000000000000000000000000000000000,",
    "    (seed_7 >= 0) implies (flag or not(flag)),",
    "    not(false),",
    "    a' = (b + 1),",
    "    b' = (a - 1),",
    "    flag' = (not(flag)),",
    `    label' = (${generateActionStr(swapEnv, 2)}),`,
    `    rec' = (makeRec(b + 7, flag, label)),`,
    "    choice' = (if (flag) Num(seed_7) else Flag(flag)),",
    "  }",
    "",
  );

  const labelEnv = {
    state: stateVars,
    params: [{ name: "pick_3", type: "str" }],
    locals: [],
    vals,
    defs: defs.filter((definition) => definition.kind === "def"),
  };
  lines.push(
    "  action doLabel(pick_3: str): bool = all {",
    '    pick_3 != "bad",',
    '    (pick_3 == "ok") implies (flag or not(flag)),',
    "    checkPred(a, flag) or not(checkPred(a, flag)),",
    `    a' = (${generateActionInt(labelEnv, 2)} + baseVal),`,
    `    b' = (${generateActionInt(labelEnv, 2)}),`,
    `    flag' = ((pick_3 == "ok") iff flag),`,
    '    label\' = (if (pick_3 == "") tagVal else pick_3),',
    "    rec' = ({ a: a + b, b: flag, c: pick_3 }),",
    '    choice\' = (if (pick_3 == "ok") Text(label) else Empty),',
    "  }",
    "",
  );

  lines.push(
    "  action step = any {",
    "    {",
    "      nondet calc_0 = oneOf(Set(-4, -2, -1, 0, 1, 2, 4, 100000000000000000000))",
    "      doCalc(calc_0)",
    "    },",
    "    {",
    "      nondet swap_1 = oneOf(Set(-2, 0, 2, 100000000000000000000))",
    "      doSwap(swap_1)",
    "    },",
    "    {",
    '      nondet label_2 = oneOf(Set("ok", "bad", "alt", "", "β"))',
    "      doLabel(label_2)",
    "    },",
    "  }",
    "}",
    "",
  );

  return { module: moduleName, source: lines.join("\n") };
}

// ---------------------------------------------------------------------------
// Differential E2E PBT.
// ---------------------------------------------------------------------------

test("PBT: random valid Quint state machines match official Quint oracle and generated Dart", async () => {
  const temp = createTempDir("qntgen-pbt-e2e-");
  try {
    const specsDir = path.join(temp, "specs");
    const packageDir = path.join(temp, "dart");
    mkdirSync(specsDir, { recursive: true });
    const packageName = "qntgen_pbt_e2e";
    writeDartPackage(packageDir, packageName);

    const specs = [];
    for (let i = 0; i < PBT_SPECS; i += 1) {
      const seed = (PBT_SEED + i * 0x85ebca6b) >>> 0;
      const rng = createRng(seed);
      const generated = createQuintGenerator(rng, i);
      const specPath = path.join(specsDir, `${generated.module}.qnt`);
      writeFileSync(specPath, generated.source, "utf8");
      specs.push({ ...generated, specPath, seed });
    }

    // Compile twice per spec and verify deterministic IR.
    for (const spec of specs) {
      const first = compileQuintFile(spec.specPath, {
        cwd: specsDir,
        projectRoot: specsDir,
        main: spec.module,
      });
      const second = compileQuintFile(spec.specPath, {
        cwd: specsDir,
        projectRoot: specsDir,
        main: spec.module,
      });
      assert.equal(
        JSON.stringify(second),
        JSON.stringify(first),
        `Deterministic compile mismatch for ${spec.module}`,
      );
      assert.deepEqual(second, first);
      assert.deepEqual(
        first.actions.map((action) => action.id).sort(),
        ["doCalc", "doLabel", "doSwap"],
        `${spec.module}: unexpected lowered actions`,
      );
      assert.deepEqual(
        first.state.map((field) => field.id),
        ["a", "b", "flag", "label", "rec", "choice"],
        `${spec.module}: unexpected state fields`,
      );
      const parameterIds = first.actions
        .flatMap((action) => action.parameters.map((parameter) => parameter.id))
        .sort();
      assert.deepEqual(
        parameterIds,
        ["arg_1", "pick_3", "seed_7"],
        `${spec.module}: parameter suffixes were not preserved`,
      );
      spec.irPath = path.join(specsDir, `${spec.module}.ir.json`);
      writeFileSync(spec.irPath, `${JSON.stringify(first, null, 2)}\n`, "utf8");
    }

    // Generate Dart production code and MBT harnesses into one shared package.
    for (const spec of specs) {
      const outDir = path.join(packageDir, "lib", "generated", spec.module);
      const testOutDir = path.join(packageDir, "test", "generated", spec.module);
      const generate = runDartGenerator({
        irPath: spec.irPath,
        outDir,
        testOutDir,
        packageName,
        cwd: packageDir,
      });
      assertRunSucceeded(generate, `dart generate (${spec.module})`);
      spec.outDir = outDir;
      spec.testOutDir = testOutDir;
      spec.testPath = path.join(testOutDir, `${spec.module}_mbt_test.dart`);
      spec.traceDir = path.join(temp, "traces", spec.module);
      const quintRun = runQuintMbt({
        specPath: spec.specPath,
        moduleName: spec.module,
        traceDir: spec.traceDir,
        seed: "0x42",
        maxSteps: 12,
        nTraces: 5,
        maxSamples: 40,
      });
      assertRunSucceeded(quintRun, `quint run --mbt (${spec.module})`);
      const traces = readdirSync(spec.traceDir).filter((name) => name.endsWith(".itf.json"));
      assert.ok(traces.length > 0, `${spec.module}: expected official Quint ITF traces`);
    }

    const analyze = runDartAnalyze(packageDir);
    assertRunSucceeded(analyze, "dart analyze (PBT generated package)");

    // The generated tests read QUINT_MBT_TRACE_DIR from the process environment,
    // so each spec is executed against its own official trace directory.
    const results = new Array(specs.length);
    let nextSpec = 0;
    const worker = async () => {
      while (true) {
        const current = nextSpec;
        nextSpec += 1;
        if (current >= specs.length) return;
        const spec = specs[current];
        results[current] = await runDartTestAsync(packageDir, {
          testPath: path.relative(packageDir, spec.testPath),
          traceDir: spec.traceDir,
        });
      }
    };
    const concurrency = Math.min(4, specs.length);
    await Promise.all(Array.from({ length: concurrency }, () => worker()));
    const failures = [];
    for (let i = 0; i < specs.length; i += 1) {
      const spec = specs[i];
      const testResult = results[i];
      if (testResult.status !== 0) {
        failures.push(
          `${spec.module} (seed=${spec.seed}) failed:\n${testResult.stdout}\n${testResult.stderr}`,
        );
      }
    }
    assert.equal(failures.length, 0, failures.join("\n\n"));
  } finally {
    cleanupTempDir(temp);
  }
});

// ---------------------------------------------------------------------------
// Parser and validator fuzzing PBT.
// ---------------------------------------------------------------------------

test("PBT: random valid IR ASTs and structural mutations validate cleanly", () => {
  const rng = createRng((PBT_SEED ^ 0xa5a5a5a5) >>> 0);
  for (let index = 0; index < PBT_RUNS; index += 1) {
    const ir = generateValidIr(rng, index);
    const serialized = JSON.stringify(ir);

    assert.equal(validateIr(ir), ir, `valid IR #${index} should validate`);
    assert.deepEqual(validateIr(serialized), ir, `valid IR text #${index}`);
    assert.deepEqual(parseJsonStrict(serialized), ir);
    assert.deepEqual(plainify(parseJsonLossless(serialized)), ir);
    const diagnosticsOk = validateIrDiagnostics(serialized);
    assert.equal(diagnosticsOk.ok, true, `diagnostics ok #${index}`);
    assert.deepEqual(diagnosticsOk.ir, ir);

    const mutation = rng.pick(IR_MUTATIONS);
    const cloned = clone(ir);
    const result = mutation.mutate(cloned, rng);
    const label = `iteration ${index}, mutation ${mutation.name}`;
    if (result.text !== undefined) {
      assertCleanCompileError(
        () => parseJsonStrict(result.text),
        result.expectedCodes,
        `${label} [parseJsonStrict]`,
      );
      assertCleanCompileError(
        () => parseJsonLossless(result.text),
        result.expectedCodes,
        `${label} [parseJsonLossless]`,
      );
      assertCleanCompileError(
        () => validateIr(result.text),
        result.expectedCodes,
        `${label} [validateIr text]`,
      );
      const diagnostics = validateIrDiagnostics(result.text);
      assert.equal(diagnostics.ok, false, `${label} expected diagnostics failure`);
      assert.ok(diagnostics.diagnostics.length > 0, label);
      assert.ok(
        diagnostics.diagnostics.every(
          (diagnostic) => diagnostic.code !== "E_INTERNAL",
        ),
        `${label}: unexpected internal diagnostic ${JSON.stringify(diagnostics.diagnostics)}`,
      );
    } else {
      assertCleanCompileError(
        () => validateIr(cloned),
        result.expectedCodes,
        `${label} [validateIr]`,
      );
      const diagnostics = validateIrDiagnostics(cloned);
      assert.equal(diagnostics.ok, false, `${label} expected diagnostics failure`);
      assert.ok(diagnostics.diagnostics.length > 0, label);
      assert.ok(
        diagnostics.diagnostics.every(
          (diagnostic) => diagnostic.code !== "E_INTERNAL",
        ),
        `${label}: unexpected internal diagnostic ${JSON.stringify(diagnostics.diagnostics)}`,
      );
    }
  }
});

test("PBT: JSON parsers handle huge BigInts, special strings, duplicates, and malformed input", () => {
  const rng = createRng((PBT_SEED ^ 0x3c6ef372) >>> 0);
  for (let index = 0; index < PBT_RUNS; index += 1) {
    const value = generateRandomJsonValue(rng, 4);
    const text = serializeJsonWithBigInts(value);
    const expectedLossless = transformJsonExpected(value);
    assert.deepEqual(
      plainify(parseJsonLossless(text)),
      expectedLossless,
      `lossless JSON #${index}: ${text.slice(0, 120)}`,
    );
    assert.deepEqual(parseJsonStrict(text), JSON.parse(text));

    // Duplicate object keys at arbitrary nesting depths must be rejected.
    if (text.startsWith("{")) {
      const duplicated =
        text === "{}"
          ? '{"dupKey":1,"dupKey":2}'
          : `${text.slice(0, -1)},"dupKey":1,"dupKey":2}`;
      assertCleanCompileError(
        () => parseJsonLossless(duplicated),
        ["E_DUPLICATE_KEY"],
        `dup lossless #${index}`,
      );
      assertCleanCompileError(
        () => parseJsonStrict(duplicated),
        ["E_DUPLICATE_KEY"],
        `dup strict #${index}`,
      );
    } else {
      const wrapped = `{"dupKey":1,"dupKey":2,"payload":${text}}`;
      assertCleanCompileError(
        () => parseJsonLossless(wrapped),
        ["E_DUPLICATE_KEY"],
        `dup wrapped lossless #${index}`,
      );
      assertCleanCompileError(
        () => parseJsonStrict(wrapped),
        ["E_DUPLICATE_KEY"],
        `dup wrapped strict #${index}`,
      );
    }

    // Truncated random JSON must raise CompileError, not SyntaxError/RangeError.
    const cut = rng.int(0, Math.max(0, text.length - 1));
    const malformed = `${text.slice(0, cut)}@`;
    assertCleanCompileError(
      () => parseJsonLossless(malformed),
      ["E_INVALID_JSON"],
      `malformed lossless #${index}`,
    );
    assertCleanCompileError(
      () => parseJsonStrict(malformed),
      ["E_INVALID_JSON"],
      `malformed strict #${index}`,
    );

    // Random non-IR JSON payloads must be reported as schema/version failures.
    const nonIr = value;
    const result = validateIrDiagnostics(nonIr);
    if (result.ok) {
      assert.fail(`non-IR JSON unexpectedly validated at #${index}: ${text.slice(0, 120)}`);
    }
    assert.ok(result.diagnostics.length > 0);
    assert.ok(
      result.diagnostics.every((diagnostic) => diagnostic.code !== "E_INTERNAL"),
      `non-IR JSON #${index}: ${JSON.stringify(result.diagnostics)}`,
    );
  }
});
