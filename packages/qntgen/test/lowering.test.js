import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  compileQuintFile,
  lowerQuintJson,
  parseJsonLossless,
  validateIr,
} from "../dist/index.js";
import {
  examplePath,
  fixturePath,
  readExample,
  repoRoot,
  withTempQuint,
} from "./helpers.js";

test("lowering counter.qnt matches the published example and validates", () => {
  const ir = compileQuintFile("tests/fixtures/phase0/counter.qnt", {
    cwd: repoRoot,
    main: "counter",
  });
  assert.deepEqual(ir, readExample("counter.ir.json"));
  assert.equal(validateIr(ir), ir);
});

test("lowering constructs.qnt matches the published example and validates", () => {
  const ir = compileQuintFile("tests/fixtures/phase0/constructs.qnt", {
    cwd: repoRoot,
    main: "constructs",
  });
  assert.deepEqual(ir, readExample("constructs.ir.json"));
  assert.equal(validateIr(ir), ir);
});

test("compilation output is byte-for-byte deterministic", () => {
  const first = compileQuintFile("tests/fixtures/phase0/counter.qnt", {
    cwd: repoRoot,
    main: "counter",
  });
  const second = compileQuintFile("tests/fixtures/phase0/counter.qnt", {
    cwd: repoRoot,
    main: "counter",
  });
  assert.equal(JSON.stringify(first), JSON.stringify(second));
  const constructsFirst = compileQuintFile("tests/fixtures/phase0/constructs.qnt", {
    cwd: repoRoot,
    main: "constructs",
  });
  const constructsSecond = compileQuintFile("tests/fixtures/phase0/constructs.qnt", {
    cwd: repoRoot,
    main: "constructs",
  });
  assert.equal(JSON.stringify(constructsFirst), JSON.stringify(constructsSecond));
});

test("lowerQuintJson parses fixture compile JSON losslessly and matches examples", () => {
  for (const [moduleName, exampleName] of [
    ["counter", "counter.ir.json"],
    ["constructs", "constructs.ir.json"],
  ]) {
    const raw = readFileSync(fixturePath(`${moduleName}.compile.json`), "utf8");
    const sourcePath = fixturePath(`${moduleName}.qnt`);
    const ir = lowerQuintJson(raw, {
      module: moduleName,
      projectRoot: repoRoot,
      sourcePath,
      quintVersion: "0.35.1",
    });
    assert.deepEqual(ir, readExample(exampleName));
    validateIr(ir);
  }
});

test("param_test.qnt lowers deterministic named nondet inputs and validates", () => {
  const ir = compileQuintFile("tests/fixtures/phase0/param_test.qnt", {
    cwd: repoRoot,
    main: "param_test",
  });
  validateIr(ir);
  assert.equal(ir.module, "param_test");
  assert.deepEqual(
    ir.state.map((field) => field.id),
    ["total", "lastDelta"],
  );
  assert.deepEqual(
    ir.actions.map((action) => action.id),
    ["addAmount", "reset"],
  );
  const add = ir.actions[0];
  assert.deepEqual(add.parameters.map((p) => p.id), ["delta"]);
  assert.deepEqual(add.trace.inputs, [{ parameterId: "delta", nondetKey: "d" }]);
  assert.deepEqual(ir.actions[1].trace.inputs, []);
  assert.deepEqual(ir.actions[1].guard, {
    kind: "boolean",
    type: { kind: "bool" },
    value: true,
  });
  const again = compileQuintFile("tests/fixtures/phase0/param_test.qnt", {
    cwd: repoRoot,
    main: "param_test",
  });
  assert.equal(JSON.stringify(ir), JSON.stringify(again));
});

test("lossless JSON parsing preserves 100000000000000000000 from param_test compile JSON", () => {
  const document = parseJsonLossless(
    readFileSync(fixturePath("param_test.compile.json"), "utf8"),
  );
  let found = false;
  const visit = (value) => {
    if (found) return;
    if (typeof value === "bigint") {
      if (value === 100000000000000000000n) found = true;
      return;
    }
    if (value === null || typeof value !== "object") return;
    if (Array.isArray(value)) {
      for (const item of value) visit(item);
      return;
    }
    for (const child of Object.values(value)) visit(child);
  };
  visit(document);
  assert.equal(found, true, "Expected exact bigint value in compile JSON");
});

test("large integer literals reach the IR without IEEE-754 rounding", () => {
  const source = `module big {
  var value: int
  action init = value' = 100000000000000000000
  action noop = value' = value
  action step = noop
}
`;
  const temp = withTempQuint(source, "big");
  try {
    const ir = compileQuintFile(temp.inputPath, {
      cwd: temp.dir,
      projectRoot: temp.dir,
      main: "big",
    });
    validateIr(ir);
    assert.equal(ir.initial[0].value.kind, "integer");
    assert.equal(ir.initial[0].value.value, "100000000000000000000");
  } finally {
    temp.cleanup();
  }
});

test("negative zero literal is canonicalized to 0", () => {
  const source = `module negzero {
  var value: int
  action init = value' = -0
  action noop = value' = value
  action step = noop
}
`;
  const temp = withTempQuint(source, "negzero");
  try {
    const ir = compileQuintFile(temp.inputPath, {
      cwd: temp.dir,
      projectRoot: temp.dir,
      main: "negzero",
    });
    validateIr(ir);
    const value = ir.initial[0].value;
    assert.equal(value.kind, "integer");
    assert.equal(value.value, "0");
  } finally {
    temp.cleanup();
  }
});

test("published examples load and validate independently", () => {
  for (const name of ["counter.ir.json", "constructs.ir.json", "ledger.ir.json"]) {
    const text = readFileSync(examplePath(name), "utf8");
    const ir = validateIr(text);
    assert.equal(ir.irVersion, "0.2");
  }
});
