import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { examplePath, assertCompileError, readExample } from "./helpers.js";
import { CompileError, validateIr, validateIrDiagnostics } from "../dist/index.js";

function cloneExample(name) {
  return structuredClone(readExample(name));
}

test("rejects duplicate JSON object keys at root with E_DUPLICATE_KEY", () => {
  const text = readFileSync(examplePath("counter.ir.json"), "utf8");
  const duplicated = text.replace(
    '"irVersion": "0.2",',
    '"irVersion": "0.2",\n  "irVersion": "0.2",',
  );
  assert.notEqual(duplicated, text);
  const error = assertCompileError(() => validateIr(duplicated), "E_DUPLICATE_KEY");
  assert.match(error.message, /Duplicate JSON object key "irVersion"/);
});

test("rejects duplicate JSON object keys in nested objects", () => {
  const text = readFileSync(examplePath("counter.ir.json"), "utf8");
  const duplicated = text.replace(
    '"traceKey": "count"',
    '"traceKey": "count",\n      "traceKey": "count"',
  );
  assert.notEqual(duplicated, text);
  assertCompileError(() => validateIr(duplicated), "E_DUPLICATE_KEY");
});

test("rejects bad irVersion and missing irVersion", () => {
  const bad = cloneExample("counter.ir.json");
  bad.irVersion = "9.9";
  const error = assertCompileError(() => validateIr(bad), "E_INVALID_IR_VERSION");
  assert.match(error.message, /9\.9/);

  const missing = cloneExample("counter.ir.json");
  delete missing.irVersion;
  assertCompileError(() => validateIr(missing), "E_INVALID_IR_VERSION");
});

test("rejects schema violations such as missing action updates field", () => {
  const ir = cloneExample("counter.ir.json");
  delete ir.actions[0].updates;
  assertCompileError(() => validateIr(ir), "E_SCHEMA_INVALID");
});

test("rejects expression type annotation mismatch", () => {
  const ir = cloneExample("counter.ir.json");
  ir.initial[0].value.type = { kind: "bool" };
  assertCompileError(() => validateIr(ir), "E_TYPE_MISMATCH");
});

test("checks types in unreachable if branches too", () => {
  const ir = cloneExample("constructs.ir.json");
  const helper = ir.definitions[0];
  helper.body.body = {
    kind: "if",
    type: { kind: "int" },
    condition: { kind: "boolean", type: { kind: "bool" }, value: true },
    then: { kind: "boolean", type: { kind: "bool" }, value: true },
    else: { kind: "integer", type: { kind: "int" }, value: "0" },
  };
  assertCompileError(() => validateIr(ir), "E_TYPE_MISMATCH");
});

test("rejects cyclic definition dependencies", () => {
  const ir = cloneExample("constructs.ir.json");
  const helper = ir.definitions[0];
  helper.body = {
    kind: "call",
    type: { kind: "int" },
    definitionId: "helper",
    arguments: [
      { kind: "paramRef", type: { kind: "int" }, id: "x" },
      { kind: "paramRef", type: { kind: "bool" }, id: "y" },
    ],
  };
  const error = assertCompileError(() => validateIr(ir), "E_CYCLE");
  assert.match(error.message, /helper/);
});

test("rejects missing state field assignment in updates", () => {
  const ir = cloneExample("constructs.ir.json");
  const action = ir.actions.find((a) => a.name === "go");
  action.updates = action.updates.filter((u) => u.fieldId !== "neg");
  const error = assertCompileError(() => validateIr(ir), "E_MISSING_UPDATE");
  assert.match(error.message, /neg/);
});

test("rejects stateRef in initial state", () => {
  const ir = cloneExample("counter.ir.json");
  ir.initial[0].value = {
    kind: "stateRef",
    type: { kind: "int" },
    id: "count",
  };
  assertCompileError(() => validateIr(ir), "E_SCOPE_STATE_REF");
});

test("rejects stateRef inside a val definition", () => {
  const ir = cloneExample("constructs.ir.json");
  ir.definitions.push({
    kind: "val",
    id: "flagVal",
    name: "flagVal",
    type: { kind: "bool" },
    value: { kind: "stateRef", type: { kind: "bool" }, id: "flag" },
  });
  assertCompileError(() => validateIr(ir), "E_SCOPE_STATE_REF");
});

test("rejects out-of-scope paramRef in a val definition", () => {
  const ir = cloneExample("counter.ir.json");
  ir.definitions.push({
    kind: "val",
    id: "orphan",
    name: "orphan",
    type: { kind: "int" },
    value: { kind: "paramRef", type: { kind: "int" }, id: "n" },
  });
  assertCompileError(() => validateIr(ir), "E_SCOPE_PARAM_REF");
});

test("rejects duplicate traceKey and reserved metadata traceKey", () => {
  const duplicate = cloneExample("constructs.ir.json");
  duplicate.state[1].traceKey = duplicate.state[0].traceKey;
  assertCompileError(() => validateIr(duplicate), "E_DUPLICATE_TRACE_KEY");

  const reserved = cloneExample("counter.ir.json");
  reserved.state[0].traceKey = "#meta";
  assertCompileError(() => validateIr(reserved), "E_RESERVED_TRACE_KEY");

  const mbtReserved = cloneExample("counter.ir.json");
  mbtReserved.state[0].traceKey = "mbt::actionTaken";
  assertCompileError(() => validateIr(mbtReserved), "E_RESERVED_TRACE_KEY");
});

test("rejects duplicate action trace actionName and duplicate IDs", () => {
  const ir = cloneExample("constructs.ir.json");
  const first = ir.actions[0];
  const second = ir.actions[1];
  second.trace.actionName = first.trace.actionName;
  assertCompileError(() => validateIr(ir), "E_DUPLICATE_ACTION_NAME");

  const duplicateId = cloneExample("counter.ir.json");
  duplicateId.actions[1].id = duplicateId.actions[0].id;
  assertCompileError(() => validateIr(duplicateId), "E_DUPLICATE_ID");
});

test("rejects incomplete record values and bad variant tags", () => {
  const ir = cloneExample("constructs.ir.json");
  const pairInit = ir.initial.find((a) => a.fieldId === "pair");
  pairInit.value.fields = pairInit.value.fields.filter((f) => f.name !== "b");
  assertCompileError(() => validateIr(ir), "E_MISSING_FIELD");

  const badTag = cloneExample("constructs.ir.json");
  const go = badTag.actions.find((a) => a.name === "go");
  const statusUpdate = go.updates.find((u) => u.fieldId === "status");
  statusUpdate.value.tag = "Unknown";
  assertCompileError(() => validateIr(badTag), "E_UNKNOWN_TAG");
});

test("rejects malformed matchVariant IR cases and incomplete matches", () => {
  const missingBinding = cloneExample("ledger.ir.json");
  const label = missingBinding.definitions.find((def) => def.id === "labelFor");
  delete label.body.cases[0].binding;
  assertCompileError(() => validateIr(missingBinding), "E_INVALID_MATCH_BINDING");

  const wildcardBinding = cloneExample("ledger.ir.json");
  const premium = wildcardBinding.definitions.find((def) => def.id === "isPremium");
  premium.body.cases[1].binding = "payload";
  assertCompileError(() => validateIr(wildcardBinding), "E_INVALID_MATCH_BINDING");

  const unknownTag = cloneExample("ledger.ir.json");
  const labelUnknown = unknownTag.definitions.find((def) => def.id === "labelFor");
  labelUnknown.body.cases[0].tag = "Missing";
  assertCompileError(() => validateIr(unknownTag), "E_UNKNOWN_TAG");

  const duplicateTag = cloneExample("ledger.ir.json");
  const labelDuplicate = duplicateTag.definitions.find((def) => def.id === "labelFor");
  labelDuplicate.body.cases[1].tag = "Basic";
  assertCompileError(() => validateIr(duplicateTag), "E_DUPLICATE_TAG");

  const incomplete = cloneExample("ledger.ir.json");
  const premiumIncomplete = incomplete.definitions.find((def) => def.id === "isPremium");
  premiumIncomplete.body.cases = [premiumIncomplete.body.cases[0]];
  assertCompileError(() => validateIr(incomplete), "E_INCOMPLETE_MATCH");
});

test("rejects unknown named type references", () => {
  const ir = cloneExample("constructs.ir.json");
  ir.state[0].type = { kind: "typeRef", id: "MissingType" };
  assertCompileError(() => validateIr(ir), "E_UNKNOWN_TYPE_REF");
});

test("validateIrDiagnostics returns structured failures without throwing", () => {
  const ir = cloneExample("counter.ir.json");
  delete ir.actions[0].updates;
  const result = validateIrDiagnostics(ir);
  assert.equal(result.ok, false);
  assert.ok(result.diagnostics.length > 0);
  assert.ok(result.diagnostics.every((d) => d.code === "E_SCHEMA_INVALID"));
});

test("valid documents pass validateIr and round-trip through JSON text", () => {
  const ir = cloneExample("constructs.ir.json");
  const validated = validateIr(JSON.stringify(ir));
  assert.deepEqual(validated, ir);
});

test("CompileError exposes diagnostics array", () => {
  const error = assertCompileError(() => validateIr({ irVersion: "0.0" }), "E_INVALID_IR_VERSION");
  assert.ok(error instanceof CompileError);
  assert.equal(error.diagnostics.length, 1);
});
