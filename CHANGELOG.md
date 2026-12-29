# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project aims to follow [Semantic Versioning](https://semver.org/) for
the npm and pub.dev packages. The Portable Model IR contract is versioned
independently of the packages — see [`ir/VERSIONING.md`](ir/VERSIONING.md).

## [0.2.2] - 2026-12-30

Published to npm as
[`@shunirr/qntgen@0.2.2`](https://www.npmjs.com/package/@shunirr/qntgen) and to
pub.dev as [`qntgen_dart@0.2.2`](https://pub.dev/packages/qntgen_dart) and
[`qntgen_mbt@0.2.2`](https://pub.dev/packages/qntgen_mbt). The Dart packages
are version-aligned with no API changes from `0.2.1`.

### Fixed

- Moved the `QntgenPluginRunner` `@main` entry point out of `main.swift` so
  Xcode build systems that omit `-parse-as-library` (including Xcode 26.6)
  compile the SwiftPM plugin successfully.

## [0.2.1] - 2026-12-29

Published to npm as
[`@shunirr/qntgen@0.2.1`](https://www.npmjs.com/package/@shunirr/qntgen) and to
pub.dev as [`qntgen_dart@0.2.1`](https://pub.dev/packages/qntgen_dart) and
[`qntgen_mbt@0.2.1`](https://pub.dev/packages/qntgen_mbt). The Dart packages
contain no API changes from `0.1.0`.

### Added

- Swift MBT action coverage can be relaxed with
  `qntgen generate --allow-uncovered` or
  `QUINT_MBT_ALLOW_UNCOVERED=true` at test runtime, matching the Dart harness.
- Documented that `quint verify` writes `_apalache-out/` and projects should
  ignore it.

### Fixed

- `QntgenBuildPlugin` resolves Xcode project targets by `displayName`, fixing
  `XcodeBuildToolPlugin` builds under `xcodebuild`.
- Generated Swift models, states, events, transitions, and machines conform to
  `Hashable` and `Sendable`; generated hashing is consistent with exact UTF-8
  string equality, and Swift standard library names are qualified to avoid
  collisions with model types or fields.

## [0.2.0] - 2026-12-29

Published to npm as
[`@shunirr/qntgen@0.2.0`](https://www.npmjs.com/package/@shunirr/qntgen). The
pub.dev packages remain at `0.1.0` and are not part of this release.

### Added

- Swift backend: `qntgen generate --target swift` and the
  `generateSwiftFiles` API emit model-namespaced production source and
  specification-specific XCTest trace replay tests.
- SwiftPM and Xcode `QntgenBuildPlugin` generation into build output, keeping
  application `.qnt` files as the hand-written source of truth without
  committing generated Swift files.
- Exact Quint string equality in Swift, including nested records, variants,
  states, and events.

## [0.1.0] - 2026-12-29

Initial release. Published to npm as
[`@shunirr/qntgen@0.1.0`](https://www.npmjs.com/package/@shunirr/qntgen) and
to pub.dev as [`qntgen_dart@0.1.0`](https://pub.dev/packages/qntgen_dart) and
[`qntgen_mbt@0.1.0`](https://pub.dev/packages/qntgen_mbt).

### Added

- **Portable Model IR 0.2** (`ir/`) — the language-neutral public contract:
  `schema.json` (Draft-07), executable semantics in `SEMANTICS.md`, and the
  versioning / reproducible-provenance policy (SHA-256 fingerprint over the
  versioned inputs and the resolved source closure) in `VERSIONING.md`, plus
  example IR documents (`ir/examples/counter.ir.json`,
  `ir/examples/constructs.ir.json`, `ir/examples/ledger.ir.json`). IR 0.2 adds
  the `div`, `mod`, and `pow` binary integer operators and the `matchVariant`
  expression with per-case payload bindings and wildcard support.
- **Expanded Quint coverage** (`docs/quint-coverage.md`, 37/51 surface
  checklist items, 27/93 official builtin opcodes):
  - Integer `/` (`idiv`), `%` (`imod`), and `^` (`ipow`) with arbitrary
    precision and Quint-compatible negative-operand/error semantics.
  - `match` syntax and `matchVariant` with payload bindings, `_` wildcards,
    exhaustiveness validation, and nested expressions.
  - N-ary `and { ... }` / `or { ... }` and variadic `and(...)` / `or(...)`.
  - Conditional updates inside actions (guard and per-field `if` expressions).
  - Action-local pure `val` bindings and `val` wrappers on `init`.
  - Named action composition inside action bodies with parameter substitution
    and recursive-cycle rejection.
  - Transparent scalar, unit, record, and variant type aliases.
  - Top-level `pure val` definitions (`pureval` compile JSON qualifier).
- `examples/ledger` exercising the expanded surface with official Quint MBT
  conformance, plus frontend/codegen regression tests and coverage
  documentation in `README.md`, `docs/quint-coverage.md`, and
  `docs/supported-subset.md`.
- New diagnostics: `E_INCOMPLETE_MATCH`, `E_UNKNOWN_TAG`, and
  `E_INVALID_MATCH_BINDING` for variant-match validation.
- **`@shunirr/qntgen` 0.1.0** (TypeScript, `packages/qntgen`) —
  deterministic frontend and CLI:
  - `qntgen check <input.qnt>` — Quint type/subset checking without
    writing output.
  - `qntgen compile <input.qnt> --out <out.ir.json>` — lossless lowering
    to Portable Model IR 0.2, with `--main`, `--init` (default `init`) and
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
- **`qntgen_dart` 0.1.0** (Dart, `packages/qntgen_dart`) — deterministic
  Dart code generator (`dart run qntgen_dart:generate --ir <ir.json> --out
  <dir> [--test-out <dir>] [--package-name <name>] [--allow-uncovered]`):
  - Production code per module: `<module>.g.dart` with immutable
    `<Module>State`, sealed `<Module>Event` (one typed class per action with
    structural equality), sealed `<Module>Transition` (`Applied`/`Rejected`),
    and a pure `<Module>Machine` with `initial()` and `reduce(state, event)`.
  - Portable Model IR 0.2 emission support: `div`/`mod`/`pow` via checked
    arbitrary-precision `BigInt` helpers and Dart `switch` pattern emission
    for `matchVariant` (including payload bindings and wildcards).
  - Guards: guard-false yields `Rejected` and skips all update evaluation;
    all update right-hand sides are evaluated against the same pre-state and
    applied atomically (a valid no-op is an observable `Applied`).
  - Arbitrary-precision integers (`BigInt`) end to end.
  - MBT harness per module (`<module>.mbt.g.dart` with a generated
    `<Module>ReplayDriver`, and `<module>_mbt_test.dart` replaying
    `QUINT_MBT_TRACE_DIR` through `package:qntgen_mbt`), generated only with
    `--test-out`.
  - Strict IR validation before any file is written; atomic multi-file
    output; deterministic identifier resolution with collision detection.
- **`qntgen_mbt` 0.1.0** (Dart, `packages/qntgen_mbt`) — generic, dependency-free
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
  3.11.5 pipeline running frontend typecheck + tests, `qntgen_mbt` and
  `qntgen_dart` analyze + format check + tests, and the full end-to-end
  conformance script.

### Known limitations (v0.1.0)

- Supported Quint subset only: the types, definitions, expressions, actions,
  and entrypoints documented in [`docs/supported-subset.md`](docs/supported-subset.md)
  and scored in [`docs/quint-coverage.md`](docs/quint-coverage.md).
  Everything else is rejected with a structured diagnostic.
- Deferred, among others: `List`, general `Set`, `Map`, non-unit `Tuple`,
  collection operators/quantifiers, recursive `def`, lambdas/higher-order
  values, module imports, nested `any`, sequential `then`, temporal/fairness
  properties, Dart `build_runner` integration, and `Commands` side effects.
- MBT conformance is finite-trace equivalence, not a correctness proof of the
  compiler; disabled-guard behavior must be covered by dedicated negative
  fixtures. See [`docs/usage.md`](docs/usage.md#known-mbt-limitations).

[0.1.0]: https://github.com/shunirr/qntgen/releases/tag/v0.1.0
[0.2.0]: https://github.com/shunirr/qntgen/releases/tag/v0.2.0
[0.2.1]: https://github.com/shunirr/qntgen/releases/tag/v0.2.1
[0.2.2]: https://github.com/shunirr/qntgen/releases/tag/v0.2.2
