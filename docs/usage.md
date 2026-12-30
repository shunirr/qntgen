# Usage

This guide walks through the full qntgen workflow with real,
implemented commands. All examples use the `examples/counter` specification
(`examples/counter/specs/counter.qnt`); `bash scripts/e2e.sh` runs the same flow
end to end for every example in one command.

## Prerequisites

Install exactly the pinned toolchain:

| Tool | Version |
| --- | --- |
| Node.js | `24.16.0` |
| pnpm | `9.15.1` |
| `@informalsystems/quint` | `0.35.1` (installed by `pnpm install`; run via `pnpm exec quint`) |
| Java | `21` (required for Apalache checks in the full E2E suite) |
| Dart SDK | `3.11.5` via `fvm dart` (Flutter `3.41.9`) |
| Swift | `6.4` or newer (required for the Swift target and full E2E suite) |

```sh
pnpm install --frozen-lockfile
pnpm --filter @shunirr/qntgen build   # produces packages/qntgen/dist/
```

The registries currently serve npm `@shunirr/qntgen@0.2.2` and pub.dev
`qntgen_dart@0.2.2` / `qntgen_mbt@0.2.2`:

```sh
npm install -g @shunirr/qntgen
# then use the installed `qntgen` executable, or `npx @shunirr/qntgen`

dart pub add --dev qntgen_dart
dart pub add --dev qntgen_mbt
```

The npm `0.2.2` release includes the Swift target and build plugin, including
the Swift plugin workflow below, the Xcode plugin and generated-code fixes, and
the SwiftPM plugin entry-point fix. The pub.dev Dart packages are
version-aligned at `0.2.2` with no API changes from `0.2.1`.

The repository-local workflow below invokes workspace sources directly
(`node packages/qntgen/dist/cli/index.js` and
`fvm dart run qntgen_dart:generate`); the same commands work with the
installed `qntgen` binary and the pub.dev packages.

## Step 0 — Sanity-check the spec with Quint itself

Before codegen, make sure the specification type-checks and its invariants
hold under simulation with the official CLI:

```sh
pnpm exec quint run examples/counter/specs/counter.qnt --main counter --max-steps=30
```

Invariants and temporal properties are verified **here**, with Quint — they are
not compiled into the generated implementation. `quint run` checks sampled
executions; the full E2E suite also uses Apalache to check bounded executions
through 10 steps. `quint verify` writes its working artifacts to
`_apalache-out/` in the current directory; add `_apalache-out/` to your
project's `.gitignore` (this repository's root `.gitignore` already ignores it).

## Step 1 — Check types and the supported subset

```sh
node packages/qntgen/dist/cli/index.js check \
  examples/counter/specs/counter.qnt --main counter
```

`check` runs the official Quint compiler, then applies the subset and semantic
validation, and writes nothing. Exit code `0` means the spec is fully within
the v0.1.0 subset (see [`supported-subset.md`](supported-subset.md)). Useful
flags:

- `--main <module>` — main module name.
- `--init <name>` / `--step <name>` — entrypoint actions (defaults: `init`,
  `step`).

## Step 2 — Lower to Portable Model IR

```sh
node packages/qntgen/dist/cli/index.js compile \
  examples/counter/specs/counter.qnt --main counter --out build/counter.ir.json
```

`compile` accepts the same `--main`/`--init`/`--step` flags plus the required
`--out <out.ir.json>`. The output is a JSON document validated against
[`ir/schema.json`](../ir/schema.json) with a provenance header:

```json
{
  "irVersion": "0.2",
  "module": "counter",
  "source": {
    "quintVersion": "0.35.1",
    "generatorVersion": "0.2.2",
    "fingerprint": "<64 lowercase hex chars: SHA-256 of the versioned inputs and source bytes>",
    "mainFile": "examples/counter/specs/counter.qnt"
  },
  "state": [ ... ],
  "initial": [ ... ],
  "actions": [ ... ]
}
```

A complete, real IR document for a counter specification is committed at
[`ir/examples/counter.ir.json`](../ir/examples/counter.ir.json).

Compilation is deterministic: the same spec bytes, settings, and toolchain
versions always produce a byte-identical IR file (no timestamps, LF newlines,
project-relative paths). Re-running `compile` and diffing against a committed
IR is a reliable change-detection mechanism.

## Step 3 — Generate Dart production code and the MBT harness

```sh
cd packages/qntgen_dart
fvm dart run qntgen_dart:generate \
  --ir ../../build/counter.ir.json \
  --out ../../build/generated \
  --test-out ../../build/generated_test
```

Options:

| Flag | Meaning |
| --- | --- |
| `--ir <path>` | Portable Model IR JSON input (required). |
| `--out <dir>` | Output directory for production Dart code (required). |
| `--test-out <dir>` | Output directory for the MBT harness + generated test. Omit to generate production code only. |
| `--package-name <name>` | Dart package name used for `package:` imports in the harness. Prefer this when `--out` points inside a package's `lib/`. |
| `--allow-uncovered` | Let the generated MBT test pass without full action coverage (default: coverage required). |

Generated files (module name in snake_case):

| File | Purpose |
| --- | --- |
| `<module>.g.dart` | Production code: immutable `<Module>State`, sealed `<Module>Event` (one typed class per action), sealed `<Module>Transition` (`Applied`/`Rejected`), pure `<Module>Machine` with `initial()` and `reduce(state, event)`, structural equality throughout. |
| `<module>.mbt.g.dart` | Generated `<Module>ReplayDriver` adapting the machine to the `qntgen_mbt` runtime. |
| `<module>_mbt_test.dart` | `package:test` entrypoint that reads `QUINT_MBT_TRACE_DIR_<MODULE>` (for example, `QUINT_MBT_TRACE_DIR_COUNTER`) or falls back to `QUINT_MBT_TRACE_DIR`. |

Generated code carries a `// GENERATED CODE - DO NOT MODIFY BY HAND.` header
with the generator version and IR fingerprint — regenerate instead of editing.
The generator validates the IR strictly before writing anything and writes all
files atomically. On validation problems it exits with code `2` and prints a
JSON diagnostic (`{"error": "ir_validation", ...}` or
`{"error": "identifier_collision", ...}`) on stderr; usage errors exit `64`.

Your application consumes only `<module>.g.dart`: it depends on nothing but
the Dart SDK (`BigInt` arithmetic included).

## Step 4 — Generate expected behavior with the official Quint oracle

Expected behavior comes **only** from the official Quint CLI — never from the
IR or the generated code:

```sh
mkdir -p build/traces
pnpm exec quint run examples/counter/specs/counter.qnt --main counter --mbt \
  --seed=0x42 --max-steps=30 --n-traces=10 --max-samples=10 \
  --out-itf=build/traces/counter_{seq}.itf.json
```

Notes:

- `--seed` fixes the simulation for reproducibility; record the seed with your
  fixtures. `{seq}` is expanded by Quint into per-trace file names.
- **Always pass `--max-samples` explicitly when using `--seed` with
  `--n-traces > 1`**: Quint `0.35.1` silently defaults `--max-samples` to `1`
  when a seed is given without it.
- The traces are ITF JSON files carrying `mbt::actionTaken` and
  `mbt::nondetPicks` metadata; the runtime handles Quint `0.35.1`'s duplicated
  `mbt::*` entries in `vars` transparently.

## Step 5 — Replay traces against the generated implementation

The generated test lives in the `--test-out` directory and reads its
module-specific trace directory from the environment. `QUINT_MBT_TRACE_DIR`
remains the fallback for a single generated test:

```sh
QUINT_MBT_TRACE_DIR=build/traces fvm dart test build/generated_test
```

For `fvm dart test` to resolve imports, the harness directory must sit inside
a Dart package whose `pubspec.yaml` depends on `test` and on `qntgen_mbt`
(`qntgen_mbt: ^0.2.2` from pub.dev, or a path dependency during local
development) and that can import the generated production code — pass
`--package-name` in step 3 when `--out` is inside that package's `lib/`.
`examples/counter` and `scripts/e2e.sh` show a complete, working wiring.

What the replay enforces per trace: independent re-initialization and
comparison against `states[0]`; every recorded step is decoded by declared
type, dispatched by `mbt::actionTaken`, parameterized from
`mbt::nondetPicks`, and replayed against the **actual** previous state; the
implementation's own snapshot is compared with the trace's next state for
**every** state field. Expected trace values are never passed into the
reducer or event decoder. All expected actions must be exercised at least
once and the campaign must replay at least one step, unless you explicitly
relax coverage with `--allow-uncovered` (generation time) or
`QUINT_MBT_ALLOW_UNCOVERED=true` (run time).

On mismatch the test fails with a full-context report:

```text
Conformance mismatch
  model: counter
  trace: counter_008.itf.json
  step: 7
  action: increment
  inputs: {}
  field: count
  expected: 8
  actual: 7
  seed: 0x42
```

## Using the programmatic APIs

The CLI is a thin wrapper over the public APIs, so tools can embed the same
pipeline:

- TypeScript: `compileQuintFile` / `checkQuintFile` (frontends),
  `validateIr`, `computeFingerprint`, `parseJsonLossless` — see
  `packages/qntgen/src/index.ts`.
- Dart: `IrLoader` + `QuintDartGenerator` (generation) and `MbtRunner` /
  `expectMbtConformanceInDirectory` (replay) — see
  `packages/qntgen_dart/lib/qntgen_dart.dart` and
  [`packages/qntgen_mbt/README.md`](../packages/qntgen_mbt/README.md). The same
  `ReplayDriver` interface also lets you MBT-test **hand-written** Dart state
  machines against Quint traces.

## Troubleshooting

Frontend diagnostics are printed as `error[CODE]: message` with `file`,
`module`, `definition`, `nodeId`, and `path` context when known:

| Diagnostic | Cause and fix |
| --- | --- |
| `E_QUINT_NOT_FOUND` | No `quint` binary found. Run `pnpm install` (the workspace-local `node_modules/.bin/quint` is preferred) or pass `quintBinary` in the API. |
| `E_INPUT_NOT_FOUND` / `E_INPUT_OUTSIDE_PROJECT` | Input path missing, or outside the project root (the repository root defines project-relative paths for provenance). |
| `E_QUINT_COMPILE_FAILED` / `E_UNSUPPORTED_IMPORT` | Quint itself rejected the spec (message includes Quint's explanation and position), or the spec uses `import` — single-file specs only in v0.1.0. |
| `E_UNSUPPORTED_TYPE` / `E_UNSUPPORTED_CONSTRUCT` / `E_UNSUPPORTED_OPCODE` | The spec is outside the supported subset — see [`supported-subset.md`](supported-subset.md#not-supported--deferred). |
| `E_NESTED_ANY`, `E_ANONYMOUS_STEP_ACTION`, `E_AMBIGUOUS_NONDET` | Dispatch/`nondet` structure problems: flatten `any`, name every branch action, and bind `nondet` with a literal finite `oneOf(Set(...))` inside each branch that uses it. |
| `E_CONDITIONAL_UPDATE`, `E_RECURSIVE_DEF`, `E_NONDET_INIT`, `E_STATE_REF_IN_INIT` | Action/init structure violations: conditional branches must update the same fields, pure defs and action composition must be acyclic, init must be deterministic. |
| `E_INCOMPLETE_MATCH`, `E_UNKNOWN_TAG`, `E_DUPLICATE_TAG`, `E_INVALID_MATCH_BINDING` | Variant matching problems: cover every tag (or add a trailing `_` wildcard), avoid duplicate tags, and use payload bindings only on concrete tags. |
| `E_MISSING_UPDATE` / `E_DUPLICATE_UPDATE` / `E_MISSING_INITIAL` | Every action and `init` must assign every state variable exactly once; keep fields unchanged explicitly with `x' = x`. |
| `E_SCHEMA_INVALID` / `E_INVALID_IR_VERSION` | An IR document does not match the 0.2 contract; regenerate it with `qntgen compile` instead of hand-editing. |
| `{"error": "ir_validation"}` (Dart, exit 2) | The Dart generator re-validated the IR and found a violation; inspect `code`, `path`, and `message` in the JSON. |
| `{"error": "identifier_collision"}` (Dart, exit 2) | Two distinct Quint names map to the same Dart identifier; rename one of them in the spec. |
| `QUINT_MBT_TRACE_DIR_<MODULE> or QUINT_MBT_TRACE_DIR must name a directory…` | The generated test found no trace directory; export the module-specific variable (for example, `QUINT_MBT_TRACE_DIR_COUNTER=/path/to/traces`) or the shared `QUINT_MBT_TRACE_DIR`. |
| `MbtProtocolException` / `ItfDecodeException` | The trace, metadata, or a value did not match the declared model (unknown action, missing/`None` nondet pick, unsupported ITF encoding, unknown `mbt::*` key). Regenerate both IR and traces with the pinned Quint version. |
| `MbtFailureException` | Coverage or replay failure; the formatted report names model, trace, step, action, inputs, field, expected, actual, and seed. |

Version mismatches are the most common root cause: the frontend, generator,
and traces must all come from the pinned versions (Quint `0.35.1`, IR `0.2`,
generator `0.2.2`, Dart `3.11.5`). `qntgen --version` prints the
generator version.

## Known MBT limitations

- **Finite traces are not a proof.** Matching a finite set of random traces
  shows conformance on those executions only; it does not prove the compiler
  correct or the implementation equivalent on all inputs.
- **Disabled guards are not exercised by positive traces.** Quint only records
  steps it took, so a generated implementation that wrongly *accepts* a
  disabled event can pass a positive-trace replay. Test guard-false behavior
  with dedicated negative fixtures: the machine must return `Rejected`, and a
  valid no-op must be an observable `Applied` with an unchanged state — the
  two are different outcomes.
- **Coverage is required by default.** Every expected action must be executed
  at least once and the campaign must replay at least one step, otherwise the
  generated test fails. Do not ship `--allow-uncovered` /
  `QUINT_MBT_ALLOW_UNCOVERED=true` runs as conformance evidence.
- **Zero-trace and malformed inputs fail loudly.** Empty trace directories,
  empty traces, missing fields, unknown metadata, and unsupported ITF
  encodings are errors — nothing is silently skipped.
- **`nondet` placement matters.** A `nondet` binding outside `any { ... }`
  records `Some(...)` even on steps whose action ignores it (observed on
  Quint `0.35.1`); place each binding inside the branch that consumes it so
  picks belong to the chosen action.
- **Integration concerns are out of scope.** Async ordering, UI, and external
  effects still need your regular integration tests; MBT covers the pure
  machine only.

## Swift target

Use the SwiftPM build plugin to keep Quint as the single hand-written model
source. The plugin invokes the qntgen npm CLI during the app and test target
builds; generated `.swift` files go to SwiftPM's build directory and do not
need to be committed.

Install Node.js 24, `@shunirr/qntgen@0.2.2`, and its peer dependency
`@informalsystems/quint` 0.35.1 in the app repository. The plugin does not download tools while building. It
looks for the local npm installation at `node_modules/@shunirr/qntgen` and
Quint at `node_modules/.bin/quint`.

Add `qntgen.json` at the repository root:

```json
{
  "schemaVersion": 1,
  "models": [
    {
      "input": "Specs/counter.qnt",
      "main": "counter",
      "sourceTarget": "MyApp",
      "testTarget": "MyAppTests",
      "swiftModule": "MyApp"
    }
  ]
}
```

For SwiftPM, add the qntgen plugin and BigInt dependencies, then apply the
plugin to both app and test targets:

```swift
let package = Package(
  name: "MyApp",
  dependencies: [
    .package(url: "https://github.com/shunirr/qntgen.git", from: "0.2.2"),
    .package(url: "https://github.com/attaswift/BigInt.git", exact: "6.0.1"),
  ],
  targets: [
    .target(
      name: "MyApp",
      dependencies: [.product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "qntgen")],
    ),
    .testTarget(
      name: "MyAppTests",
      dependencies: ["MyApp", .product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "qntgen")],
    ),
  ],
)
```

The Xcode project workflow uses the same package dependency and applies
`QntgenBuildPlugin` to the app and test targets from the target editor's Build
Tool Plug-ins section. `sourceTarget` and `testTarget` match the target display
names shown in Xcode and SwiftPM. The plugin works with Swift tools 6.0 or
newer. Xcode indexes generated declarations after the first build.

Each model is namespaced by its Quint module, so two models with the same
record names and helper definitions can share a host target. For example, the
counter machine is available as `CounterModel.CounterMachine`. Quint `int`
values use `BigInt` from `attaswift/BigInt` 6.0.1; add its product to both host
targets because generated MBT tests also decode integers. SwiftPM may emit a
deprecation warning from BigInt 6.0.1's own manifest for older platform
declarations; it comes from the pinned dependency, not from generated code.

Generated records, variants, `State`, `Event`, `Transition`, and `Machine`
conform to `Hashable` and `Sendable` (all are value types; `BigInt` also
conforms). A generated `State` can be stored in a `Set` for BFS model checking,
and generated values can cross Swift 6 concurrency boundaries. Generated hash
values follow the same byte-exact string equality as `==`.

The generated XCTest requires at least one `.json` trace and checks the initial
state, every transition, and action coverage. The campaign must replay at least
one transition, including when action coverage is relaxed. Trace metadata,
field names, nondeterministic picks, and ITF value encodings are validated
before a trace can pass. Generate traces with the official
Quint simulator, then run `QUINT_MBT_TRACE_DIR=build/traces swift test`. When
there are multiple model entries, set `QUINT_MBT_TRACE_DIR_<MODEL>` for a
model-specific trace directory. Models with many always-enabled transitions may
need longer simulation runs (`--max-steps`, more `--n-traces`, and an explicit
`--max-samples`) to reach deeper states and cover every action. Action coverage
can be relaxed for Swift tests with `--allow-uncovered` at `qntgen generate`
time or `QUINT_MBT_ALLOW_UNCOVERED=true` at test runtime; do not ship relaxed
runs as conformance evidence.

The CLI also supports direct source generation with `qntgen generate --target
swift` for environments that do not use SwiftPM plugins; this is an explicit
manual generation path and writes into the directories given to `--out` and
`--test-out`. `--allow-uncovered` requires `--test-out` and bakes relaxed action
coverage into the generated XCTest.

The Swift generator revalidates Portable Model IR before writing output. Name
collisions after Swift identifier conversion fail with
`error[E_SWIFT_IDENTIFIER_COLLISION]`.
