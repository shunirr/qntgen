import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import path from "node:path";
import { compileQuintFile, validateIr } from "../dist/index.js";
import { isInsideRoot, toProjectRelativePath } from "../dist/quint/project.js";
import { repoRoot, withTempQuint } from "./helpers.js";
import {
  assertRunSucceeded,
  cleanupTempDir,
  createTempDir,
  runDartAnalyze,
  runDartGenerator,
  runDartTest,
  runQuintMbt,
  writeDartPackage,
} from "./e2e-helpers.js";

function walkIr(value, visit) {
  if (value === null || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (const item of value) walkIr(item, visit);
    return;
  }
  visit(value);
  for (const child of Object.values(value)) walkIr(child, visit);
}

function collectExpressions(ir) {
  const expressions = [];
  walkIr(ir, (node) => {
    if (typeof node.kind === "string") expressions.push(node);
  });
  return expressions;
}

test("regression: parameter names ending with _<digits> are preserved by lowering", () => {
  const source = `module param_names {
  var total: int

  pure def add(arg_1: int, v_20: int, x_99: bool): int =
    if (x_99) arg_1 + v_20 else arg_1 - v_20

  action init = total' = 0

  action raise(arg_1: int): bool = all {
    arg_1 > 0,
    total' = add(arg_1, total, arg_1 > 0),
  }

  action step = {
    nondet d_1 = oneOf(Set(1, 2))
    raise(d_1)
  }
}
`;
  const temp = withTempQuint(source, "param_names");
  try {
    const ir = compileQuintFile(temp.inputPath, {
      cwd: temp.dir,
      projectRoot: temp.dir,
      main: "param_names",
    });
    validateIr(ir);
    const definition = ir.definitions.find((def) => def.id === "add");
    assert.ok(definition, "Expected add definition");
    assert.equal(definition.kind, "def");
    assert.deepEqual(
      definition.parameters.map((parameter) => parameter.id),
      ["arg_1", "v_20", "x_99"],
    );
    const definitionRefs = [];
    walkIr(definition.body, (node) => {
      if (node.kind === "paramRef") definitionRefs.push(node.id);
    });
    assert.deepEqual([...new Set(definitionRefs)].sort(), ["arg_1", "v_20", "x_99"]);

    const action = ir.actions.find((candidate) => candidate.id === "raise");
    assert.ok(action, "Expected raise action");
    assert.deepEqual(action.parameters.map((parameter) => parameter.id), ["arg_1"]);
    const actionRefs = [];
    walkIr(action, (node) => {
      if (node.kind === "paramRef") actionRefs.push(node.id);
    });
    assert.ok(actionRefs.length >= 3);
    assert.ok(actionRefs.every((id) => id === "arg_1"), `Unexpected param refs: ${actionRefs}`);
    assert.deepEqual(action.trace.inputs, [{ parameterId: "arg_1", nondetKey: "d_1" }]);
  } finally {
    temp.cleanup();
  }
});

test("regression: Quint val shadowing, implies/iff, and other/state/event names execute through qntgen_dart", () => {
  const moduleName = "regression_names";
  const source = `module regression_names {
  type Bag = { other: int, state: bool, event: str }
  type Event = None | Other(int) | State(bool)

  var other: int
  var state: Bag
  var event: Event

  val base = 100000000000000000000

  pure def shadow(x_1: int): int = {
    val bumped = x_1 + 1
    val x_1 = bumped * 2
    val other = x_1 + bumped
    other
  }

  action init = all {
    other' = 0,
    state' = { other: 1, state: true, event: "init" },
    event' = None,
  }

  action update(arg_1: int): bool = all {
    arg_1 > -5,
    (arg_1 >= 0) implies (arg_1 >= 1),
    state.state iff (arg_1 >= 0),
    event != Other(999),
    state != { other: -999, state: false, event: "never" },
    other' = shadow(arg_1) + base,
    state' = {
      other: state.other + arg_1,
      state: not(state.state),
      event: if (state.state) "toggled" else state.event,
    },
    event' = if (arg_1 == 0) Other(1) else State(state.state),
  }

  action stay = all {
    other' = other,
    state' = state,
    event' = event,
  }

  action step = any {
    {
      nondet v_20 = oneOf(Set(-2, 0, 2))
      update(v_20)
    },
    stay,
  }
}
`;
  const temp = createTempDir("qntgen-regression-");
  try {
    const specDir = path.join(temp, "spec");
    mkdirSync(specDir, { recursive: true });
    const specPath = path.join(specDir, `${moduleName}.qnt`);
    writeFileSync(specPath, source, "utf8");

    const first = compileQuintFile(specPath, {
      cwd: specDir,
      projectRoot: specDir,
      main: moduleName,
    });
    const second = compileQuintFile(specPath, {
      cwd: specDir,
      projectRoot: specDir,
      main: moduleName,
    });
    assert.deepEqual(second, first);
    assert.equal(JSON.stringify(second), JSON.stringify(first));
    validateIr(first);

    assert.deepEqual(
      first.state.map((field) => field.id),
      ["other", "state", "event"],
    );
    assert.deepEqual(
      first.actions.map((action) => action.id),
      ["update", "stay"],
    );
    assert.deepEqual(first.actions[0].parameters.map((parameter) => parameter.id), ["arg_1"]);
    const operations = new Set(
      collectExpressions(first)
        .filter((node) => node.kind === "binary" && typeof node.op === "string")
        .map((node) => node.op),
    );
    assert.ok(operations.has("implies"), "Expected implies operator in lowered IR");
    assert.ok(operations.has("iff"), "Expected iff operator in lowered IR");
    const shadowDefinition = first.definitions.find((definition) => definition.id === "shadow");
    assert.ok(shadowDefinition && shadowDefinition.kind === "def");
    assert.deepEqual(shadowDefinition.parameters.map((parameter) => parameter.id), ["x_1"]);
    const letIds = [];
    walkIr(shadowDefinition.body, (node) => {
      if (node.kind === "let") letIds.push(node.id);
    });
    assert.ok(letIds.length >= 3, "Expected nested let bindings in shadow helper");

    const irPath = path.join(temp, "regression.ir.json");
    writeFileSync(irPath, `${JSON.stringify(first, null, 2)}\n`, "utf8");

    const packageDir = path.join(temp, "dart");
    const packageName = "qntgen_regression";
    writeDartPackage(packageDir, packageName);
    const outDir = path.join(packageDir, "lib", "generated", moduleName);
    const testOutDir = path.join(packageDir, "test", "generated", moduleName);
    const generate = runDartGenerator({
      irPath,
      outDir,
      testOutDir,
      packageName,
      cwd: packageDir,
    });
    assertRunSucceeded(generate, "dart generate");
    assert.ok(existsSync(path.join(outDir, `${moduleName}.g.dart`)));
    assert.ok(existsSync(path.join(testOutDir, `${moduleName}.mbt.g.dart`)));
    assert.ok(existsSync(path.join(testOutDir, `${moduleName}_mbt_test.dart`)));

    const analyze = runDartAnalyze(packageDir);
    assertRunSucceeded(analyze, "dart analyze");

    const traceDir = path.join(temp, "traces");
    const quintRun = runQuintMbt({
      specPath,
      moduleName,
      traceDir,
      seed: "0x42",
      maxSteps: 12,
      nTraces: 5,
      maxSamples: 40,
    });
    assertRunSucceeded(quintRun, "quint run --mbt");
    const traces = readdirSync(traceDir).filter((name) => name.endsWith(".itf.json"));
    assert.ok(traces.length > 0, "Expected official Quint MBT traces");

    const dartTest = runDartTest(packageDir, {
      testPath: path.join(testOutDir, `${moduleName}_mbt_test.dart`),
      traceDir,
    });
    assertRunSucceeded(dartTest, "dart test (regression MBT)");
  } finally {
    cleanupTempDir(temp);
  }
});

test("regression: IR let binding shadowing (val x = x + 1) generates executable Dart", () => {
  // Quint 0.35.1 rejects a self-referential let such as `val x = x + 1` as
  // cyclic, so exercise the equivalent validated IR through Dart generation
  // and execution.
  const moduleName = "let_shadow";
  const ir = {
    irVersion: "0.2",
    module: moduleName,
    source: {
      quintVersion: "0.35.1",
      generatorVersion: "0.1.0",
      fingerprint: "a".repeat(64),
      mainFile: `${moduleName}.qnt`,
    },
    types: [],
    definitions: [
      {
        kind: "def",
        id: "bump",
        name: "bump",
        parameters: [{ id: "x", name: "x", type: { kind: "int" } }],
        returnType: { kind: "int" },
        body: {
          kind: "let",
          type: { kind: "int" },
          id: "x",
          value: {
            kind: "binary",
            type: { kind: "int" },
            op: "add",
            left: { kind: "paramRef", type: { kind: "int" }, id: "x" },
            right: { kind: "integer", type: { kind: "int" }, value: "1" },
          },
          body: { kind: "localRef", type: { kind: "int" }, id: "x" },
        },
      },
    ],
    state: [{ id: "count", name: "count", type: { kind: "int" }, traceKey: "count" }],
    initial: [{ fieldId: "count", value: { kind: "integer", type: { kind: "int" }, value: "0" } }],
    actions: [
      {
        id: "inc",
        name: "inc",
        parameters: [],
        guard: { kind: "boolean", type: { kind: "bool" }, value: true },
        updates: [
          {
            fieldId: "count",
            value: {
              kind: "call",
              type: { kind: "int" },
              definitionId: "bump",
              arguments: [{ kind: "stateRef", type: { kind: "int" }, id: "count" }],
            },
          },
        ],
        trace: { actionName: "inc", inputs: [] },
      },
    ],
  };
  validateIr(ir);

  const temp = createTempDir("qntgen-let-shadow-");
  try {
    const irPath = path.join(temp, `${moduleName}.ir.json`);
    writeFileSync(irPath, `${JSON.stringify(ir, null, 2)}\n`, "utf8");
    const packageDir = path.join(temp, "dart");
    const packageName = "qntgen_let_shadow";
    writeDartPackage(packageDir, packageName);
    const outDir = path.join(packageDir, "lib", "generated", moduleName);
    const testOutDir = path.join(packageDir, "test", "generated", moduleName);
    const generate = runDartGenerator({
      irPath,
      outDir,
      testOutDir,
      packageName,
      cwd: packageDir,
    });
    assertRunSucceeded(generate, "dart generate (let shadow)");
    const productionPath = path.join(outDir, `${moduleName}.g.dart`);
    const production = readFileSync(productionPath, "utf8");
    assert.match(production, /BigInt bump\(BigInt x\)/);
    assert.ok(production.includes("final _l0 = (x + BigInt.one);"));

    const customTestPath = path.join(packageDir, "test", "let_shadow_custom_test.dart");
    writeFileSync(
      customTestPath,
      `import 'package:${packageName}/generated/${moduleName}/${moduleName}.g.dart';
import 'package:test/test.dart';

void main() {
  test('let binding shadows parameter in generated Dart', () {
    expect(bump(BigInt.from(41)), BigInt.from(42));
    const machine = LetShadowMachine();
    final initial = machine.initial();
    final result = machine.reduce(initial, const Inc());
    expect(result is Applied, isTrue);
    expect((result as Applied).state.count, BigInt.one);
  });
}
`,
      "utf8",
    );

    const analyze = runDartAnalyze(packageDir);
    assertRunSucceeded(analyze, "dart analyze (let shadow)");
    const testResult = runDartTest(packageDir, {
      testPath: path.join("test", "let_shadow_custom_test.dart"),
    });
    assertRunSucceeded(testResult, "dart test (let shadow)");
  } finally {
    cleanupTempDir(temp);
  }
});

test("regression: standalone npm package works outside the monorepo with bundled schema", () => {
  const packageDir = path.join(repoRoot, "packages", "qntgen");
  const temp = createTempDir("qntgen-pack-");
  try {
    const packDir = path.join(temp, "tarball");
    mkdirSync(packDir, { recursive: true });
    const pack = spawnSync("npm", ["pack", "--pack-destination", packDir], {
      cwd: packageDir,
      encoding: "utf8",
      maxBuffer: 16 * 1024 * 1024,
    });
    assert.equal(pack.status, 0, `npm pack failed:\n${pack.stdout}\n${pack.stderr}`);
    const tarballName =
      pack.stdout
        .trim()
        .split(/\r?\n/)
        .map((line) => line.trim())
        .filter((line) => line.endsWith(".tgz"))
        .pop() ?? readdirSync(packDir).find((name) => name.endsWith(".tgz"));
    assert.ok(tarballName, `Unable to find produced tarball:\n${pack.stdout}`);
    const tarballPath = path.join(packDir, path.basename(tarballName));

    const unpackDir = path.join(temp, "unpacked");
    mkdirSync(unpackDir, { recursive: true });
    const unpack = spawnSync("tar", ["-xzf", tarballPath, "-C", unpackDir], {
      encoding: "utf8",
    });
    assert.equal(unpack.status, 0, `tar failed:\n${unpack.stderr}`);
    const unpackedPackage = path.join(unpackDir, "package");
    assert.ok(existsSync(path.join(unpackedPackage, "dist", "ir", "schema.json")));

    // Provide only the declared runtime dependencies outside the monorepo.
    mkdirSync(path.join(unpackedPackage, "node_modules"), { recursive: true });
    for (const dependency of ["ajv", "json-bigint"]) {
      const source = path.join(packageDir, "node_modules", dependency);
      assert.ok(existsSync(source), `Expected installed dependency ${dependency}`);
      symlinkSync(source, path.join(unpackedPackage, "node_modules", dependency), "dir");
    }

    const isolated = path.join(temp, "isolated");
    mkdirSync(isolated, { recursive: true });
    const cli = path.join(unpackedPackage, "dist", "cli", "index.js");
    const version = spawnSync(process.execPath, [cli, "--version"], {
      cwd: isolated,
      encoding: "utf8",
      env: { ...process.env },
    });
    assert.equal(version.status, 0, `${version.stdout}\n${version.stderr}`);
    assert.equal(version.stdout.trim(), "0.1.0");

    writeFileSync(
      path.join(isolated, "pack.qnt"),
      `module pack {
  var count: int
  action init = count' = 0
  action increment = count' = count + 1
  action step = increment
}
`,
      "utf8",
    );
    const pathWithQuint = [
      path.join(repoRoot, "node_modules", ".bin"),
      process.env.PATH ?? "",
    ].join(path.delimiter);
    const compile = spawnSync(
      process.execPath,
      [cli, "compile", "pack.qnt", "--main", "pack", "--out", "pack.ir.json"],
      {
        cwd: isolated,
        encoding: "utf8",
        env: { ...process.env, PATH: pathWithQuint },
      },
    );
    assert.equal(
      compile.status,
      0,
      `standalone compile failed:\n${compile.stdout}\n${compile.stderr}`,
    );
    assert.equal(compile.stderr, "");
    const compiledIr = JSON.parse(readFileSync(path.join(isolated, "pack.ir.json"), "utf8"));
    assert.equal(compiledIr.irVersion, "0.2");
    assert.equal(compiledIr.module, "pack");
    assert.deepEqual(
      compiledIr.state.map((field) => field.id),
      ["count"],
    );
  } finally {
    cleanupTempDir(temp);
  }
});

test("regression: toProjectRelativePath handles '..'-prefixed filenames inside root", () => {
  const root = path.resolve(repoRoot);
  assert.equal(isInsideRoot(root, path.join(root, "..spec.qnt")), true);
  assert.equal(toProjectRelativePath(root, path.join(root, "..spec.qnt")), "..spec.qnt");
  assert.equal(isInsideRoot(root, path.join(root, "..")), false);
  assert.throws(() => toProjectRelativePath(root, path.join(root, "..", "outside.qnt")));
});

test("regression: adversarial escaping, shared nondetKey, and core/framework name collisions", () => {
  const temp = createTempDir("qntgen-adv-e2e-");
  try {
    const specDir = path.join(temp, "specs");
    mkdirSync(specDir, { recursive: true });
    const specPath = path.join(specDir, "adv_edge.qnt");
    const moduleName = "adv_edge";
    const packageName = "adv_edge_test_pkg";

    writeFileSync(
      specPath,
      `module adv_edge {
  type ItfInt = Leaf | Node(int)

  val state = 40
  val event = 2
  val a_b = 1
  val num = 3
  val price = "$100"
  val interpolated = "$state"

  def useOuter(aB: int): int = aB + a_b + state + event + num

  var total: int
  var identical: bool
  var msg: str
  var node: ItfInt

  action init = all {
    total' = 0,
    identical' = false,
    msg' = "",
    node' = Leaf,
  }

  action act(x: int, y: int): bool = all {
    x > 0,
    total' = total + useOuter(x + y),
    identical' = not(identical),
    msg' = if (x == 1) price else interpolated,
    node' = Node(x),
  }

  action step = any {
    {
      nondet a = oneOf(Set(1, 2))
      act(a, a)
    }
  }
}
`,
      "utf8",
    );

    const ir = compileQuintFile(specPath, { main: moduleName });
    const validated = validateIr(ir);
    assert.deepEqual(
      validated.actions[0].trace.inputs.map((item) => item.nondetKey),
      ["a", "a"],
    );

    const packageDir = path.join(temp, "dart_pkg");
    writeDartPackage(packageDir, packageName);
    const irPath = path.join(temp, `${moduleName}.ir.json`);
    writeFileSync(irPath, JSON.stringify(ir, null, 2), "utf8");
    const gen = runDartGenerator({
      irPath,
      outDir: path.join(packageDir, "lib", "generated", moduleName),
      testOutDir: path.join(packageDir, "test", "generated", moduleName),
      packageName,
      cwd: packageDir,
    });
    assertRunSucceeded(gen, "dart generate (adversarial e2e)");

    const traceDir = path.join(temp, "traces");
    const quintMbt = runQuintMbt({
      specPath,
      moduleName,
      traceDir,
      seed: "0x42",
      maxSteps: 10,
      nTraces: 8,
      maxSamples: 100,
    });
    assertRunSucceeded(quintMbt, "quint mbt (adversarial e2e)");

    const mbtTest = runDartTest(packageDir, {
      testPath: path.join("test", "generated", moduleName, `${moduleName}_mbt_test.dart`),
      traceDir,
    });
    assertRunSucceeded(mbtTest, "dart test (adversarial e2e)");

    const customTestPath = path.join(packageDir, "test", "adv_edge_custom_test.dart");
    writeFileSync(
      customTestPath,
      `import 'package:${packageName}/generated/adv_edge/adv_edge.g.dart';
import 'package:test/test.dart';

void main() {
  test('evaluates dollar strings, non-shadowing params, and identical field', () {
    expect(price, r'$100');
    expect(interpolated, r'$state');
    expect(useOuter(BigInt.from(2)), BigInt.from(48));
    const machine = AdvEdgeMachine();
    final s0 = machine.initial();
    final r1 = machine.reduce(s0, Act(x: BigInt.one, y: BigInt.one));
    expect(r1 is Applied, isTrue);
    final s1 = (r1 as Applied).state;
    expect(s1.msg, r'$100');
    expect(s1.identicalValue, isTrue);
    expect(s1.total, BigInt.from(48));
    final r2 = machine.reduce(s1, Act(x: BigInt.two, y: BigInt.two));
    expect((r2 as Applied).state.msg, r'$state');
  });
}
`,
      "utf8",
    );

    const analyze = runDartAnalyze(packageDir);
    assertRunSucceeded(analyze, "dart analyze (adversarial e2e)");
    const customTest = runDartTest(packageDir, { testPath: path.join("test", "adv_edge_custom_test.dart") });
    assertRunSucceeded(customTest, "dart test custom (adversarial e2e)");
  } finally {
    cleanupTempDir(temp);
  }
});
