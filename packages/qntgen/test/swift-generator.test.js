import test from "node:test";
import assert from "node:assert/strict";
import { generateSwiftFiles } from "../dist/index.js";
import { readExample } from "./helpers.js";

test("Swift file generation is deterministic and includes the pure model and official-trace MBT test", () => {
  const ir = readExample("counter.ir.json");
  const first = generateSwiftFiles(ir);
  const second = generateSwiftFiles(ir);

  assert.deepEqual(first, second);
  assert.equal(first.sourceFileName, "counter.swift");
  assert.equal(first.testFileName, "counter_mbt_tests.swift");
  assert.match(first.source, /public func reduce/);
  assert.match(first.source, /BigInt/);
  assert.match(first.source, /public struct CounterState: Swift.Hashable, Swift.Sendable/);
  assert.match(first.source, /public enum CounterEvent: Swift.Hashable, Swift.Sendable/);
  assert.match(first.source, /public enum CounterTransition: Swift.Hashable, Swift.Sendable/);
  assert.match(first.source, /public struct CounterMachine: Swift.Hashable, Swift.Sendable/);
  assert.match(first.source, /public func hash\(into hasher: inout Swift\.Hasher\)/);
  assert.match(first.test, /@testable import Counter/);
  assert.match(first.test, /OfficialQuintTraces/);
  assert.match(first.test, /mbt::nondetPicks/);
  assert.match(first.test, /let allowUncovered = false \|\| ProcessInfo\.processInfo\.environment\["QUINT_MBT_ALLOW_UNCOVERED"\] == "true"/);
});

test("Swift MBT tests import the host app module", () => {
  const generated = generateSwiftFiles(readExample("counter.ir.json"), { swiftModule: "MyApp" });
  assert.match(generated.test, /@testable import MyApp/);
});

test("Swift generation can relax action coverage at generation time", () => {
  const generated = generateSwiftFiles(readExample("counter.ir.json"), {
    swiftModule: "MyApp",
    allowUncovered: true,
  });
  assert.match(generated.test, /let allowUncovered = true \|\| ProcessInfo\.processInfo\.environment\["QUINT_MBT_ALLOW_UNCOVERED"\] == "true"/);
  assert.match(generated.test, /if !allowUncovered \{/);
});
