# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project aims to follow [Semantic Versioning](https://semver.org/) for
the npm and pub.dev packages. The Portable Model IR contract is versioned
independently of the packages — see [`ir/VERSIONING.md`](ir/VERSIONING.md).

## [0.1.0] - 2026-12-28

Initial release.

### Added

- **Portable Model IR 0.1** (`ir/`) — the language-neutral public contract:
  `schema.json` (Draft-07), executable semantics in `SEMANTICS.md`, and the
  versioning / reproducible-provenance policy (SHA-256 fingerprint over the
  versioned inputs and the resolved source closure) in `VERSIONING.md`, plus
  example IR documents (`ir/examples/counter.ir.json`,
  `ir/examples/constructs.ir.json`).
- **`quint-codegen` 0.1.0** (TypeScript, `packages/frontend-quint`) —
  deterministic frontend and CLI:
  - `quint-codegen check <input.qnt>` — Quint type/subset checking without
    writing output.
  - `quint-codegen compile <input.qnt> --out <out.ir.json>` — lossless lowering
    to Portable Model IR 0.1, with `--main`, `--init` (default `init`) and
    `--step` (default `step`) entrypoint selection.
  - Invokes the official `@informalsystems/quint@0.35.1` CLI as a child process
    with an argument array; parses its JSON output losslessly so integer
    literals beyond IEEE-754 precision survive as bigints.
  - Schema + semantic validation of every emitted IR document (unique IDs,
    typed references, exhaustive initialization and updates, acyclic pure
    definition graph, unique trace keys).
  - Structured diagnostics (`error[CODE]` with file, module, definition,
    nodeId, path) for all unsupported or invalid input; unsupported constructs
    are never silently stubbed.
  - Deterministic provenance: `irVersion`, `quintVersion`,
    `generatorVersion`, `mainFile`, and a SHA-256 source fingerprint recorded
    in every IR document; LF, timestamp-free, project-relative output.
  - Programmatic API (`compileQuintFile`, `checkQuintFile`, `validateIr`,
    `computeFingerprint`, lossless JSON helpers) mirroring the CLI.
- **`quint_codegen` 0.1.0** (Dart, `packages/quint_codegen`) — deterministic
  Dart code generator (`dart run quint_codegen:generate --ir <ir.json> --out
  <dir> [--test-out <dir>] [--package-name <name>] [--allow-uncovered]`):
  - Production code per module: `<module>.g.dart` with immutable
    `<Module>State`, sealed `<Module>Event` (one typed class per action with
    structural equality), sealed `<Module>Transition` (`Applied`/`Rejected`),
    and a pure `<Module>Machine` with `initial()` and `reduce(state, event)`.
  - Guards: guard-false yields `Rejected` and skips all update evaluation;
    all update right-hand sides are evaluated against the same pre-state and
    applied atomically (a valid no-op is an observable `Applied`).
  - Arbitrary-precision integers (`BigInt`) end to end.
  - MBT harness per module (`<module>.mbt.g.dart` with a generated
    `<Module>ReplayDriver`, and `<module>_mbt_test.dart` replaying
    `QUINT_MBT_TRACE_DIR` through `package:quint_mbt`), generated only with
    `--test-out`.
  - Strict IR validation before any file is written; atomic multi-file
    output; deterministic identifier resolution with collision detection.
- **`quint_mbt` 0.1.0** (Dart, `packages/quint_mbt`) — generic, dependency-free
  MBT replay runtime:
  - Strict ITF decoding for the supported value encodings (`#bigint` decimal
    strings, bool, string, unit `{"#tup":[]}`, records, variants); unsupported
    encodings and unknown metadata fail loudly.
  - Quint `0.35.1` MBT metadata handling (`#meta`, `mbt::actionTaken`,
    `mbt::nondetPicks`), including deduplication of the `mbt::*` keys that
    Quint duplicates in `vars`.
  - `ReplayDriver`-based replay that never feeds expected state values into
    the implementation; exact state-key-set and structural comparison of every
    field in every step.
  - Conformance mismatch reports with model, trace, step, action, inputs,
    field, expected, actual, and seed; action coverage and empty-campaign
    enforcement (`expectedActions`, `requireCoverage`, `requireSteps`).
- **Examples and tests** (`examples/`, `tests/`) — positive/negative lowering
  and validation fixtures, conformance examples starting with `counter`, and
  mutation negative controls that verify the MBT suite actually detects
  semantic changes.
- **Documentation** (`docs/`, `README.md`, package READMEs) — supported subset
  reference, usage workflow with troubleshooting, architecture with oracle
  separation and provenance, release guide.
- **CI** (`.github/workflows/ci.yml`) — pinned Node 24 / pnpm 9.15.1 / Dart
  3.9.2 pipeline running frontend typecheck + tests, `quint_mbt` and
  `quint_codegen` analyze + format check + tests, and the full end-to-end
  conformance script.

### Known limitations (v0.1.0)

- Supported Quint subset only: `int`, `bool`, `str`, `unit`, named records and
  variants, pure `val`/`def` (non-recursive), `val` local bindings,
  `if`/`else`, the documented unary/binary operators, named actions with
  guards and exhaustive simultaneous updates, `any` dispatch, and `nondet`
  finite input bindings. Everything else is rejected with a diagnostic —
  see [`docs/supported-subset.md`](docs/supported-subset.md) for the
  supported/deferred tables.
- Deferred, among others: `List`, `Set`, `Map`, non-unit `Tuple`,
  `idiv`/`imod`, `matchVariant`, recursive `def`, module imports, conditional
  updates, nested `any`, `build_runner` integration, and `Commands` side
  effects.
- MBT conformance is finite-trace equivalence, not a correctness proof of the
  compiler; disabled-guard behavior must be covered by dedicated negative
  fixtures. See [`docs/usage.md`](docs/usage.md#known-mbt-limitations).
- npm and pub.dev packages are validated locally (dry-run) but **not
  published**; publication is gated on explicit developer approval — see
  [`docs/release.md`](docs/release.md).

[0.1.0]: https://github.com/shunirr/qntgen/releases/tag/v0.1.0
