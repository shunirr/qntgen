# qntgen

**Quint as the Single Source of Truth for deterministic Dart and Swift state machines — with independent Model-Based Testing (MBT) conformance against official Quint traces.**

You describe a state machine in an executable [Quint](https://github.com/quint-co/quint) specification: state variables, actions, guards, and simultaneous updates. This toolchain then

1. **checks and lowers** the supported Quint subset into a language-neutral **Portable Model IR** (via the official Quint CLI, never a hand-rolled parser),
2. **generates** idiomatic Dart and Swift source for the host app — immutable state, typed events, and a pure `reduce(state, event) -> Applied(nextState) | Rejected` reducer — plus specification-specific MBT tests, and
3. **checks conformance** on recorded executions by replaying ITF traces produced by the official Quint CLI (`quint run --mbt --out-itf=...`) against the generated implementations.

Protocol Buffers gave you one source of truth for data structures; qntgen gives you one for state and behavior.

## Core principles

- **Deterministic compilation.** Normal code generation never calls an LLM, an AI API, or heuristic guessing. The same inputs, settings, and pinned toolchain versions always produce byte-identical IR and target output. Unsupported, non-executable, or ambiguous Quint constructs fail with structured diagnostics — never `TODO`, `null`, `true`, or empty stubs.
- **Oracle separation.** Expected behavior for MBT comes strictly from the official Quint CLI (`quint run --mbt --out-itf=...`), never from the Portable IR or generated Dart/Swift code.
- **Arbitrary-precision integers.** Quint `int` is a mathematical integer. Quint `compile --target=json` integers are parsed losslessly (never through IEEE-754 `number`); generated Dart uses `BigInt`, and Swift uses the pinned `attaswift/BigInt` package.
- **Clean production boundaries.** Generated Dart code depends only on the Dart SDK. Generated Swift code depends on Swift and `BigInt`; generated MBT tests use Foundation and XCTest.

## Package layout

| Package | Language / distribution | Location | Responsibility |
| --- | --- | --- | --- |
| [`@shunirr/qntgen`](https://www.npmjs.com/package/@shunirr/qntgen) | TypeScript / npm | [`packages/qntgen`](packages/qntgen) | CLI + programmatic API: invokes the official Quint CLI, validates the supported subset, lowers Quint to Portable Model IR, and emits production Swift and XCTest source files |
| `QntgenBuildPlugin` | SwiftPM / Xcode build plugin | [`Package.swift`](Package.swift), [`packages/qntgen_swift_plugin`](packages/qntgen_swift_plugin) | Runs qntgen for app and test targets during the build; generated Swift stays in SwiftPM/Xcode build output |
| Portable Model IR | JSON Schema + specification | [`ir/`](ir) | Language-neutral public contract: `schema.json`, executable semantics (`SEMANTICS.md`), versioning & provenance (`VERSIONING.md`), example IR documents |
| [`qntgen_dart`](https://pub.dev/packages/qntgen_dart) | Dart / pub.dev | [`packages/qntgen_dart`](packages/qntgen_dart) | Deterministic generator: Portable Model IR → production Dart + MBT test harness |
| [`qntgen_mbt`](https://pub.dev/packages/qntgen_mbt) | Dart / pub.dev | [`packages/qntgen_mbt`](packages/qntgen_mbt) | Generic Dart MBT replay runtime: strict ITF decoding, trace replay, conformance reporting. Zero dependency on code generation, Node.js, Quint, or Flutter — usable with hand-written state machines too |

Supporting directories: [`examples/`](examples) (self-contained Quint + Dart/Swift conformance examples such as [`examples/counter`](examples/counter)), [`tests/`](tests) (fixtures, conformance tests, mutation negative controls), [`scripts/`](scripts) (developer scripts including the end-to-end conformance run), and [`docs/`](docs).

## Pinned toolchain

| Tool | Version |
| --- | --- |
| Node.js | `24.16.0` |
| pnpm | `9.15.1` |
| `@informalsystems/quint` | `0.35.1` (run via `pnpm exec quint`) |
| Java | `21` (Apalache `0.62.4` bounded checks in the full E2E suite) |
| Dart SDK | `3.11.5` via `fvm dart` (Flutter `3.41.9`) |
| Swift | `6.4` on the Ubuntu `24.04` CI image; generated targets use BigInt `6.0.1` |

Use exactly these versions; the toolchain is pinned so that regeneration is reproducible byte for byte.

## Quickstart

Currently published packages (npm v0.2.1, pub.dev v0.2.1):

```sh
# Frontend CLI + library (executable name is `qntgen`)
npm install -g @shunirr/qntgen

# Dart generator and MBT runtime (add to an existing Dart package)
dart pub add --dev qntgen_dart
dart pub add --dev qntgen_mbt
```

The npm `0.2.1` release includes Swift plugin and generated-code fixes on top
of the `0.2.0` Swift target and build plugin, and the pub.dev packages are
version-aligned at `0.2.1`. The upcoming `0.2.2` release includes the SwiftPM
plugin entry-point fix for older Xcode build systems and version-aligned Dart
packages with no API changes; it is prepared but not published yet.

In this repository:

```sh
# 0) Prerequisites: Node 24.16.0, pnpm 9.15.1, Dart 3.11.5 (via fvm), Java 21, and Swift 6.4:
pnpm install --frozen-lockfile

# One-command end-to-end conformance (all examples: IR → Dart/Swift → official
# Quint traces → MBT replay, plus Apalache and mutation checks):
bash scripts/e2e.sh
```

Step by step, using the `examples/counter` specification (see [`docs/usage.md`](docs/usage.md) for the full workflow):

```sh
# 1) Type-check and subset-check the spec (writes nothing):
pnpm --filter @shunirr/qntgen build
node packages/qntgen/dist/cli/index.js check examples/counter/specs/counter.qnt --main counter

# 2) Lower the spec to Portable Model IR:
node packages/qntgen/dist/cli/index.js compile examples/counter/specs/counter.qnt \
  --main counter --out build/counter.ir.json

# 3) Generate production Dart + the MBT harness:
cd packages/qntgen_dart
fvm dart run qntgen_dart:generate \
  --ir ../../build/counter.ir.json \
  --out ../../build/generated \
  --test-out ../../build/generated_test

# 4) Generate the expected behavior with the OFFICIAL Quint CLI (the oracle):
cd ../..
mkdir -p build/traces
pnpm exec quint run examples/counter/specs/counter.qnt --main counter --mbt \
  --seed=0x42 --max-steps=30 --n-traces=10 --max-samples=10 \
  --out-itf=build/traces/counter_{seq}.itf.json

# 5) Replay the traces against the generated implementation:
QUINT_MBT_TRACE_DIR=build/traces fvm dart test build/generated_test

# Swift target: the build plugin generates source and XCTest into build output.
swift test
```

Commit the `.qnt` specs and `qntgen.json`; generated `.swift` files stay out of
source control. The host Swift and test targets must depend on `BigInt` 6.0.1.
See [`docs/usage.md`](docs/usage.md#swift-target) for plugin configuration.

> Steps 3–5 assume the harness output lives inside a Dart package whose
> `pubspec.yaml` depends on `test` and `qntgen_mbt` (`qntgen_mbt: ^0.2.1` from
> pub.dev, or a path dependency during local development).
> [`examples/counter`](examples/counter), `bash scripts/e2e.sh`, and
> [`docs/usage.md`](docs/usage.md) show the exact, working wiring.

## Verification commands

```sh
# TypeScript frontend (typecheck + tests)
pnpm --filter @shunirr/qntgen typecheck && pnpm --filter @shunirr/qntgen test

# Dart MBT runtime
cd packages/qntgen_mbt && fvm dart analyze \
  && fvm dart format --output=none --set-exit-if-changed . \
  && fvm dart test

# Dart code generator
cd packages/qntgen_dart && fvm dart analyze \
  && fvm dart format --output=none --set-exit-if-changed . \
  && fvm dart test

# Full end-to-end conformance, Apalache bounded checks, and mutation tests
bash scripts/e2e.sh
```

The E2E suite runs Apalache bounded checks on the internal protocol specs and
all examples through 10 steps. This checks bounded executions and does not
establish an unbounded proof. GitHub Actions runs the suite on every push and
pull request — see [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## Documentation

| Document | Contents |
| --- | --- |
| [`docs/quint-coverage.md`](docs/quint-coverage.md) | Scored Quint coverage dashboard, covered constructs/keywords, opcode list, and counting methodology |
| [`docs/supported-subset.md`](docs/supported-subset.md) | Exactly which Quint constructs are supported, and what is rejected or deferred |
| [`docs/usage.md`](docs/usage.md) | Step-by-step Dart and Swift workflows, CLI reference, troubleshooting, known MBT limitations |
| [`docs/architecture.md`](docs/architecture.md) | Architecture diagram, module boundaries, oracle separation, provenance & fingerprinting |
| [`docs/release.md`](docs/release.md) | Release workflow, release gate, packaging validation, registry publishing, and post-release checks |
| [`AGENTS.md`](AGENTS.md) | Contributor and coding-agent workflow: worktree → PR → GitHub merge, coverage/IR sync rules, verification commands, release policy |
| [`ir/SEMANTICS.md`](ir/SEMANTICS.md) | Executable semantics of Portable Model IR 0.2 |
| [`ir/VERSIONING.md`](ir/VERSIONING.md) | IR versioning policy and reproducible-provenance rules |
| [`docs/DESIGN.md`](docs/DESIGN.md) | Full design document (background, requirements, phases) |
| [`LICENSE`](LICENSE) | MIT license |

## Quint coverage

qntgen supports an executable state-machine subset of Quint. The current
coverage (with Portable Model IR 0.2) is:

| Area | Supported / total | Coverage |
| --- | ---: | ---: |
| Types | 8 / 12 | 67% |
| Definitions and bindings | 5 / 7 | 71% |
| Expressions and operators | 13 / 16 | 81% |
| Actions and transitions | 9 / 12 | 75% |
| Modules and entrypoints | 2 / 4 | 50% |
| **Surface-language checklist** | **37 / 51** | **73%** |
| **Official Quint builtin opcodes (full support)** | **27 / 93** | **29%** |

**Covered constructs and keywords**

- **Types:** `int`, `bool`, `str`, unit, named records (`type R = { ... }`),
  named variants (`type V = A | B(T)`), scalar/unit type aliases, and
  record/variant aliases.
- **Definitions:** top-level `pure val` / `val`, non-recursive `pure def`,
  local `val` / nested `let` shadowing in pure expressions, and action-local
  / `init`-local `val` bindings.
- **Expressions:** literals, references, `if`/`else`, `let`, unary `-`/`not`,
  `+`, `-`, `*`, `/` (`idiv`), `%` (`imod`), `^` (`ipow`), comparisons,
  `and`/`or`/`implies`/`iff` (including n-ary `and { ... }` / `or { ... }`),
  records/field access, variants, pure `def` calls, and `match` /
  `matchVariant` with payload bindings and `_` wildcards.
- **Actions:** named guarded actions, exhaustive simultaneous updates,
  conditional updates (`if` branches), named action composition with parameter
  substitution, `any` event dispatch, single named-action step, deterministic
  `init`, `nondet ... oneOf(Set(...))` finite input bindings, and custom
  `--init` / `--step` entrypoints.

**Deferred / out of scope:** `List`, general `Set`, `Map`, non-unit tuples,
collection operators/quantifiers, recursive defs, lambdas/higher-order values,
module `import`/`export`, nested `any`, sequential `then`, temporal/fairness
properties, and nondeterministic or parameterized `init`. Invariants and
temporal properties are verified by official Quint, not compiled into the
implementation. See [`docs/quint-coverage.md`](docs/quint-coverage.md) for the
full itemized checklist and [`docs/supported-subset.md`](docs/supported-subset.md)
for the exact contract and diagnostics.

## Status

The supported subset now covers the constructs listed above, including integer
division/modulo/exponentiation, variant `match`/`matchVariant`, conditional
updates, action-local bindings, action composition, and transparent type
aliases. Collections (`List`, `Set`, `Map`), non-unit tuples, recursion, and
module imports remain **not supported** — see
[`docs/supported-subset.md`](docs/supported-subset.md) and
[`docs/quint-coverage.md`](docs/quint-coverage.md).

The current npm release is
[`@shunirr/qntgen@0.2.1`](https://www.npmjs.com/package/@shunirr/qntgen), which
includes the Swift target and build plugin plus Swift plugin and generated-code
fixes. [`qntgen_dart@0.2.1`](https://pub.dev/packages/qntgen_dart) and
[`qntgen_mbt@0.2.1`](https://pub.dev/packages/qntgen_mbt) are the current
pub.dev releases, version-aligned with npm `0.2.1`. An `0.2.2` release with the
SwiftPM plugin entry-point fix and version-aligned Dart packages is prepared
but not published yet. Release details are in
[`docs/release.md`](docs/release.md).

## License

MIT — see [LICENSE](LICENSE).
