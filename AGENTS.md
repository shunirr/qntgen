# AGENTS.md

Instructions for contributors and coding agents working in this repository.

## Core Principles

- **Pinned Toolchain**:
  - Node.js 24 (`24.16.0` verified), `pnpm` (`9.15.1`), `@informalsystems/quint` pinned to `0.35.1` (`pnpm exec quint`).
  - Dart SDK `3.9.2` via `fvm dart` (`3.35.7` Flutter / `3.9.2` Dart).
- **Deterministic Compilation Only**:
  - Normal code generation (`quint-codegen`, `quint_codegen`) must NEVER call LLMs, AI APIs, or use heuristic guessing.
  - Unsupported, non-executable, or ambiguous Quint constructs must fail with structured diagnostics. Never substitute `TODO`, `null`, `true`, or empty stubs.
- **Oracle Separation**:
  - Never compute MBT expected values using the Portable IR or generated Dart code.
  - Expected behavior comes strictly from official Quint CLI (`quint run --mbt --out-itf=...`).
- **Integer Precision**:
  - Quint `int` is arbitrary-precision mathematical integer.
  - Never parse Quint `compile --target=json` integers through standard JS `number` without lossless handling.

## Package Layout

- `ir/`: Language-neutral Portable Model IR (`schema.json`, `SEMANTICS.md`, `VERSIONING.md`, `examples/`).
- `packages/frontend-quint/`: TypeScript frontend (`quint-codegen` CLI + programmatic API).
- `packages/quint_codegen/`: Dart code & MBT harness generator.
- `packages/quint_mbt/`: Generic Dart MBT replay runtime (zero dependency on `quint_codegen`).
- `examples/`: Self-contained Quint + Dart conformance examples.
- `tests/`: Positive/negative fixtures, conformance tests, and mutation negative controls.

## Verification Commands

- Frontend: `pnpm --filter quint-codegen typecheck && pnpm --filter quint-codegen test`
- Dart MBT runtime: `cd packages/quint_mbt && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test`
- Dart codegen: `cd packages/quint_codegen && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test`
- Full E2E: `bash scripts/e2e.sh`
