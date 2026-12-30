# Architecture

This document describes how qntgen is structured, how data flows
between the components, why the oracle is strictly separated from the
compilation pipeline, and how deterministic provenance is maintained. The full
design rationale lives in [`DESIGN.md`](DESIGN.md); the normative IR contract
lives in [`../ir/SEMANTICS.md`](../ir/SEMANTICS.md) and
[`../ir/VERSIONING.md`](../ir/VERSIONING.md).

## Overview

Two paths start from the same Quint specification and meet only at the MBT
replay:

- the **generation path**: `.qnt` → official Quint typed JSON → Portable Model
  IR → generated Dart or Swift app-target source + MBT test, and
- the **oracle path**: `.qnt` → official Quint simulator → ITF traces.

```mermaid
flowchart TD
    Q["Quint specification (.qnt)"]

    subgraph generation["Generation path (deterministic, no AI)"]
        FC["Official Quint CLI<br/>quint compile --target=json"] --> QIR["Quint typed JSON IR"]
        QIR --> FE["TypeScript frontend<br/>subset check + semantic validation + lowering"]
        FE --> IR["Portable Model IR 0.2 (.json)"]
        IR --> B["Dart generator (qntgen_dart)<br/>strict IR revalidation + emission"]
        B --> D["Production Dart<br/><module>.g.dart"]
        B --> H["MBT harness<br/><module>.mbt.g.dart + _mbt_test.dart"]
        IR --> SW["Swift build plugin + qntgen CLI<br/>strict IR revalidation + build-output emission"]
        SW --> SD["Production Swift<br/>immutable types + reducer"]
        SW --> SH["Generated XCTest<br/>strict ITF decoder + replay"]
    end

    subgraph oracle["Oracle path (official Quint only)"]
        S["Official Quint simulator<br/>quint run --mbt"] --> T["ITF traces<br/>mbt::actionTaken / mbt::nondetPicks"]
    end

    Q --> FC
    Q --> S
    T --> M["Generic MBT runtime (qntgen_mbt)<br/>strict ITF decode + replay + report"]
    D --> M
    H --> M
    M --> R["Conformance report<br/>model / trace / step / action / inputs / field / expected / actual / seed"]
    T --> ST["Swift XCTest replay"]
    SD --> ST
    SH --> ST
    ST --> R
    D --> A["Application code"]
    SD --> A

    IR -. "future backends" .-> X["TypeScript / Kotlin …"]
```

The application embeds only the generated production model. Dart and Swift
MBT tests stay separate from application code and compare the implementation
against the official Quint oracle.

## Module boundaries

The monorepo keeps each stage independently releasable and independently
testable:

| Module | Boundary | Depends on | Depends on **never** |
| --- | --- | --- | --- |
| `ir/` | JSON Schema (Draft-07), semantics, versioning, example documents | — | Any implementation |
| `packages/qntgen` (`qntgen`) | Official-Quint adapter (child process, argument arrays, lossless JSON parse), subset + semantic validation, IR lowering, fingerprinting, CLI + TS API, Swift backend | `ajv`, `json-bigint`, the pinned Quint CLI binary | The Dart packages, the oracle path |
| `packages/qntgen_dart` | IR loading + revalidation, deterministic identifier resolution (collision detection), Dart emission, MBT harness emission, CLI | `args`, `code_builder`, `dart_style`, `path`, `pub_semver` | Node.js, Quint, the frontend package, `qntgen_mbt` |
| `packages/qntgen_mbt` | Strict ITF value/trace/metadata decoding, `ReplayDriver` contract, replay engine, coverage enforcement, mismatch reporting | `path` (only) | Code generation, Node.js, Quint, Flutter |

Key boundary rules:

- **The IR is the only contract between frontend and backends.** The Quint
  typed JSON IR is *not* a stable public ABI; every version-specific detail is
  contained inside the frontend's Quint adapter. Backends see only validated
  Portable Model IR and reject unknown `irVersion`, kinds, fields, and
  operators.
- **`qntgen_dart` never reads `.qnt` files and `qntgen_mbt` never reads the
  IR.** The only inputs of the Dart generator are IR JSON documents; the MBT
  runtime is driven entirely by the `ReplayDriver` interface plus ITF traces,
  so hand-written Dart machines can use it without any code generation.
- **Production output has explicit runtime dependencies.** `<module>.g.dart`
  uses only the Dart SDK; generated Swift imports the pinned `BigInt` package.
  Neither production target needs Node.js, Quint, Apalache, or test frameworks
  in the application.
- **Frontend validation and backend validation are independent.** The
  generator revalidates the IR against the schema and semantic rules instead
  of trusting the frontend, so a malformed or hand-edited IR fails with a
  structured `ir_validation` diagnostic rather than generating wrong code.

## Oracle separation

Expected behavior comes **exclusively** from the official Quint CLI
(`quint run --mbt --out-itf=...`). This is a hard architectural rule:

- The Portable IR interpreter rules and the generated Dart reducer are *two
  readings of the same specification*. Comparing them with each other can
  never reveal a shared misreading of Quint. Only the official Quint
  simulator — the reference implementation — can act as ground truth.
- Concretely, `qntgen_mbt` never passes an expected state into the
  implementation: `decodeEvent` and `apply` see only the recorded action name
  and the `mbt::nondetPicks` values, the implementation computes its own next
  state, and only then is that *actual* snapshot compared field-by-field with
  the trace's *expected* next state.
- The generated harness mirrors this: it wires the generated machine into the
  generic runtime but contains no business expectations. Test-side logic never
  encodes expected values derived from the lowering pipeline.
- The generated Swift XCTest independently decodes expected state and action
  inputs from the official ITF JSON, applies the generated reducer, and compares
  its resulting state with the trace after each transition.
- Traces, IR files, and generated code must be produced by the same pinned
  toolchain versions; a Quint version change invalidates recorded traces.

## Deterministic compilation and provenance

Normal code generation never calls LLMs, AI APIs, or heuristic guessing, and
unsupported input fails with structured diagnostics instead of being
approximated. Determinism is then made *observable* via provenance metadata
([`../ir/VERSIONING.md`](../ir/VERSIONING.md)):

- Every IR document records `irVersion`, `quintVersion`, `generatorVersion`,
  the project-relative `mainFile`, and a lowercase SHA-256 `fingerprint`.
- The fingerprint covers, in a fixed order of length-prefixed byte strings:
  the version strings and module/entrypoint names, then every source file in
  the resolved dependency closure — sorted by the UTF-8 bytes of its
  project-relative path — with its exact file bytes (original line endings).
  Imports must resolve to a complete closure or the frontend rejects the
  compilation, so no dependency change can escape the hash.
- Output hygiene: UTF-8, LF, deterministic declaration and property order,
  project-relative slash-separated paths, no timestamps, no absolute paths,
  no randomness. Generated files carry a `GENERATED CODE` header with the
  generator version and IR fingerprint.
- Consequences you can rely on: running `qntgen compile`, the Swift target
  generator, and `qntgen_dart:generate` twice yields byte-identical artifacts, so CI can
  regenerate and diff-check committed IR/generated files, and the fingerprint
  tells you exactly when a committed artifact is stale relative to its spec.
  Provenance supports reproduction and change detection — it is not a proof
  of transformation correctness; that is what MBT conformance and the test
  suite are for.

## Verification flow

[Local verification](verification.md) and the daily full regression share
`scripts/e2e.sh`. To reproduce individual checks or the complete suite:

```sh
pnpm --filter @shunirr/qntgen typecheck && pnpm --filter @shunirr/qntgen test   # frontend
(cd packages/qntgen_mbt && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
(cd packages/qntgen_dart && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
bash scripts/e2e.sh                                                          # Dart/Swift generation + oracle + replay + Apalache
```

The e2e script runs the complete diagram above — spec → IR → Dart/Swift →
official traces → replay — for each example, plus Apalache bounded checks
through 10 steps for the internal protocol specs and examples. It also runs
mutation negative controls that verify the MBT suite detects semantically
broken mutants. The model checks require Java 21 and are bounded checks, not
unbounded proofs.
