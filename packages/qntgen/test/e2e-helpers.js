import { spawn, spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import assert from "node:assert/strict";
import { repoRoot } from "./helpers.js";

let cachedDartRuntime;

/**
 * Resolve the pinned Dart SDK through fvm (evaluated at repoRoot so .fvmrc
 * applies even when callers run inside temporary directories), falling back
 * to a dart executable on PATH.
 */
export function resolveDartRuntime() {
  if (cachedDartRuntime) return cachedDartRuntime;
  const fvmWhich = spawnSync("fvm", ["exec", "which", "dart"], {
    cwd: repoRoot,
    encoding: "utf8",
    maxBuffer: 8 * 1024 * 1024,
  });
  if (!fvmWhich.error && fvmWhich.status === 0) {
    const resolved = fvmWhich.stdout
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean)
      .pop();
    if (resolved && existsSync(resolved)) {
      cachedDartRuntime = { command: resolved, prefix: [] };
      return cachedDartRuntime;
    }
  }
  const candidates = [
    { command: "fvm", args: ["dart", "--version"], prefix: ["dart"] },
    { command: "dart", args: ["--version"], prefix: [] },
  ];
  for (const candidate of candidates) {
    const result = spawnSync(candidate.command, candidate.args, {
      cwd: repoRoot,
      encoding: "utf8",
      maxBuffer: 8 * 1024 * 1024,
    });
    if (!result.error && result.status === 0) {
      cachedDartRuntime = { command: candidate.command, prefix: candidate.prefix };
      return cachedDartRuntime;
    }
  }
  throw new Error("Unable to locate a Dart SDK via fvm dart or dart.");
}

export function runDart(args, options = {}) {
  const runtime = resolveDartRuntime();
  return spawnSync(runtime.command, [...runtime.prefix, ...args], {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    ...options,
  });
}

export function createTempDir(prefix = "qntgen-test-") {
  return mkdtempSync(path.join(os.tmpdir(), prefix));
}

export function cleanupTempDir(dir) {
  rmSync(dir, { recursive: true, force: true });
}

export function resolveRepoQuintBinary() {
  const candidate = path.join(repoRoot, "node_modules", ".bin", "quint");
  if (existsSync(candidate)) return candidate;
  const result = spawnSync("quint", ["--version"], { encoding: "utf8" });
  assert.equal(result.status, 0, `Unable to resolve quint: ${result.stderr}`);
  return "quint";
}

export function dartPubGet(packageDir) {
  const offline = runDart(["pub", "get", "--offline"], { cwd: packageDir });
  if (offline.status === 0) return offline;
  return runDart(["pub", "get"], { cwd: packageDir });
}

const dartToolDir = path.join(repoRoot, "packages", "qntgen_dart", ".dart_tool");

function getGeneratedKernelCachePath() {
  const versionResult = runDart(["--version"], { cwd: repoRoot });
  const versionTag =
    versionResult.status === 0
      ? versionResult.stdout.trim().replace(/[^a-zA-Z0-9._-]+/g, "_")
      : "unknown";
  return path.join(dartToolDir, `qntgen-generate-snapshot-${versionTag}.dill`);
}

function walkFiles(root, extension) {
  const files = [];
  if (!existsSync(root)) return files;
  for (const entry of readdirSync(root, { withFileTypes: true })) {
    const full = path.join(root, entry.name);
    if (entry.isDirectory()) {
      files.push(...walkFiles(full, extension));
    } else if (entry.isFile() && (!extension || full.endsWith(extension))) {
      files.push(full);
    }
  }
  return files;
}

/**
 * Compile packages/qntgen_dart/bin/generate.dart once into a cached kernel
 * snapshot. Repeated dart JIT invocations of the generator dominate test time.
 */
export function getGenerateKernel() {
  const packageDir = path.join(repoRoot, "packages", "qntgen_dart");
  const packageConfig = path.join(packageDir, ".dart_tool", "package_config.json");
  if (!existsSync(packageConfig)) {
    const pubGet = dartPubGet(packageDir);
    assert.equal(
      pubGet.status,
      0,
      `dart pub get failed in qntgen_dart:\n${pubGet.stdout}\n${pubGet.stderr}`,
    );
  }
  const sources = [
    path.join(packageDir, "bin", "generate.dart"),
    path.join(packageDir, "pubspec.yaml"),
    path.join(packageDir, "pubspec.lock"),
    ...walkFiles(path.join(packageDir, "lib"), ".dart"),
  ];
  let newestSource = 0;
  for (const source of sources) {
    if (existsSync(source)) {
      newestSource = Math.max(newestSource, statSync(source).mtimeMs);
    }
  }
  const generatedKernelCache = getGeneratedKernelCachePath();
  if (
    existsSync(generatedKernelCache) &&
    statSync(generatedKernelCache).mtimeMs >= newestSource
  ) {
    return generatedKernelCache;
  }
  mkdirSync(dartToolDir, { recursive: true });
  const temporary = path.join(
    dartToolDir,
    `.generate-${process.pid}-${Date.now()}-${Math.random().toString(16).slice(2)}.dill`,
  );
  const compile = runDart(
    [
      "compile",
      "kernel",
      path.join(packageDir, "bin", "generate.dart"),
      "-o",
      temporary,
    ],
    { cwd: packageDir },
  );
  try {
    assert.equal(
      compile.status,
      0,
      `dart compile kernel failed:\n${compile.stdout}\n${compile.stderr}`,
    );
    renameSync(temporary, generatedKernelCache);
  } catch (error) {
    rmSync(temporary, { force: true });
    throw error;
  }
  return generatedKernelCache;
}

export function runDartGenerator({ irPath, outDir, testOutDir, packageName, cwd }) {
  const kernel = getGenerateKernel();
  const args = [kernel, "--ir", irPath, "--out", outDir];
  if (testOutDir) args.push("--test-out", testOutDir);
  if (packageName) args.push("--package-name", packageName);
  return runDart(args, { cwd });
}

export function writeDartPackage(packageDir, packageName) {
  mkdirSync(packageDir, { recursive: true });
  const mbtPath = path.join(repoRoot, "packages", "qntgen_mbt");
  writeFileSync(
    path.join(packageDir, "pubspec.yaml"),
    [
      `name: ${packageName}`,
      "publish_to: none",
      "version: 0.1.0",
      "",
      "environment:",
      "  sdk: ^3.9.0",
      "",
      "dev_dependencies:",
      "  qntgen_mbt:",
      `    path: ${mbtPath}`,
      "  test: ^1.34.0",
      "",
    ].join("\n"),
    "utf8",
  );
  writeFileSync(
    path.join(packageDir, "analysis_options.yaml"),
    [
      "analyzer:",
      "  errors:",
      "    dead_code: ignore",
      "    unused_local_variable: ignore",
      "    unused_element: ignore",
      "",
    ].join("\n"),
    "utf8",
  );
  const pubGet = dartPubGet(packageDir);
  assert.equal(
    pubGet.status,
    0,
    `dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}`,
  );
}

export function runQuintMbt({
  specPath,
  moduleName,
  traceDir,
  seed = "0x42",
  maxSteps = 12,
  nTraces = 5,
  maxSamples = 40,
}) {
  mkdirSync(traceDir, { recursive: true });
  const quint = resolveRepoQuintBinary();
  return spawnSync(
    quint,
    [
      "run",
      specPath,
      "--main",
      moduleName,
      "--mbt",
      `--seed=${seed}`,
      `--max-steps=${maxSteps}`,
      `--n-traces=${nTraces}`,
      `--max-samples=${maxSamples}`,
      `--out-itf=${path.join(traceDir, `${moduleName}_{seq}.itf.json`)}`,
    ],
    {
      cwd: path.dirname(specPath),
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    },
  );
}

export function assertRunSucceeded(result, label) {
  assert.equal(
    result.status,
    0,
    `${label} exited with status ${result.status}\nstdout:\n${result.stdout}\nstderr:\n${result.stderr}`,
  );
}

export function runDartAnalyze(packageDir) {
  return runDart(["analyze"], { cwd: packageDir });
}

export function runDartTest(packageDir, { testPath, traceDir, env = {} } = {}) {
  const args = ["test", `--concurrency=${process.env.QNTGEN_DART_TEST_CONCURRENCY ?? "4"}`];
  if (testPath) args.push(testPath);
  return runDart(args, {
    cwd: packageDir,
    env: {
      ...process.env,
      ...(traceDir ? { QUINT_MBT_TRACE_DIR: traceDir } : {}),
      ...env,
    },
  });
}

export function runDartTestAsync(packageDir, { testPath, testPaths, traceDir, env = {} } = {}) {
  const runtime = resolveDartRuntime();
  const runner = path.join(repoRoot, "scripts", "dart_test_runner.mjs");
  const selectedTests = testPaths ?? (testPath ? [testPath] : []);
  const args = selectedTests.flatMap((file) => ["--file", file]);
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [runner, ...args], {
      cwd: packageDir,
      env: {
        ...process.env,
        QNTGEN_DART_COMMAND: runtime.command,
        QNTGEN_DART_PREFIX: JSON.stringify(runtime.prefix),
        ...(traceDir ? { QUINT_MBT_TRACE_DIR: traceDir } : {}),
        ...env,
      },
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
    child.on("close", (status, signal) => {
      resolve({ status, signal, stdout, stderr });
    });
  });
}

