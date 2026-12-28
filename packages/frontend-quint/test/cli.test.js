import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync, readdirSync, writeFileSync, accessSync, constants } from "node:fs";
import path from "node:path";
import {
  examplePath,
  repoRoot,
  withTempQuintFiles,
  withTempQuint,
  fixturePath,
} from "./helpers.js";

const cliPath = path.join(repoRoot, "packages", "frontend-quint", "dist", "cli", "index.js");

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

test("quint-codegen --version prints the package version", () => {
  const result = runCli(["--version"]);
  assert.equal(result.status, 0);
  assert.equal(result.stdout.trim(), "0.1.0");
  assert.equal(result.stderr, "");
});

test("quint-codegen compile writes IR atomically and matches example", () => {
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

test("quint-codegen compile supports --flag=value syntax and custom entrypoints", () => {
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

test("quint-codegen compile preserves existing output when validation fails", () => {
  const temp = withTempQuint(
    `module broken {
  var x: int
  action init = x' = 0
  action go = x' = x / 2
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

test("quint-codegen check succeeds for valid fixture and fails for invalid input", () => {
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

test("quint-codegen enforces CLI usage errors", () => {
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
