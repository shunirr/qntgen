#!/usr/bin/env node
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const packageRoot = process.cwd();
const testRoot = path.join(packageRoot, "test");

function parseRunnerArgs(args) {
  const separator = args.indexOf("--");
  const runnerArgs = separator < 0 ? args : args.slice(0, separator);
  const dartArgs = separator < 0 ? [] : args.slice(separator + 1);
  let concurrency = Number.parseInt(
    process.env.QNTGEN_DART_TEST_CONCURRENCY ?? "4",
    10,
  );
  const files = [];

  for (let index = 0; index < runnerArgs.length; index += 1) {
    const arg = runnerArgs[index];
    if (arg === "--concurrency") {
      concurrency = Number.parseInt(runnerArgs[++index] ?? "", 10);
    } else if (arg.startsWith("--concurrency=")) {
      concurrency = Number.parseInt(arg.slice("--concurrency=".length), 10);
    } else if (arg === "--file") {
      files.push(runnerArgs[++index] ?? "");
    } else {
      throw new Error(`Unknown dart test runner option: ${arg}`);
    }
  }

  if (!Number.isSafeInteger(concurrency) || concurrency < 1 || concurrency > 32) {
    throw new Error(`Dart test concurrency must be between 1 and 32 (got ${concurrency}).`);
  }
  if (files.some((file) => file.trim() === "")) {
    throw new Error("--file requires a test file path.");
  }

  return { concurrency, files, dartArgs };
}

function findTestFiles(root) {
  const files = [];
  for (const entry of readdirSync(root, { withFileTypes: true })) {
    if (entry.name.startsWith(".qntgen-test-runner-")) continue;
    const fullPath = path.join(root, entry.name);
    if (entry.isDirectory()) {
      files.push(...findTestFiles(fullPath));
    } else if (entry.isFile() && entry.name.endsWith("_test.dart")) {
      files.push(fullPath);
    }
  }
  return files.sort();
}

function resolveTestFiles(fileArgs) {
  const files = fileArgs.length > 0
    ? fileArgs.map((file) => path.resolve(packageRoot, file))
    : findTestFiles(testRoot);
  const unique = [...new Set(files)];
  for (const file of unique) {
    if (!file.startsWith(`${testRoot}${path.sep}`) || !file.endsWith("_test.dart")) {
      throw new Error(`Test file must be an *_test.dart file below ${testRoot}: ${file}`);
    }
    if (!existsSync(file)) throw new Error(`Dart test file does not exist: ${file}`);
  }
  if (unique.length === 0) throw new Error(`No Dart test files found under ${testRoot}.`);
  return unique.sort();
}

function partition(files, count) {
  const groups = Array.from({ length: Math.min(files.length, count) }, () => []);
  files.forEach((file, index) => groups[index % groups.length].push(file));
  return groups;
}

function createSuiteFile(directory, suiteFiles, index) {
  const imports = suiteFiles.map((file, suiteIndex) => {
    let importPath = path.relative(directory, file).split(path.sep).join("/");
    if (!importPath.startsWith(".")) importPath = `./${importPath}`;
    return `import '${importPath}' as suite${suiteIndex};`;
  });
  const calls = suiteFiles.map((_, suiteIndex) => `  suite${suiteIndex}.main();`);
  const runnerPath = path.join(directory, `suite_${index}_test.dart`);
  writeFileSync(runnerPath, `${imports.join("\n")}\n\nvoid main() {\n${calls.join("\n")}\n}\n`);
  return runnerPath;
}

function resolveDartCommand() {
  const override = process.env.QNTGEN_DART_EXECUTABLE;
  if (override) return { command: override, prefix: [] };
  const configuredCommand = process.env.QNTGEN_DART_COMMAND;
  if (configuredCommand) {
    const configuredPrefix = JSON.parse(process.env.QNTGEN_DART_PREFIX ?? "[]");
    if (!Array.isArray(configuredPrefix) || !configuredPrefix.every((part) => typeof part === "string")) {
      throw new Error("QNTGEN_DART_PREFIX must be a JSON array of strings.");
    }
    return { command: configuredCommand, prefix: configuredPrefix };
  }

  const fvm = spawnSync("fvm", ["--version"], {
    cwd: repoRoot,
    encoding: "utf8",
  });
  return fvm.status === 0
    ? { command: "fvm", prefix: ["dart"] }
    : { command: "dart", prefix: [] };
}

function main() {
  const { concurrency, files, dartArgs } = parseRunnerArgs(process.argv.slice(2));
  const testFiles = resolveTestFiles(files);
  const groups = partition(testFiles, concurrency);
  const runnerDirectory = mkdtempSync(path.join(testRoot, ".qntgen-test-runner-"));

  try {
    const runners = groups.map((group, index) => createSuiteFile(runnerDirectory, group, index));
    const dart = resolveDartCommand();
    process.stdout.write(
      `Dart test runner: ${testFiles.length} file(s) in ${groups.length} suite process(es).\n`,
    );
    const result = spawnSync(
      dart.command,
      [...dart.prefix, "test", `--concurrency=${groups.length}`, ...runners, ...dartArgs],
      { cwd: packageRoot, env: process.env, stdio: "inherit" },
    );
    if (result.error) throw result.error;
    process.exitCode = result.status ?? 1;
  } finally {
    rmSync(runnerDirectory, { recursive: true, force: true });
  }
}

try {
  main();
} catch (error) {
  process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
  process.exitCode = 1;
}
