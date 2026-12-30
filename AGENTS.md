# AGENTS.md

Instructions for contributors and coding agents working in this repository.

## Git and PR workflow

- **The `main` branch is protected. Never commit or push directly to `main`, and
  never merge locally into `main`.**
- For every task, create a dedicated worktree and branch from the latest
  `origin/main` (for example an Orca-managed worktree or `git worktree add`).
  Keep each task isolated in its own worktree.
- Enable the versioned pre-push hook with `pnpm run hooks:install` once per
  clone (check existing hooks first). Before pushing or opening a PR, ensure
  `pnpm run verify:local` passed for the same clean HEAD. A successful hook
  counts. Report exceptions and rerun after changes. See [verification](docs/verification.md).
- Do the implementation and verification inside the worktree, then commit and
  push the task branch (never force-push shared branches or rewrite history).
- Open a pull request with `gh pr create` (or the GitHub UI). The PR must
  describe the change, tests run, and any release/coverage impact.
- Wait for the required GitHub checks (CI and Supply Chain Security) to pass.
  Merge only through the GitHub PR (UI or `gh pr merge` after review/approval);
  do not perform a local merge or push to `main` afterwards.
- After merge, clean up the task worktree/branch. The primary checkout should
  stay on `main` and be synchronized with `origin/main`.

## Release workflow

- Published packages:
  - npm: `@shunirr/qntgen` (CLI executable `qntgen`)
  - pub.dev: `qntgen_dart`, `qntgen_mbt`
- The Portable Model IR version (`irVersion`, currently `0.2`) is versioned
  independently from the package versions. Additive or semantic IR changes
  require a new `irVersion` per [`ir/VERSIONING.md`](ir/VERSIONING.md).
- Follow [`docs/release.md`](docs/release.md). Actual publication to npm or
  pub.dev requires explicit maintainer approval and authentication; CI never
  publishes.
- Release preparation also goes through the worktree → PR → GitHub merge flow.
  Before requesting approval, run the full verification suite and warning-free
  packaging dry-runs (`npm pack --dry-run` from `packages/qntgen`,
  `fvm dart pub publish --dry-run` from `packages/qntgen_dart` and
  `packages/qntgen_mbt`), and ensure the working tree is clean.
- Publishing requires working registry credentials (`npm login` / OTP for npm;
  `fvm dart pub login` for pub.dev). After publishing, verify the packages are
  installable from the registries, update install instructions and changelogs,
  tag the release commit on `main` (`git tag -a vX.Y.Z`), and create the GitHub
  Release.

## Core Principles

- **Pinned Toolchain**:
  - Node.js 24 (`24.16.0` verified), `pnpm` (`9.15.1`), `@informalsystems/quint` pinned to `0.35.1` (`pnpm exec quint`).
  - Java 21 for the pinned Apalache `0.62.4` bounded model checker (`pnpm exec quint verify`).
  - Dart SDK `3.11.5` via `fvm dart` (`3.41.9` Flutter / `3.11.5` Dart).
  - Swift `6.4` on the Ubuntu `24.04` CI image; generated Swift targets use `attaswift/BigInt` `6.0.1`.
- **Deterministic Compilation Only**:
  - Normal code generation (`qntgen`, `qntgen_dart`, Swift target) must NEVER call LLMs, AI APIs, or use heuristic guessing.
  - Unsupported, non-executable, or ambiguous Quint constructs must fail with structured diagnostics. Never substitute `TODO`, `null`, `true`, or empty stubs.
- **Oracle Separation**:
  - Never compute MBT expected values using the Portable IR or generated Dart/Swift code.
  - Expected behavior comes strictly from official Quint CLI (`quint run --mbt --out-itf=...`).
- **Integer Precision**:
  - Quint `int` is arbitrary-precision mathematical integer.
  - Never parse Quint `compile --target=json` integers through standard JS `number` without lossless handling.

## Package Layout

- `ir/`: Language-neutral Portable Model IR (`schema.json`, `SEMANTICS.md`, `VERSIONING.md`, `examples/`).
- `packages/qntgen/`: TypeScript frontend and Swift backend (`@shunirr/qntgen` npm package, `qntgen` CLI + programmatic API; `generate --target swift` emits model-namespaced Swift and optional MBT XCTest files).
- `packages/qntgen_swift_plugin/`: SwiftPM/Xcode build plugin that invokes the installed qntgen npm CLI and places generated sources in build output.
- `packages/qntgen_dart/`: Dart code & MBT harness generator (`qntgen_dart`).
- `packages/qntgen_mbt/`: Generic Dart MBT replay runtime (`qntgen_mbt`, zero dependency on `qntgen_dart`).
- `examples/`: Self-contained Quint + Dart/Swift conformance examples (`counter`, `turnstile`, `swap`, `parameterized_counter`, `async_request`, `ledger`).
- `tests/`: Positive/negative fixtures, conformance tests, and mutation negative controls.
- `docs/`: Supported subset, Quint coverage, usage, architecture, release guide, and design notes.

## Quint Coverage and IR Changes

When adding or changing supported Quint constructs, keep these synchronized:

- `ir/schema.json`, `ir/SEMANTICS.md`, `ir/VERSIONING.md` (bump `irVersion` for any
  IR document/operator change), and regenerated `ir/examples/`.
- `docs/supported-subset.md`, `docs/quint-coverage.md`, and the coverage summary
  in `README.md` (update counts and supported/deferred tables).
- Conformance fixtures/examples under `examples/` and `tests/`, plus generated
  Dart/Swift targets and mutation controls.

## Verification Commands

- Frontend: `pnpm --filter @shunirr/qntgen typecheck && pnpm --filter @shunirr/qntgen test`
- Dart MBT runtime: `cd packages/qntgen_mbt && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test`
- Dart codegen: `cd packages/qntgen_dart && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test`
- Supply chain: `node scripts/verify_supply_chain.mjs`
- Full E2E, including Swift MBT replay and Apalache checks through 10 steps: `bash scripts/e2e.sh` (requires Java 21 and Swift 6.4)
