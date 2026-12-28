import test from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { compileQuintFile, lowerQuintJson } from "../dist/index.js";
import {
  assertCompileError,
  findDeclaration,
  findNodeById,
  fixturePath,
  readFixtureCompileLossless,
  repoRoot,
  withTempQuint,
} from "./helpers.js";

function compileTemp(source, moduleName = "temp") {
  const temp = withTempQuint(source, moduleName);
  try {
    return compileQuintFile(temp.inputPath, {
      cwd: repoRoot,
      projectRoot: temp.dir,
      main: moduleName,
    });
  } finally {
    temp.cleanup();
  }
}

function expectTempFailure(source, code, moduleName = "temp") {
  const temp = withTempQuint(source, moduleName);
  try {
    return assertCompileError(
      () =>
        compileQuintFile(temp.inputPath, {
          cwd: repoRoot,
          projectRoot: temp.dir,
          main: moduleName,
        }),
      code,
    );
  } finally {
    temp.cleanup();
  }
}

test("rejects unsupported List state type", () => {
  expectTempFailure(
    `module lst {
  var xs: List[int]
  action init = xs' = List()
  action step = xs' = xs
}
`,
    "E_UNSUPPORTED_TYPE",
    "lst",
  );
});

test("rejects unsupported Set state type", () => {
  expectTempFailure(
    `module st {
  var xs: Set[int]
  action init = xs' = Set()
  action step = xs' = xs
}
`,
    "E_UNSUPPORTED_TYPE",
    "st",
  );
});

test("rejects unsupported idiv operator", () => {
  const error = expectTempFailure(
    `module idivmod {
  var x: int
  action init = x' = 0
  action go = all { x / 2 >= 0, x' = x + 1 }
  action step = go
}
`,
    "E_UNSUPPORTED_OPCODE",
    "idivmod",
  );
  assert.match(error.message, /idiv/);
});

test("rejects unsupported forall operator", () => {
  const error = expectTempFailure(
    `module forallmod {
  var x: int
  action init = x' = 0
  action go = all { Set(1, 2).forall(y => y > 0), x' = x + 1 }
  action step = go
}
`,
    "E_UNSUPPORTED_OPCODE",
    "forallmod",
  );
  assert.match(error.message, /forall/);
});

test("rejects non-deterministic init with any", () => {
  expectTempFailure(
    `module nondetinit {
  var x: int
  action init = any { x' = 1, x' = 2 }
  action step = x' = x
}
`,
    "E_NONDET_INIT",
    "nondetinit",
  );
});

test("rejects non-deterministic init with nondet let", () => {
  expectTempFailure(
    `module nondetlet {
  var x: int
  action init = {
    nondet d = oneOf(Set(1, 2))
    x' = d
  }
  action step = x' = x
}
`,
    "E_NONDET_INIT",
    "nondetlet",
  );
});

test("rejects init guard expressions", () => {
  expectTempFailure(
    `module initguard {
  var x: int
  action init = all { x >= 0, x' = 0 }
  action step = x' = x
}
`,
    "E_INIT_GUARD",
    "initguard",
  );
});

test("rejects init state references", () => {
  expectTempFailure(
    `module initref {
  var x: int
  action init = x' = x + 1
  action step = x' = x
}
`,
    "E_STATE_REF_IN_INIT",
    "initref",
  );
});

test("rejects missing state field update in an action", () => {
  const error = expectTempFailure(
    `module partial {
  var x: int
  var y: int
  action init = all { x' = 0, y' = 0 }
  action go = x' = 1
  action step = go
}
`,
    "E_MISSING_UPDATE",
    "partial",
  );
  assert.match(error.message, /y/);
});

test("lowerQuintJson rejects a missing update without validateIr", () => {
  const document = readFixtureCompileLossless("counter.compile.json");
  const increment = findDeclaration(document, "increment");
  assert.ok(increment);
  const originalExpression = increment.expr;
  increment.expr = {
    id: originalExpression.id,
    kind: "app",
    opcode: "actionAll",
    args: [],
  };

  assertCompileError(
    () =>
      lowerQuintJson(document, {
        module: "counter",
        projectRoot: repoRoot,
        sourcePath: fixturePath("counter.qnt"),
        quintVersion: "0.35.1",
      }),
    "E_MISSING_UPDATE",
  );
});

test("lowers finite nested variant and record nondeterministic choices", () => {
  const ir = compileTemp(
    `module nestedchoices {
  type Choice = Idle | Amount(int)
  type Entry = { choice: Choice, note: str }
  var entry: Entry

  action init = entry' = Rec("choice", Idle, "note", "init")
  action chooseEntry(c: Choice, recordValue: Entry): bool = entry' = recordValue
  action reset = entry' = Rec("choice", Idle, "note", "reset")
  action step = any {
    {
      nondet c = oneOf(Set(Idle, Amount(1), Amount(-2)))
      nondet chosenEntry = oneOf(Set(
        Rec("choice", Idle, "note", "first"),
        Rec("choice", Amount(3), "note", "second"),
      ))
      chooseEntry(c, chosenEntry)
    },
    reset,
  }
}
`,
    "nestedchoices",
  );
  const choose = ir.actions.find((action) => action.id === "chooseEntry");
  assert.ok(choose);
  assert.deepEqual(choose.trace.inputs, [
    { parameterId: "c", nondetKey: "c" },
    { parameterId: "recordValue", nondetKey: "chosenEntry" },
  ]);
});

test("rejects duplicate field update (Quint compile and lowering)", () => {
  // Quint itself diagnoses duplicate updates during compilation.
  expectTempFailure(
    `module dup {
  var x: int
  action init = x' = 0
  action go = all { x' = 1, x' = 2 }
  action step = go
}
`,
    undefined,
    "dup",
  );

  // The lowering layer must independently reject duplicate assignments in IR input.
  const document = readFixtureCompileLossless("counter.compile.json");
  const increment = findDeclaration(document, "increment");
  const originalAssign = increment.expr;
  increment.expr = {
    id: originalAssign.id,
    kind: "app",
    opcode: "actionAll",
    args: [originalAssign, originalAssign],
  };
  assertCompileError(
    () =>
      lowerQuintJson(document, {
        module: "counter",
        projectRoot: repoRoot,
        sourcePath: fixturePath("counter.qnt"),
        quintVersion: "0.35.1",
      }),
    "E_DUPLICATE_UPDATE",
  );
});

test("rejects recursive definitions (Quint compile and lowering)", () => {
  expectTempFailure(
    `module recmod {
  var x: int
  pure def f(y: int): int = f(y)
  action init = x' = 0
  action step = x' = f(x)
}
`,
    undefined,
    "recmod",
  );

  const document = readFixtureCompileLossless("constructs.compile.json");
  const helper = findDeclaration(document, "helper");
  const helperCall = findNodeById(document, 92);
  assert.ok(helperCall && helperCall.opcode === "helper");
  helper.expr.expr = helperCall;
  assertCompileError(
    () =>
      lowerQuintJson(document, {
        module: "constructs",
        projectRoot: repoRoot,
        sourcePath: fixturePath("constructs.qnt"),
        quintVersion: "0.35.1",
      }),
    "E_RECURSIVE_DEF",
  );
});

test("rejects nested any in step", () => {
  expectTempFailure(
    `module nested {
  var x: int
  action init = x' = 0
  action inc = x' = x + 1
  action dec = x' = x - 1
  action reset = x' = 0
  action step = any { any { inc, dec }, reset }
}
`,
    "E_NESTED_ANY",
    "nested",
  );
});

test("rejects ambiguous nondet mapping when action argument is derived", () => {
  expectTempFailure(
    `module amb {
  var x: int
  action init = x' = 0
  action go(d: int): bool = all { d > 0, x' = x + d }
  action step = {
    nondet d = oneOf(Set(1, 2))
    any { go(d + 1), x' = x }
  }
}
`,
    "E_AMBIGUOUS_NONDET",
    "amb",
  );
});

test("rejects ambiguous nondet mapping when action argument is a constant", () => {
  expectTempFailure(
    `module amb2 {
  var x: int
  action init = x' = 0
  action go(d: int): bool = all { d > 0, x' = x + d }
  action reset = x' = x
  action step = any { go(1), reset }
}
`,
    "E_AMBIGUOUS_NONDET",
    "amb2",
  );
});

test("rejects shadowed nondet names that collide in trace metadata", () => {
  expectTempFailure(
    `module amb3 {
  var x: int
  action init = x' = 0
  action go(d: int): bool = all { d > 0, x' = x + d }
  action reset = x' = x
  action step = {
    nondet d = oneOf(Set(1, 2))
    any {
      {
        nondet d = oneOf(Set(3, 4))
        go(d)
      },
      reset,
    }
  }
}
`,
    "E_AMBIGUOUS_NONDET",
    "amb3",
  );
});

test("rejects anonymous inline updates in step", () => {
  expectTempFailure(
    `module anon {
  var x: int
  action init = x' = 0
  action step = x' = x + 1
}
`,
    "E_ANONYMOUS_STEP_ACTION",
    "anon",
  );
});

test("rejects imports with E_UNSUPPORTED_IMPORT", () => {
  const temp = withTempQuint(
    `module imp {
  import missing.*
  var x: int
  action init = x' = 0
  action step = x' = x
}
`,
    "imp",
  );
  try {
    const error = assertCompileError(
      () =>
        compileQuintFile(temp.inputPath, {
          cwd: repoRoot,
          projectRoot: temp.dir,
          main: "imp",
        }),
      "E_UNSUPPORTED_IMPORT",
    );
    assert.ok(error.diagnostics.some((d) => d.code === "E_UNSUPPORTED_IMPORT"));
  } finally {
    temp.cleanup();
  }
});

test("unsupported construct raises structured diagnostics with location fields", () => {
  const temp = withTempQuint(
    `module diag {
  var x: int
  action init = x' = 0
  action go = x' = x / 2
  action step = go
}
`,
    "diag",
  );
  try {
    const error = assertCompileError(
      () =>
        compileQuintFile(temp.inputPath, {
          cwd: repoRoot,
          projectRoot: temp.dir,
          main: "diag",
        }),
      "E_UNSUPPORTED_OPCODE",
    );
    const diagnostic = error.diagnostics[0];
    assert.equal(diagnostic.code, "E_UNSUPPORTED_OPCODE");
    assert.equal(diagnostic.module, "diag");
    assert.equal(diagnostic.definition, "go");
    assert.equal(diagnostic.file, "diag.qnt");
    assert.ok(diagnostic.nodeId !== undefined);
  } finally {
    temp.cleanup();
  }
});
