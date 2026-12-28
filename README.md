# quint-codegen

**Quint as the Single Source of Truth for deterministic Dart state machines — with independent Model-Based Testing (MBT) conformance against official Quint traces.**

You describe a state machine in an executable [Quint](https://github.com/quint-co/quint) specification: state variables, actions, guards, and simultaneous updates. This toolchain then

1. **checks and lowers** the supported Quint subset into a language-neutral **Portable Model IR** (via the official Quint CLI, never a hand-rolled parser),
2. **generates** idiomatic Dart production code — immutable state, typed events, a pure `reduce(state, event) -> Applied(nextState) | Rejected` reducer — plus a specification-specific MBT harness, and
3. **proves conformance** on recorded executions by replaying ITF traces produced by the official Quint CLI (`quint run --mbt --out-itf=...`) against the generated Dart implementation.

Protocol Buffers gave you one source of truth for data structures; quint-codegen gives you one for state and behavior.

## Core principles

- **Deterministic compilation.** Normal code generation never calls an LLM, an AI API, or heuristic guessing. The same inputs, settings, and pinned toolchain versions always produce byte-identical IR, Dart code, and harnesses. Unsupported, non-executable, or ambiguous Quint constructs fail with structured diagnostics — never `TODO`, `null`, `true`, or empty stubs.
- **Oracle separation.** Expected behavior for MBT comes strictly from the official Quint CLI (`quint run --mbt --out-itf=...`), never from the Portable IR or the generated Dart code. A wrong transformation is therefore not tested against itself.
- **Arbitrary-precision integers.** Quint `int` is a mathematical integer. Quint `compile --target=json` integers are parsed losslessly (never through IEEE-754 `number`) and all generated Dart arithmetic uses `BigInt`.
- **Clean production boundaries.** Generated production Dart code depends on nothing but the Dart SDK: no Node.js, no Quint CLI, no model checker, no test packages, no Flutter.

## Package layout

| Package | Language / distribution | Location | Responsibility |
| --- | --- | --- | --- |
| `quint-codegen` | TypeScript / npm (planned) | [`packages/frontend-quint`](packages/frontend-quint) | CLI + programmatic API: invokes the official Quint CLI, validates the supported subset, lowers Quint to Portable Model IR |
| Portable Model IR | JSON Schema + specification | [`ir/`](ir) | Language-neutral public contract: `schema.json`, executable semantics (`SEMANTICS.md`), versioning & provenance (`VERSIONING.md`), example IR documents |
| `quint_codegen` | Dart / pub.dev (planned) | [`packages/quint_codegen`](packages/quint_codegen) | Deterministic generator: Portable Model IR → production Dart + MBT test harness |
| `quint_mbt` | Dart / pub.dev (planned) | [`packages/quint_mbt`](packages/quint_mbt) | Generic Dart MBT replay runtime: strict ITF decoding, trace replay, conformance reporting. Zero dependency on code generation, Node.js, Quint, or Flutter — usable with hand-written state machines too |

Supporting directories: [`examples/`](examples) (self-contained Quint + Dart conformance examples such as [`examples/counter`](examples/counter)), [`tests/`](tests) (fixtures, conformance tests, mutation negative controls), [`scripts/`](scripts) (developer scripts including the end-to-end conformance run), and [`docs/`](docs).

## Pinned toolchain

| Tool | Version |
| --- | --- |
| Node.js | `24.16.0` |
| pnpm | `9.15.1` |
| `@informalsystems/quint` | `0.35.1` (run via `pnpm exec quint`) |
| Dart SDK | `3.9.2` via `fvm dart` (Flutter `3.35.7`) |

Use exactly these versions; the toolchain is pinned so that regeneration is reproducible byte for byte.

## Quickstart

```sh
# 0) Prerequisites: Node 24.16.0, pnpm 9.15.1, Dart 3.9.2 (via fvm), then:
pnpm install --frozen-lockfile

# One-command end-to-end conformance (counter example: check → IR → Dart →
# harness → official Quint traces → MBT replay):
bash scripts/e2e.sh
```

Step by step, using the `examples/counter` specification (see [`docs/usage.md`](docs/usage.md) for the full workflow):

```sh
# 1) Type-check and subset-check the spec (writes nothing):
pnpm --filter quint-codegen build
node packages/frontend-quint/dist/cli/index.js check examples/counter/specs/counter.qnt --main counter

# 2) Lower the spec to Portable Model IR:
node packages/frontend-quint/dist/cli/index.js compile examples/counter/specs/counter.qnt \
  --main counter --out build/counter.ir.json

# 3) Generate production Dart + the MBT harness:
cd packages/quint_codegen
fvm dart run quint_codegen:generate \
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
```

> Steps 3–5 assume the harness output lives inside a Dart package whose
> `pubspec.yaml` depends on `test` and `quint_mbt` (a path dependency while
> the packages are unpublished). [`examples/counter`](examples/counter),
> `bash scripts/e2e.sh`, and [`docs/usage.md`](docs/usage.md) show the exact,
> working wiring.

## Verification commands

```sh
# TypeScript frontend (typecheck + tests)
pnpm --filter quint-codegen typecheck && pnpm --filter quint-codegen test

# Dart MBT runtime
cd packages/quint_mbt && fvm dart analyze \
  && fvm dart format --output=none --set-exit-if-changed . \
  && fvm dart test

# Dart code generator
cd packages/quint_codegen && fvm dart analyze \
  && fvm dart format --output=none --set-exit-if-changed . \
  && fvm dart test

# Full end-to-end conformance (Quint → IR → Dart → traces → MBT)
bash scripts/e2e.sh
```

GitHub Actions runs all of the above on every push and pull request — see [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

## Documentation

| Document | Contents |
| --- | --- |
| [`docs/supported-subset.md`](docs/supported-subset.md) | Exactly which Quint constructs v0.1.0 supports, and what is rejected or deferred |
| [`docs/usage.md`](docs/usage.md) | Step-by-step workflow, CLI reference, troubleshooting, known MBT limitations |
| [`docs/architecture.md`](docs/architecture.md) | Architecture diagram, module boundaries, oracle separation, provenance & fingerprinting |
| [`docs/release.md`](docs/release.md) | v0.1.0 release gate checklist and packaging validation |
| [`ir/SEMANTICS.md`](ir/SEMANTICS.md) | Executable semantics of Portable Model IR 0.1 |
| [`ir/VERSIONING.md`](ir/VERSIONING.md) | IR versioning policy and reproducible-provenance rules |
| [`docs/DESIGN.md`](docs/DESIGN.md) | Full design document (background, requirements, phases) |
| [`LICENSE`](LICENSE) | MIT license |

## Status (v0.1.0)

Initial release. The supported Quint subset covers `int`/`bool`/`str`/`unit`, named records and variants, pure `val`/`def` definitions, guarded named actions with exhaustive simultaneous updates, `any` dispatch, and `nondet` input bindings. Collections (`List`, `Set`, `Map`), non-unit tuples, division/modulo, `matchVariant`, recursive definitions, and module imports are **not** supported yet — see [`docs/supported-subset.md`](docs/supported-subset.md). npm and pub.dev packages are prepared but **not published**; publication requires explicit developer approval ([`docs/release.md`](docs/release.md)).

## License

MIT — see [LICENSE](LICENSE).
