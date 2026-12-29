import test from "node:test";
import assert from "node:assert/strict";
import { generateSwiftPackage } from "../dist/index.js";
import { readExample } from "./helpers.js";

test("Swift package generation is deterministic and includes the pure model and official-trace MBT test", () => {
  const ir = readExample("counter.ir.json");
  const first = generateSwiftPackage(ir);
  const second = generateSwiftPackage(ir);

  assert.equal(first.packageName, "Counter");
  assert.deepEqual([...first.files], [...second.files]);
  assert.deepEqual([...first.files.keys()], [
    "Package.swift",
    "Sources/Counter/counter.swift",
    "Tests/CounterTests/counter_mbt_tests.swift",
  ]);
  assert.match(first.files.get("Package.swift"), /exact: "6\.0\.1"/);
  assert.match(first.files.get("Sources/Counter/counter.swift"), /public func reduce/);
  assert.match(first.files.get("Sources/Counter/counter.swift"), /BigInt/);
  assert.match(first.files.get("Tests/CounterTests/counter_mbt_tests.swift"), /OfficialQuintTraces/);
  assert.match(first.files.get("Tests/CounterTests/counter_mbt_tests.swift"), /mbt::nondetPicks/);
});
