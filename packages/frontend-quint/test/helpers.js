import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import assert from "node:assert/strict";
import { CompileError, parseJsonLossless } from "../dist/index.js";

export const repoRoot = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  "../../..",
);

export function fixturePath(name) {
  return path.join(repoRoot, "tests", "fixtures", "phase0", name);
}

export function examplePath(name) {
  return path.join(repoRoot, "ir", "examples", name);
}

export function readExample(name) {
  return JSON.parse(readFileSync(examplePath(name), "utf8"));
}

export function readFixtureCompileJson(name) {
  return readFileSync(fixturePath(name), "utf8");
}

export function readFixtureCompileLossless(name) {
  return parseJsonLossless(readFixtureCompileJson(name), { file: name });
}

export function withTempQuintFiles(files) {
  const dir = mkdtempSync(path.join(os.tmpdir(), "quint-codegen-test-"));
  const paths = {};
  for (const [name, content] of Object.entries(files)) {
    const filePath = path.join(dir, name);
    writeFileSync(filePath, content, "utf8");
    paths[name] = filePath;
  }
  return {
    dir,
    paths,
    cleanup() {
      rmSync(dir, { recursive: true, force: true });
    },
  };
}

export function withTempQuint(source, moduleName = "temp") {
  const fileName = `${moduleName}.qnt`;
  const temp = withTempQuintFiles({ [fileName]: source });
  return {
    ...temp,
    inputPath: temp.paths[fileName],
    moduleName,
    cleanup() {
      temp.cleanup();
    },
  };
}

export function assertCompileError(fn, expectedCode) {
  let caught;
  try {
    fn();
  } catch (error) {
    caught = error;
  }
  assert.ok(caught, "Expected CompileError to be thrown");
  assert.ok(caught instanceof CompileError, `Expected CompileError, got ${caught}`);
  assert.ok(Array.isArray(caught.diagnostics) && caught.diagnostics.length > 0);
  for (const diagnostic of caught.diagnostics) {
    assert.equal(typeof diagnostic.code, "string");
    assert.equal(typeof diagnostic.message, "string");
    assert.ok(diagnostic.code.length > 0);
    assert.ok(diagnostic.message.length > 0);
  }
  if (expectedCode !== undefined) {
    assert.ok(
      caught.diagnostics.some((d) => d.code === expectedCode),
      `Expected diagnostic code ${expectedCode}, got ${caught.diagnostics
        .map((d) => d.code)
        .join(", ")}`,
    );
  }
  return caught;
}

export function findNodeById(root, id) {
  let found;
  const target = typeof id === "bigint" ? id.toString() : String(id);
  const visit = (value) => {
    if (found !== undefined || value === null || typeof value !== "object") return;
    if (Array.isArray(value)) {
      for (const item of value) visit(item);
      return;
    }
    if (value.id !== undefined && String(value.id) === target) {
      found = value;
      return;
    }
    for (const child of Object.values(value)) visit(child);
  };
  visit(root);
  return found;
}

export function findDeclaration(document, name) {
  for (const module of document.modules ?? []) {
    for (const decl of module.declarations ?? []) {
      if (decl.name === name) return decl;
    }
  }
  return undefined;
}
