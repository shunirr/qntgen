import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync, readdirSync, writeFileSync, accessSync, constants, existsSync } from "node:fs";
import path from "node:path";
import {
  examplePath,
  repoRoot,
  withTempQuintFiles,
  withTempQuint,
  fixturePath,
} from "./helpers.js";

const cliPath = path.join(repoRoot, "packages", "qntgen", "dist", "cli", "index.js");

function runCli(args, options = {}) {
  return spawnSync(process.execPath, [cliPath, ...args], {
    encoding: "utf8",
    cwd: options.cwd ?? repoRoot,
  });
}

test("CLI binary has a node shebang and is executable", () => {
  const source = readFileSync(cliPath, "utf8");
  assert.ok(source.startsWith("#!/usr/bin/env node\n"));
  accessSync(cliPath, constants.X_OK);
});

test("qntgen --version prints the package version", () => {
  const result = runCli(["--version"]);
  assert.equal(result.status, 0);
  assert.equal(result.stdout.trim(), "0.2.2");
  assert.equal(result.stderr, "");
});

test("qntgen compile writes IR atomically and matches example", () => {
  const temp = withTempQuintFiles({});
  try {
    const outPath = path.join(temp.dir, "counter.ir.json");
    const result = runCli([
      "compile",
      "tests/fixtures/phase0/counter.qnt",
      "--main",
      "counter",
      "--out",
      outPath,
    ]);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stderr, "");
    const actual = JSON.parse(readFileSync(outPath, "utf8"));
    const expected = JSON.parse(readFileSync(examplePath("counter.ir.json"), "utf8"));
    assert.deepEqual(actual, expected);
    assert.deepEqual(readdirSync(temp.dir), ["counter.ir.json"]);
  } finally {
    temp.cleanup();
  }
});

test("qntgen compile supports --flag=value syntax and custom entrypoints", () => {
  const temp = withTempQuintFiles({});
  try {
    const outPath = path.join(temp.dir, "counter.ir.json");
    const result = runCli([
      "compile",
      "tests/fixtures/phase0/counter.qnt",
      "--main=counter",
      "--init=init",
      "--step=step",
      `--out=${outPath}`,
    ]);
    assert.equal(result.status, 0, result.stderr);
  } finally {
    temp.cleanup();
  }
});

test("qntgen compile preserves existing output when validation fails", () => {
  const temp = withTempQuint(
    `module broken {
  var x: int
  action init = x' = 0
  action go = all { Set(1).forall(y => y > 0), x' = x + 1 }
  action step = go
}
`,
    "broken",
  );
  try {
    const outPath = path.join(temp.dir, "out.ir.json");
    writeFileSync(outPath, "SENTINEL\n", "utf8");
    const result = runCli([
      "compile",
      temp.inputPath,
      "--main",
      "broken",
      "--out",
      outPath,
    ]);
    assert.equal(result.status, 1);
    assert.match(result.stderr, /error\[E_UNSUPPORTED_OPCODE\]/);
    assert.equal(readFileSync(outPath, "utf8"), "SENTINEL\n");
    assert.deepEqual(readdirSync(temp.dir).sort(), ["broken.qnt", "out.ir.json"]);
  } finally {
    temp.cleanup();
  }
});

test("qntgen generate emits Swift source and an optional host-app XCTest", () => {
  const temp = withTempQuintFiles({});
  try {
    const sourceDirectory = path.join(temp.dir, "Sources", "MyApp", "Generated");
    const testDirectory = path.join(temp.dir, "Tests", "MyAppTests", "Generated");
    const result = runCli([
      "generate",
      "examples/counter/specs/counter.qnt",
      "--main",
      "counter",
      "--target",
      "swift",
      "--out",
      sourceDirectory,
      "--test-out",
      testDirectory,
      "--swift-module",
      "MyApp",
    ]);
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stderr, "");
    assert.equal(existsSync(path.join(temp.dir, "Package.swift")), false);
    assert.match(
      readFileSync(path.join(sourceDirectory, "counter.swift"), "utf8"),
      /public struct CounterMachine/,
    );
    assert.match(
      readFileSync(path.join(testDirectory, "counter_mbt_tests.swift"), "utf8"),
      /@testable import MyApp/,
    );
  } finally {
    temp.cleanup();
  }
});

test("qntgen generate supports --allow-uncovered for Swift MBT tests", () => {
  const temp = withTempQuintFiles({});
  try {
    const sourceDirectory = path.join(temp.dir, "Sources");
    const testDirectory = path.join(temp.dir, "Tests");
    const result = runCli([
      "generate",
      "examples/counter/specs/counter.qnt",
      "--main",
      "counter",
      "--target",
      "swift",
      "--out",
      sourceDirectory,
      "--test-out",
      testDirectory,
      "--swift-module",
      "CoverageHost",
      "--allow-uncovered",
    ]);
    assert.equal(result.status, 0, result.stderr);
    const testSource = readFileSync(path.join(testDirectory, "counter_mbt_tests.swift"), "utf8");
    assert.match(testSource, /let allowUncovered = true \|\| ProcessInfo\.processInfo\.environment\["QUINT_MBT_ALLOW_UNCOVERED"\] == "true"/);
    assert.match(testSource, /if !allowUncovered \{/);
  } finally {
    temp.cleanup();
  }
});

test("qntgen generate validates --allow-uncovered usage", () => {
  const onCheck = runCli(["check", "examples/counter/specs/counter.qnt", "--allow-uncovered"]);
  assert.equal(onCheck.status, 1);
  assert.match(onCheck.stderr, /--allow-uncovered can only be used with generate/);

  const withEquals = runCli([
    "generate",
    "examples/counter/specs/counter.qnt",
    "--target",
    "swift",
    "--out",
    "/tmp/unused",
    "--allow-uncovered=true",
  ]);
  assert.equal(withEquals.status, 1);
  assert.match(withEquals.stderr, /--allow-uncovered does not take a value/);

  const withoutTestOut = runCli([
    "generate",
    "examples/counter/specs/counter.qnt",
    "--target",
    "swift",
    "--out",
    "/tmp/unused",
    "--allow-uncovered",
  ]);
  assert.equal(withoutTestOut.status, 1);
  assert.match(withoutTestOut.stderr, /--allow-uncovered requires --test-out/);
});

test("qntgen generate requires an implemented target", () => {
  const noTarget = runCli(["generate", "examples/counter/specs/counter.qnt", "--out", "/tmp/no-target"]);
  assert.equal(noTarget.status, 1);
  assert.match(noTarget.stderr, /generate currently requires --target swift/);

  const unknownTarget = runCli([
    "generate",
    "examples/counter/specs/counter.qnt",
    "--target",
    "kotlin",
    "--out",
    "/tmp/unknown-target",
  ]);
  assert.equal(unknownTarget.status, 1);
  assert.match(unknownTarget.stderr, /generate currently requires --target swift/);

  const testOutputWithoutModule = runCli([
    "generate",
    "examples/counter/specs/counter.qnt",
    "--target",
    "swift",
    "--out",
    "/tmp/no-module-sources",
    "--test-out",
    "/tmp/no-module-tests",
  ]);
  assert.equal(testOutputWithoutModule.status, 1);
  assert.match(testOutputWithoutModule.stderr, /--test-out requires --swift-module/);
});

test("qntgen Swift target emits byte-exact equality for Unicode strings and containers", () => {
  const temp = withTempQuintFiles({});
  try {
    const sourceDirectory = path.join(temp.dir, "Sources");
    const testDirectory = path.join(temp.dir, "Tests");
    const result = runCli([
      "generate",
      "tests/fixtures/swift/unicode_strings.qnt",
      "--main",
      "swift_unicode_strings",
      "--target",
      "swift",
      "--out",
      sourceDirectory,
      "--test-out",
      testDirectory,
      "--swift-module",
      "UnicodeHost",
    ]);
    assert.equal(result.status, 0, result.stderr);
    const source = readFileSync(path.join(sourceDirectory, "swift_unicode_strings.swift"), "utf8");
    assert.match(source, /left\.utf8\.elementsEqual\(right\.utf8\)/);
    assert.match(source, /qntgenStringEquals\(state\.plain, "é"\)/);
    assert.match(source, /recordEqual: \(state\.label == SwiftUnicodeStringsModel\.Label\(text: "é"\)\)/);
    assert.match(source, /variantEqual: \(state\.caption == \.plain\("é"\)\)/);
    assert.match(source, /public struct Label: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /public enum Caption: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /public struct SwiftUnicodeStringsState: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /public enum SwiftUnicodeStringsEvent: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /public enum SwiftUnicodeStringsTransition: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /public struct SwiftUnicodeStringsMachine: Swift.Hashable, Swift.Sendable/);
    assert.match(source, /hasher\.combine\(Swift\.Array\(self\.text\.utf8\)\)/);
    assert.match(source, /hasher\.combine\(Swift\.Array\(self\.plain\.utf8\)\)/);
    assert.match(source, /hasher\.combine\(Swift\.Array\(_qntgenHash0\.utf8\)\)/);
    assert.match(source, /public static func == \(lhs: Label, rhs: Label\)/);
    assert.match(source, /public static func == \(lhs: Caption, rhs: Caption\)/);
    assert.match(source, /public enum SwiftUnicodeStringsModel/);
    assert.match(source, /public static func == \(lhs: SwiftUnicodeStringsModel\.SwiftUnicodeStringsState, rhs: SwiftUnicodeStringsModel\.SwiftUnicodeStringsState\)/);
    assert.match(source, /public static func == \(lhs: SwiftUnicodeStringsEvent, rhs: SwiftUnicodeStringsEvent\)/);
    assert.match(readFileSync(path.join(testDirectory, "swift_unicode_strings_mbt_tests.swift"), "utf8"), /@testable import UnicodeHost/);
    const testSource = readFileSync(path.join(testDirectory, "swift_unicode_strings_mbt_tests.swift"), "utf8");
    assert.match(testSource, /let allowUncovered = false \|\| ProcessInfo\.processInfo\.environment\["QUINT_MBT_ALLOW_UNCOVERED"\] == "true"/);
    assert.match(testSource, /if !allowUncovered \{/);
  } finally {
    temp.cleanup();
  }
});

test("qntgen Swift hashing handles fields and types that shadow hasher", () => {
  const temp = withTempQuintFiles({});
  try {
    const sourceDirectory = path.join(temp.dir, "Sources");
    const testDirectory = path.join(temp.dir, "Tests");
    const result = runCli([
      "generate",
      "tests/fixtures/swift/hasher_field.qnt",
      "--main",
      "swift_hasher_field",
      "--target",
      "swift",
      "--out",
      sourceDirectory,
      "--test-out",
      testDirectory,
      "--swift-module",
      "HasherHost",
    ]);
    assert.equal(result.status, 0, result.stderr);
    const source = readFileSync(path.join(sourceDirectory, "swift_hasher_field.swift"), "utf8");
    assert.match(source, /public struct Hasher: Swift\.Hashable, Swift\.Sendable/);
    assert.match(source, /public struct Hashable: Swift\.Hashable, Swift\.Sendable/);
    assert.match(source, /public struct Sendable: Swift\.Hashable, Swift\.Sendable/);
    assert.match(source, /public struct Array: Swift\.Hashable, Swift\.Sendable/);
    assert.match(source, /public func hash\(into hasher: inout Swift\.Hasher\)/);
    assert.doesNotMatch(source, /inout Hasher/);
    assert.match(source, /hasher\.combine\(Swift\.Array\(self\.hasher\.utf8\)\)/);
    assert.doesNotMatch(source, /hasher\.combine\(Array\(/);
    assert.match(source, /hasher\.combine\(self\.box\)/);
    assert.match(source, /hasher\.combine\(self\.typed\)/);
  } finally {
    temp.cleanup();
  }
});

test("qntgen check succeeds for valid fixture and fails for invalid input", () => {
  const ok = runCli(["check", fixturePath("counter.qnt"), "--main", "counter"]);
  assert.equal(ok.status, 0, ok.stderr);
  assert.equal(ok.stdout, "");

  const temp = withTempQuint(
    `module bad {
  var xs: List[int]
  action init = xs' = List()
  action step = xs' = xs
}
`,
    "bad",
  );
  try {
    const bad = runCli(["check", temp.inputPath, "--main", "bad"]);
    assert.equal(bad.status, 1);
    assert.match(bad.stderr, /error\[E_UNSUPPORTED_TYPE\]/);
  } finally {
    temp.cleanup();
  }
});

test("qntgen enforces CLI usage errors", () => {
  for (const args of [["compile", "missing.qnt", "--out", "--main"], ["check", "missing.qnt", "--out", "x"]]) {
    assert.match(runCli(args).stderr, /E_CLI_USAGE/);
  }
  const missingOut = runCli(["compile", "tests/fixtures/phase0/counter.qnt"]);
  assert.equal(missingOut.status, 1);
  assert.match(missingOut.stderr, /E_CLI_USAGE/);
  const missingInput = runCli(["compile", "--out", "x.json"]);
  assert.equal(missingInput.status, 1);
  assert.match(missingInput.stderr, /E_CLI_USAGE/);
  const unknown = runCli(["frobnicate"]);
  assert.equal(unknown.status, 1);
  assert.match(unknown.stderr, /E_CLI_USAGE/);
});
