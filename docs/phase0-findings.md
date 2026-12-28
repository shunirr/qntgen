# Phase 0 Findings: Official Quint CLI & Toolchain Contract

- Date: 2026-12-28
- Pinned Quint CLI: `@informalsystems/quint@0.35.1` (Apache-2.0)
- Verified Node.js: `v24.16.0`, `pnpm`: `9.15.1`
- Verified Dart SDK: `3.9.2` (`fvm dart`)

## 1. Quint `compile --target=json` Observations (`0.35.1`)

Reproduction commands (fixtures saved in `tests/fixtures/phase0/`):

```sh
pnpm exec quint compile --target=json --main=counter --out=tests/fixtures/phase0/counter.compile.json tests/fixtures/phase0/counter.qnt
pnpm exec quint compile --target=json --main=param_test --out=tests/fixtures/phase0/param_test.compile.json tests/fixtures/phase0/param_test.qnt
pnpm exec quint compile --target=json --main=constructs --out=tests/fixtures/phase0/constructs.compile.json tests/fixtures/phase0/constructs.qnt
```

Key observations:
1. **Integer literals in JSON IR are unquoted JSON numbers**, including numbers exceeding IEEE-754 `Number.MAX_SAFE_INTEGER` (e.g. `"value": 100000000000000000000` in `param_test.compile.json`). The TypeScript frontend MUST use a lossless JSON parser (`json-bigint` with `storeAsString: true` or equivalent) before inspecting integer nodes.
2. **Resolved Lookup Table**: The compiled output includes `modules`, `table`, `types`, `effects`, `errors`, `warnings`, `main`. Every `name` and `app` node carries an `id` whose target declaration is resolved via `table[String(id)]`, avoiding ad-hoc name resolution.
3. **Synthesized Entrypoints**: `quint compile` synthesizes `q::init` and `q::step` declarations referencing the module's `init` and `step` actions.
4. **Parameters & Let Bindings**:
   - Action/pure-def parameters are compiled as `kind: "lambda"` with `params: [{ id, name, typeAnnotation }]`, where parameter names receive a unique numeric suffix (e.g. `delta_28`).
   - Local bindings use `val name = expr` in Quint source (`let` syntax in surface Quint is rejected with `QNT000`) and compile to `{ kind: "let", opdef: { kind: "def", qualifier: "val" | "nondet", ... }, expr }`.
5. **Sum Types (Variants) & Records**:
   - `type Pair = { a: int, b: bool }` compiles to `typedef` with `type.kind === "rec"` and `fields.kind === "row"`. Record construction uses `opcode: "Rec"` with alternating key/value args; field access uses `opcode: "field"` with `[recordExpr, { kind: "str", value: fieldName }]`.
   - `type Status = Idle | Pending(int) | Failed(str)` compiles to `typedef` with `type.kind === "sum"` plus synthesized constructor defs (`Idle` as `val` calling `variant("Idle", Tup())`, `Pending` as `def` lambda calling `variant("Pending", param)`).
6. **Guards and Updates**:
   - `all { ... }` compiles to `opcode: "actionAll"`.
   - `any { ... }` compiles to `opcode: "actionAny"`.
   - `x' = expr` compiles to `opcode: "assign"` with `[nameNode(x), expr]`.

## 2. Quint `run --mbt --out-itf` Observations (`0.35.1`)

Reproduction commands:

```sh
pnpm exec quint run tests/fixtures/phase0/counter.qnt --main=counter --mbt --seed=0x42 --max-steps=10 --n-traces=1 --max-samples=100 --out-itf=tests/fixtures/phase0/counter_{seq}.itf.json
pnpm exec quint run tests/fixtures/phase0/param_test.qnt --main=param_test --mbt --seed=0x42 --max-steps=10 --n-traces=1 --max-samples=100 --out-itf=tests/fixtures/phase0/param_{seq}.itf.json
pnpm exec quint run tests/fixtures/phase0/constructs.qnt --main=constructs --mbt --seed=0x42 --max-steps=5 --n-traces=1 --max-samples=10 --out-itf=tests/fixtures/phase0/constructs_{seq}.itf.json
```

Key observations:
1. **Default `--max-samples` with `--seed`**: When `--seed` is supplied without `--max-samples`, Quint defaults `--max-samples` to `1`. Always pass `--max-samples` explicitly when requesting `--n-traces > 1`.
2. **Duplicate metadata names in `vars`**: In Quint `0.35.1` (default Rust backend), ITF `vars` contains duplicates of `mbt::actionTaken` and `mbt::nondetPicks` (e.g. `["count","mbt::actionTaken","mbt::nondetPicks","mbt::actionTaken","mbt::nondetPicks"]`). The MBT runtime must filter `mbt::*` keys when extracting state variable names and deduplicate `vars`.
3. **ITF Value Encodings**:
   - `int`: `{"#bigint": "<decimal>"}` (including negative numbers like `{"#bigint": "-5"}`).
   - `bool`: JSON `true` / `false`.
   - `str`: JSON string.
   - `record`: JSON object `{ field: ItfValue, ... }`.
   - `tuple`: `{"#tup": [ ... ]}` (unit is `{"#tup": []}`).
   - `variant`: `{"tag": "<TagName>", "value": <ItfValue>}` (nullary constructors use `{"#tup": []}` for `value`).
4. **MBT Step Metadata**:
   - `states[0]` has `"mbt::actionTaken": "init"`.
   - Subsequent states `states[i]` (`i >= 1`) record `"mbt::actionTaken": "<actionName>"` for the transition `states[i-1] -> states[i]`.
   - `"mbt::nondetPicks"` maps each `nondet` binding name in the module's `step` to `{"tag": "Some", "value": ...}` if executed on that step, or `{"tag": "None", "value": {"#tup": []}}` if not executed (e.g., `init` or an unchosen `any` branch).
   - Note: If a `nondet` binding sits *outside* `any { ... }`, it still gets `Some(...)` even when an action that ignores it is chosen (observed in `param_0.itf.json` where `reset` still has `d: Some(1)`). Putting `nondet` *inside* each `any` branch yields `Some(...)` only for the chosen action's parameter(s), and `None` for other branches.

## 3. Package Name & Dependency Verification

- npm:
  - `quint-codegen`: available (404 on npm registry)
  - `@informalsystems/quint@0.35.1`: Apache-2.0
  - `ajv@8.21.0`: MIT
  - `json-bigint@1.0.0`: MIT
  - `@quint-machine/core@0.2.0`: MIT (reference only; we build a clean, stricter IR tailored to deterministic codegen)
  - `quint-mbt-kit@0.2.1`: Apache-2.0 (optional orchestration candidate for post-v0.1)
- pub.dev:
  - `quint_codegen`: available (404 on pub.dev)
  - `quint_mbt`: available (404 on pub.dev)
  - `code_builder` (`^4.11.0`, resolves `4.11.1`), `dart_style` (`^3.1.0`, resolves `3.1.5`), `test` (`^1.25.0` / `^1.31.0`, resolves `1.31.0`), `args` (`^2.7.0`), `path` (`^1.9.1`), `pub_semver` (`^2.2.0`): compatible with pinned Dart `3.9.2` (newer releases such as `test 1.34.0` or `dart_style 3.1.14` require Dart `>=3.10.0`).
