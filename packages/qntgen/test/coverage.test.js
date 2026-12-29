import test from "node:test";
import assert from "node:assert/strict";
import { compileQuintFile, validateIr } from "../dist/index.js";
import { repoRoot, withTempQuint } from "./helpers.js";

function compileTemp(source, moduleName) {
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

function walkIr(value, visit) {
  if (value === null || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (const item of value) walkIr(item, visit);
    return;
  }
  visit(value);
  for (const child of Object.values(value)) walkIr(child, visit);
}

test("coverage: aliases, matchVariant, integer operators, n-ary booleans, conditionals, local vals, and action composition lower to valid IR", () => {
  const ir = compileTemp(
    `module coverage_features {
  type Credit = int
  type Tier = Basic | Gold(int)

  var credit: Credit
  var tier: Tier
  var count: int

  pure val base = (-7 / 2) + (-7 % 2) * 10 + (2 ^ 3)

  pure def label(t: Tier): str =
    match t {
      | Basic => "basic"
      | Gold(bonus) => if (bonus > 2) "gold+" else "gold"
    }

  pure def hasBonus(t: Tier): bool =
    match t {
      | Gold(_) => true
      | _ => false
    }

  pure def allTrue(a: bool, b: bool, c: bool): bool = and { a, b, c }
  pure def anyTrue(a: bool, b: bool, c: bool): bool = or { a, b, c }

  action init = {
    val seed = 20
    all {
      credit' = seed,
      tier' = Basic,
      count' = base + 1,
    }
  }

  action helper(amount: int): bool = all {
    credit >= amount,
    count' = count + (amount / 3) + (amount % 3) + (2 ^ 2),
    if (credit - amount >= 10) {
      all { credit' = credit - amount, tier' = Gold(3) }
    } else {
      all { credit' = credit - amount, tier' = Basic }
    },
  }

  action guardedApply(amount: int): bool = all {
    amount > 0,
    not(hasBonus(tier)),
    helper(amount),
  }

  action checkNary = all {
    allTrue(true, count >= 0, base < 0),
    anyTrue(false, hasBonus(Gold(3)), label(tier) == "basic"),
    credit' = credit,
    tier' = tier,
    count' = count,
  }

  action step = any {
    { nondet amount = oneOf(Set(1, 4, 12)); guardedApply(amount) },
    checkNary,
  }
}
`,
    "coverage_features",
  );
  validateIr(ir);

  assert.deepEqual(ir.types.map((type) => `${type.kind}:${type.name}`), [
    "variant:Tier",
  ]);
  assert.equal(ir.state.find((field) => field.id === "credit").type.kind, "int");
  assert.equal(ir.actions.some((action) => action.id === "helper"), false);
  const apply = ir.actions.find((action) => action.id === "guardedApply");
  assert.ok(apply);
  assert.deepEqual(apply.parameters.map((param) => param.id), ["amount"]);

  const nodes = [];
  walkIr(ir, (node) => {
    if (typeof node.kind === "string") nodes.push(node);
  });
  const ops = new Set(
    nodes.filter((node) => node.kind === "binary").map((node) => node.op),
  );
  for (const op of ["div", "mod", "pow", "and", "or"]) {
    assert.ok(ops.has(op), `Expected binary operator ${op}`);
  }
  const matches = nodes.filter((node) => node.kind === "matchVariant");
  assert.ok(matches.length >= 2, "Expected matchVariant expressions");
  const wildcardMatch = matches.find((node) =>
    node.cases.some((matchCase) => matchCase.tag === "_"),
  );
  assert.ok(wildcardMatch, "Expected a wildcard matchVariant");
  assert.ok(
    matches.some((node) =>
      node.cases.some((matchCase) => matchCase.tag === "Gold" && matchCase.binding),
    ),
    "Expected a matchVariant payload binding",
  );
  assert.ok(
    nodes.some((node) => node.kind === "let" && node.id === "seed"),
    "Expected init local val let node",
  );
  assert.ok(
    nodes.some((node) => node.kind === "if" && node.then),
    "Expected conditional update lowered to if expressions",
  );
  assert.ok(
    apply.updates.some((assignment) => assignment.value.kind === "if"),
    "Expected conditional field update in guardedApply",
  );
  const defs = new Set(ir.definitions.map((def) => def.id));
  assert.deepEqual([...defs].sort(), [
    "allTrue",
    "anyTrue",
    "base",
    "hasBonus",
    "label",
  ]);
});

test("coverage: action composition substitutes callee parameters and guards", () => {
  const ir = compileTemp(
    `module composition {
  var x: int
  var y: int

  action init = all { x' = 0, y' = 0 }

  action bump(step: int): bool = all {
    step > 0,
    x' = x + step,
    y' = y,
  }

  action reset = all { x' = 0, y' = 0 }

  action wrapper(delta: int): bool = all {
    delta < 10,
    bump(delta + 1),
  }

  action step = any {
    { nondet d = oneOf(Set(1, 2)); wrapper(d) },
    reset,
  }
}
`,
    "composition",
  );
  validateIr(ir);
  assert.deepEqual(ir.actions.map((action) => action.id), ["wrapper", "reset"]);
  const wrapper = ir.actions.find((action) => action.id === "wrapper");
  assert.ok(wrapper);
  const refs = [];
  walkIr(wrapper, (node) => {
    if (node.kind === "paramRef") refs.push(node.id);
  });
  assert.ok(refs.every((id) => id === "delta"), `Unexpected callee param refs: ${refs.join(", ")}`);
  const xUpdate = wrapper.updates.find((assignment) => assignment.fieldId === "x");
  assert.ok(xUpdate);
  assert.equal(xUpdate.value.kind, "binary");
  assert.equal(xUpdate.value.op, "add");
  const guardText = JSON.stringify(wrapper.guard);
  assert.match(guardText, /"value":"0"/);
});

test("coverage: type aliases to records and variants reuse canonical named types", () => {
  const ir = compileTemp(
    `module type_aliases {
  type Count = int
  type Pair = { left: Count, right: Count }
  type AliasPair = Pair
  type Choice = Keep | SetTo(Count)
  type AliasChoice = Choice

  var pair: AliasPair
  var choice: AliasChoice

  action init = all {
    pair' = { left: 1, right: 2 },
    choice' = Keep,
  }

  action update = all {
    pair' = { left: pair.right, right: pair.left },
    choice' = SetTo(pair.left),
  }

  action step = update
}
`,
    "type_aliases",
  );
  validateIr(ir);
  assert.deepEqual(ir.types.map((type) => type.name), ["Pair", "Choice"]);
  assert.equal(ir.state.find((field) => field.id === "pair").type.id, "Pair");
  assert.equal(ir.state.find((field) => field.id === "choice").type.id, "Choice");
});
