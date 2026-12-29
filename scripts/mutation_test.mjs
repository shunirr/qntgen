#!/usr/bin/env node
import { spawn, spawnSync } from "node:child_process";
import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");

function resolveDartCmd() {
  const fvmWhich = spawnSync("fvm", ["exec", "which", "dart"], {
    cwd: repoRoot,
    encoding: "utf8",
  });
  if (!fvmWhich.error && fvmWhich.status === 0) {
    const resolved = fvmWhich.stdout
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean)
      .pop();
    if (resolved && existsSync(resolved)) {
      return { bin: resolved, prefix: [] };
    }
  }
  const fvmCheck = spawnSync("fvm", ["--version"], { encoding: "utf8" });
  if (fvmCheck.status === 0) {
    return { bin: "fvm", prefix: ["dart"] };
  }
  return { bin: "dart", prefix: [] };
}

const dartCmd = resolveDartCmd();
const tscBin = path.join(repoRoot, "node_modules", ".bin", "tsc");

function runChecked(bin, args, cwd) {
  const res = spawnSync(bin, args, {
    cwd,
    encoding: "utf8",
    maxBuffer: 16 * 1024 * 1024,
  });
  if (res.status !== 0) {
    throw new Error(
      `Command failed (${bin} ${args.join(" ")}) in ${cwd}:\n${res.stdout}\n${res.stderr}`,
    );
  }
}

function runDartPubGetLocked(cwd) {
  const offline = spawnSync(
    dartCmd.bin,
    [...dartCmd.prefix, "pub", "get", "--offline", "--enforce-lockfile"],
    { cwd, encoding: "utf8", maxBuffer: 16 * 1024 * 1024 },
  );
  if (offline.status === 0) return;
  runChecked(dartCmd.bin, [...dartCmd.prefix, "pub", "get", "--enforce-lockfile"], cwd);
}

function spawnAsync(bin, args, cwd, env = process.env) {
  return new Promise((resolve, reject) => {
    const child = spawn(bin, args, {
      cwd,
      env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.setEncoding("utf8");
    child.stderr.setEncoding("utf8");
    child.stdout.on("data", (chunk) => {
      stdout += chunk;
    });
    child.stderr.on("data", (chunk) => {
      stderr += chunk;
    });
    child.on("error", reject);
    child.on("close", (status) => {
      resolve({ status: status ?? 1, stdout, stderr });
    });
  });
}

function dartTestCommand(tmpRoot, pkg, testFiles, testArgs = []) {
  const runner = path.join(tmpRoot, "scripts", "dart_test_runner.mjs");
  const runnerArgs = testFiles.flatMap((file) => ["--file", file]);
  if (testArgs.length > 0) runnerArgs.push("--", ...testArgs);
  return {
    steps: [[process.execPath, [runner, ...runnerArgs], path.join(tmpRoot, "packages", pkg)]],
    env: {
      ...process.env,
      QNTGEN_DART_COMMAND: dartCmd.bin,
      QNTGEN_DART_PREFIX: JSON.stringify(dartCmd.prefix),
    },
  };
}

function tsMutantCommand(tmpRoot, testFile) {
  const qntgenDir = path.join(tmpRoot, "packages", "qntgen");
  return {
    steps: [
      [tscBin, ["-p", "tsconfig.json"], qntgenDir],
      [process.execPath, ["--test", testFile], tmpRoot],
    ],
    env: process.env,
  };
}

function setupTempWorkspace() {
  const tmpRoot = mkdtempSync(path.join(os.tmpdir(), "qntgen-src-mut-"));

  // Copy minimal workspace needed by qntgen, qntgen_dart, qntgen_mbt.
  mkdirSync(path.join(tmpRoot, "packages"), { recursive: true });
  mkdirSync(path.join(tmpRoot, "scripts"), { recursive: true });
  cpSync(
    path.join(repoRoot, "scripts", "dart_test_runner.mjs"),
    path.join(tmpRoot, "scripts", "dart_test_runner.mjs"),
  );
  cpSync(path.join(repoRoot, "ir"), path.join(tmpRoot, "ir"), { recursive: true });
  cpSync(path.join(repoRoot, "tests", "fixtures"), path.join(tmpRoot, "tests", "fixtures"), {
    recursive: true,
  });
  cpSync(path.join(repoRoot, "package.json"), path.join(tmpRoot, "package.json"));
  cpSync(path.join(repoRoot, "pnpm-workspace.yaml"), path.join(tmpRoot, "pnpm-workspace.yaml"));
  cpSync(path.join(repoRoot, ".npmrc"), path.join(tmpRoot, ".npmrc"));
  cpSync(path.join(repoRoot, ".fvmrc"), path.join(tmpRoot, ".fvmrc"));

  for (const pkg of ["qntgen", "qntgen_dart", "qntgen_mbt"]) {
    cpSync(path.join(repoRoot, "packages", pkg), path.join(tmpRoot, "packages", pkg), {
      recursive: true,
      filter: (src) =>
        !src.includes(`${path.sep}node_modules`) &&
        !src.includes(`${path.sep}.dart_tool`) &&
        !src.includes(`${path.sep}dist`),
    });
  }

  // Symlink node_modules for fast TS execution without network install.
  if (existsSync(path.join(repoRoot, "node_modules"))) {
    symlinkSync(
      path.join(repoRoot, "node_modules"),
      path.join(tmpRoot, "node_modules"),
      "dir",
    );
  }
  if (existsSync(path.join(repoRoot, "packages", "qntgen", "node_modules"))) {
    symlinkSync(
      path.join(repoRoot, "packages", "qntgen", "node_modules"),
      path.join(tmpRoot, "packages", "qntgen", "node_modules"),
      "dir",
    );
  }

  // Baseline build + pub get in temp workspace.
  runChecked("pnpm", ["--filter", "@shunirr/qntgen", "build"], tmpRoot);
  for (const dartPkg of ["qntgen_mbt", "qntgen_dart"]) {
    const pkgDir = path.join(tmpRoot, "packages", dartPkg);
    runDartPubGetLocked(pkgDir);
  }

  return tmpRoot;
}

const mutants = [
  // --- packages/qntgen (TypeScript frontend) ---
  {
    id: "ts-dup-json-keys",
    pkg: "qntgen",
    file: "packages/qntgen/src/quint/json.ts",
    target: "        if (keys.has(key)) {",
    replacement: "        if (false && keys.has(key)) {",
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-validate.test.js"),
  },
  {
    id: "ts-lossy-bigint",
    pkg: "qntgen",
    file: "packages/qntgen/src/quint/json.ts",
    target: "  useNativeBigInt: true,\n  alwaysParseAsBig: true,",
    replacement: "  useNativeBigInt: false,\n  alwaysParseAsBig: false,",
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/lowering.test.js"),
  },
  {
    id: "ts-init-state-ref",
    pkg: "qntgen",
    file: "packages/qntgen/src/lower/index.ts",
    target: `      contextKind: "initial",\n      definitionName: String(decl.name),\n      params: new Map(),\n      locals: new Map(),\n      allowStateRefs: false,`,
    replacement: `      contextKind: "initial",\n      definitionName: String(decl.name),\n      params: new Map(),\n      locals: new Map(),\n      allowStateRefs: true,`,
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-compile.test.js"),
  },
  {
    id: "ts-missing-update-check",
    pkg: "qntgen",
    file: "packages/qntgen/src/lower/index.ts",
    target: '    this.checkCoverage(updates, ctx, "update");',
    replacement: '    // mutated: skipped checkCoverage(updates)',
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-compile.test.js"),
  },
  {
    id: "ts-nested-any",
    pkg: "qntgen",
    file: "packages/qntgen/src/lower/index.ts",
    target: "        if (branchMode) {",
    replacement: "        if (false && branchMode) {",
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-compile.test.js"),
  },
  {
    id: "ts-semantic-state-scope",
    pkg: "qntgen",
    file: "packages/qntgen/src/validation/semantic.ts",
    target: "        if (!scope.allowState) {",
    replacement: "        if (false) {",
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-validate.test.js"),
  },
  {
    id: "ts-semantic-if-branch-type",
    pkg: "qntgen",
    file: "packages/qntgen/src/validation/semantic.ts",
    target: "        if (!sameType(expression.then.type, expression.else.type)) {",
    replacement: "        if (false) {",
    testCmd: (tmpRoot) =>
      tsMutantCommand(tmpRoot, "packages/qntgen/test/negative-validate.test.js"),
  },

  // --- packages/qntgen_dart (Dart codegen & IR loader) ---
  {
    id: "dart-codegen-dup-json-keys",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/ir/ir_loader.dart",
    target: "      if (result.containsKey(key)) {",
    replacement: "      if (false && result.containsKey(key)) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/codegen_test.dart"], [
        "--name",
        "loads counter and rejects unsupported versions and fields",
      ]),
  },
  {
    id: "dart-codegen-ir-version",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/ir/ir_loader.dart",
    target: "  if (_string(root['irVersion'], r'$.irVersion') != '0.2') {",
    replacement: "  if (_string(root['irVersion'], r'$.irVersion') == '9.9') {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/codegen_test.dart"], [
        "--name",
        "loads counter and rejects unsupported versions and fields",
      ]),
  },
  {
    id: "dart-codegen-implies",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/codegen/dart_emitter.dart",
    target: "          case 'implies':\n            return '(!(\$left) || (\$right))';",
    replacement: "          case 'implies':\n            return '((\$left) || (\$right))';",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/regression_and_pbt_test.dart"], [
        "--name",
        "implies and iff truth table over compound operands evaluates correctly",
      ]),
  },
  {
    id: "dart-codegen-iff",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/codegen/dart_emitter.dart",
    target: "          case 'iff':\n            return '((\$left) == (\$right))';",
    replacement: "          case 'iff':\n            return '((\$left) != (\$right))';",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/regression_and_pbt_test.dart"], [
        "--name",
        "implies and iff truth table over compound operands evaluates correctly",
      ]),
  },
  {
    id: "dart-codegen-equality-other",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/codegen/dart_emitter.dart",
    target: "          return 'other.$field == $receiver';",
    replacement: "          return 'other.$field == $field';",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/regression_and_pbt_test.dart"], [
        "--name",
        "state and record fields named other compare structurally",
      ]),
  },
  {
    id: "dart-codegen-top-collision",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/codegen/identifiers.dart",
    target: "  String _claim(String candidate, String scope, String original) {\n    final existing = _topLevel[candidate];\n    if (existing != null) {",
    replacement: "  String _claim(String candidate, String scope, String original) {\n    final existing = _topLevel[candidate];\n    if (false && existing != null) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/codegen_test.dart"], [
        "--name",
        "rejects incomplete updates and identifier collisions",
      ]),
  },

  // --- packages/qntgen_mbt (Dart MBT runtime) ---
  {
    id: "dart-mbt-record-len",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/itf_value.dart",
    target: "    if (other.fields.length != fields.length) return false;",
    replacement: "    // mutated: skipped record length check",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/itf_value_test.dart"]),
  },
  {
    id: "dart-mbt-raw-json-num",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/itf_value.dart",
    target: "  if (json is num) {",
    replacement: "  if (json is num) return ItfInt(BigInt.from(json.toInt()));\n  if (json is num) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/itf_value_test.dart"]),
  },
  {
    id: "dart-codegen-variant-param-decode",
    pkg: "qntgen_dart",
    file: "packages/qntgen_dart/lib/src/codegen/dart_emitter.dart",
    target: "cases.write(\"        '\${_escapeDart(tag)}' => \$decoded,\\n\");",
    replacement:
      "cases.write(\"        '\${_escapeDart(tag)}' => throw qnt_mbt.MbtProtocolException('mutated'),\\n\");",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_dart", ["test/regression_and_pbt_test.dart"], [
        "--name",
        "E2E variant action parameter decodes through Quint MBT",
      ]),
  },
  {
    id: "dart-mbt-dup-json-keys",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/itf_decoder.dart",
    target: "      if (!keys.add(key)) {",
    replacement: "      if (false && !keys.add(key)) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", [
        "test/itf_decoder_test.dart",
        "test/regression_and_pbt_test.dart",
      ]),
  },
  {
    id: "dart-mbt-init-action",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/itf_decoder.dart",
    target: "  if (states.first.actionTaken != 'init') {",
    replacement: "  if (false && states.first.actionTaken != 'init') {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/itf_decoder_test.dart"]),
  },
  {
    id: "dart-mbt-missing-snapshot-key",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/mbt_runner.dart",
    target: "  if (missingInSnapshot.isNotEmpty) {",
    replacement: "  if (false && missingInSnapshot.isNotEmpty) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/mbt_runner_test.dart"]),
  },
  {
    id: "dart-mbt-rejected-is-ok",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/mbt_runner.dart",
    target: "              case ReplayRejected<S>():\n                mismatches.add(",
    replacement: "              case ReplayRejected<S>():\n                if (false) mismatches.add(",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/mbt_runner_test.dart"]),
  },
  {
    id: "dart-mbt-coverage-check",
    pkg: "qntgen_mbt",
    file: "packages/qntgen_mbt/lib/src/mbt_runner.dart",
    target: "    if (requireCoverage && expectedActions != null) {",
    replacement: "    if (false && requireCoverage && expectedActions != null) {",
    testCmd: (tmpRoot) =>
      dartTestCommand(tmpRoot, "qntgen_mbt", ["test/mbt_runner_test.dart"]),
  },
];

function resolveConcurrency() {
  const raw = process.env.QNTGEN_MUTATION_CONCURRENCY;
  if (raw !== undefined && raw.trim() !== "") {
    const parsed = Number.parseInt(raw, 10);
    if (!Number.isSafeInteger(parsed) || parsed < 1 || parsed > 16) {
      throw new Error(`QNTGEN_MUTATION_CONCURRENCY must be between 1 and 16 (got ${raw}).`);
    }
    return Math.min(parsed, mutants.length);
  }
  const cpuCount = typeof os.availableParallelism === "function" ? os.availableParallelism() : 2;
  return Math.min(4, Math.max(1, cpuCount), mutants.length);
}

async function runMutant(tmpRoot, mutant) {
  const filePath = path.join(tmpRoot, mutant.file);
  const original = readFileSync(filePath, "utf8");
  if (!original.includes(mutant.target)) {
    throw new Error(`Mutant "${mutant.id}" target not found in ${mutant.file}`);
  }
  const mutated = original.replace(mutant.target, mutant.replacement);
  writeFileSync(filePath, mutated, "utf8");

  try {
    const { steps, env } = mutant.testCmd(tmpRoot);
    let killed = false;
    for (const [bin, args, cwd] of steps) {
      const res = await spawnAsync(bin, args, cwd, env);
      if (res.status !== 0) {
        killed = true;
        break;
      }
    }
    return { mutant, killed };
  } finally {
    writeFileSync(filePath, original, "utf8");
  }
}

const concurrency = resolveConcurrency();
const workerRoots = [];
const results = new Array(mutants.length);
let nextIndex = 0;

try {
  for (let i = 0; i < concurrency; i += 1) {
    workerRoots.push(setupTempWorkspace());
  }

  await Promise.all(
    workerRoots.map(async (tmpRoot) => {
      let distDirty = false;
      while (true) {
        const index = nextIndex;
        if (index >= mutants.length) return;
        nextIndex += 1;
        const mutant = mutants[index];
        if (mutant.pkg !== "qntgen" && distDirty) {
          const rebuild = await spawnAsync(
            tscBin,
            ["-p", "tsconfig.json"],
            path.join(tmpRoot, "packages", "qntgen"),
          );
          if (rebuild.status !== 0) {
            throw new Error(`Failed to restore qntgen dist:\n${rebuild.stdout}\n${rebuild.stderr}`);
          }
          distDirty = false;
        }
        results[index] = await runMutant(tmpRoot, mutant);
        if (mutant.pkg === "qntgen") {
          distDirty = true;
        }
      }
    }),
  );

  let killed = 0;
  const survived = [];
  for (const { mutant, killed: wasKilled } of results) {
    if (wasKilled) {
      console.log(`KILLED:   ${mutant.id}`);
      killed += 1;
    } else {
      console.log(`SURVIVED: ${mutant.id} (${mutant.file})`);
      survived.push(mutant.id);
    }
  }

  console.log(`\nSource mutation score: ${killed}/${mutants.length} killed`);
  if (survived.length > 0) {
    console.error(`Surviving mutants: ${survived.join(", ")}`);
    process.exitCode = 1;
  }
} finally {
  for (const tmpRoot of workerRoots) {
    rmSync(tmpRoot, { recursive: true, force: true });
  }
}
