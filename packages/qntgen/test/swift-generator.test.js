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
  assert.match(first.test, /@testable import Counter/);
  assert.match(first.test, /OfficialQuintTraces/);
  assert.match(first.test, /mbt::nondetPicks/);
});

test("Swift MBT tests import the host app module", () => {
  const generated = generateSwiftFiles(readExample("counter.ir.json"), { swiftModule: "MyApp" });
  assert.match(generated.test, /@testable import MyApp/);
});
