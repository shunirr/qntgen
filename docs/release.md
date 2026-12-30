# Release guide

Release process for qntgen packages. This guide applies to every release and
mirrors the release gate in [`DESIGN.md` § 9.1](DESIGN.md#91-v010-release-gate).

The initial release, **v0.1.0**, was published on 2026-12-29:

- npm: [`@shunirr/qntgen@0.1.0`](https://www.npmjs.com/package/@shunirr/qntgen)
  (CLI executable: `qntgen`)
- pub.dev: [`qntgen_dart@0.1.0`](https://pub.dev/packages/qntgen_dart),
  [`qntgen_mbt@0.1.0`](https://pub.dev/packages/qntgen_mbt)
- GitHub Release: <https://github.com/shunirr/qntgen/releases/tag/v0.1.0>

The next release, **v0.2.0**, was published to npm on 2026-12-29:

- npm: [`@shunirr/qntgen@0.2.0`](https://www.npmjs.com/package/@shunirr/qntgen)
- GitHub Release: <https://github.com/shunirr/qntgen/releases/tag/v0.2.0>

The v0.2.0 release is npm-only and adds the Swift generator and
SwiftPM/Xcode build plugin. The pub.dev packages remain at `0.1.0` and are
not included in that release.

The next release, **v0.2.1**, was published on 2026-12-29:

- npm: [`@shunirr/qntgen@0.2.1`](https://www.npmjs.com/package/@shunirr/qntgen)
- pub.dev: [`qntgen_dart@0.2.1`](https://pub.dev/packages/qntgen_dart),
  [`qntgen_mbt@0.2.1`](https://pub.dev/packages/qntgen_mbt)
- GitHub Release: <https://github.com/shunirr/qntgen/releases/tag/v0.2.1>

The v0.2.1 release includes the npm Swift plugin and generated-code fixes and
a pub.dev version-alignment release for `qntgen_dart` and `qntgen_mbt` at
`0.2.1`. The Dart packages have no API or behavior changes from `0.1.0`.

The next release, **v0.2.2**, was published on 2026-12-30:

- npm: [`@shunirr/qntgen@0.2.2`](https://www.npmjs.com/package/@shunirr/qntgen)
- pub.dev: [`qntgen_dart@0.2.2`](https://pub.dev/packages/qntgen_dart),
  [`qntgen_mbt@0.2.2`](https://pub.dev/packages/qntgen_mbt)
- GitHub Release: <https://github.com/shunirr/qntgen/releases/tag/v0.2.2>

The v0.2.2 release includes the SwiftPM plugin entry-point fix for older Xcode
build systems and version-aligns the Dart packages with no API changes from
`0.2.1`.

## Repository workflow

`main` is protected. All release preparation and follow-up documentation
changes follow the same flow as every other change:

1. Create a worktree and branch from `origin/main`.
2. Make and verify the release changes in the worktree.
3. Push the branch, open a PR with `gh pr create`, and wait for required
   GitHub checks.
4. Merge through GitHub (PR UI or `gh pr merge`); never merge locally or push
   directly to `main`.

Actual publication happens only after the release commit is merged into
`main` and the maintainer explicitly approves the version, changelog, and
warning-free dry-run artifacts.

## Rule: publishing requires explicit approval

**Actual publication to npm or pub.dev is never automatic.** CI never
publishes; release automation stops at dry-run validation. A registry publish
(`npm publish` / `dart pub publish`) is executed only after explicit approval
of the version, the changelog, and the dry-run artifacts.

Authentication requirements:

- npm: an authenticated maintainer session (`npm login`; publish requires a
  one-time password / browser web-auth confirmation). The npm package is
  scoped, so publish with `--access public` (`publishConfig.access` is also
  set to `"public"` in `packages/qntgen/package.json`).
- pub.dev: `fvm dart pub login` (or a stored pub.dev token) with publish rights
  for the packages. `packages/qntgen_dart/pubspec.yaml` must not contain
  `publish_to: none`.

The first publish of a new npm package may report “being processed” and take
several minutes before the root packument and tarball are downloadable. Do not
declare the release complete until registry verification succeeds.

## Toolchain pins (verify before anything else)

| Tool | Required |
| --- | --- |
| Node.js | `24.16.0` |
| pnpm | `9.15.1` |
| `@informalsystems/quint` | `0.35.1` |
| Java | `21` (Apalache `0.62.4` bounded model checker) |
| Dart SDK | `3.11.5` via `fvm dart` (Flutter `3.41.9`) |

## Release gate

Verified for v0.1.0 and required for subsequent releases:

- [x] Quint version pinned; every example type-checks, runs, and compiles
      with the official CLI.
- [x] `counter` and the other shipped examples (`turnstile`, `swap`,
      `parameterized_counter`, `async_request`, `ledger`) run as independent
      samples.
- [x] Generated `State` / `Event` / `Machine` are usable from Dart without
      editing generated code; production code contains no Quint/Node/test
      dependencies.
- [x] Running IR → Dart → harness generation **twice** from the same inputs,
      settings, and toolchain versions produces byte-identical output.
- [x] Generated Dart passes `fvm dart analyze`,
      `fvm dart format --output=none --set-exit-if-changed .`, and
      `fvm dart test`.
- [x] ITF traces generated from the original spec replay through the full
      pipeline, comparing the initial state and every step on **all** state
      variables.
- [x] `Rejected` vs. valid no-op (`Applied` with unchanged state) and
      simultaneous multi-field updates are covered by fixtures.
- [x] Unsupported syntax, invalid IR, and unknown metadata fail as errors;
      zero-trace campaigns are never treated as success.
- [x] Unreached required actions are detected; fixed seeds and fixtures are
      recorded in the repository.
- [x] At least one semantic mutation of the generation logic produces an MBT
      mismatch, and dropping a compared state field is also detected
      (mutation negative controls).
- [x] Quickstart, supported subset, coverage metrics, constraints, IR schema +
      semantics, test instructions, known limitations, and license are
      publication-ready (`README.md`, `docs/supported-subset.md`,
      `docs/quint-coverage.md`, `docs/usage.md`, `docs/architecture.md`,
      `ir/schema.json`, `ir/SEMANTICS.md`, and `LICENSE`).

## Release procedure

1. **Start from a worktree of `origin/main`.** Confirm each package's identity
   and version:

   | Location | Value |
   | --- | --- |
   | `packages/qntgen/package.json` | `@shunirr/qntgen`, `0.2.2` |
   | root `package.json` | `0.2.2` workspace version |
   | `GENERATOR_VERSION` in `packages/qntgen/src/ir/types.ts` | `0.2.2` |
   | `packages/qntgen_dart/pubspec.yaml` | `0.2.2` |
   | `packages/qntgen_mbt/pubspec.yaml` | `0.2.2` |

   The Portable Model IR `irVersion` (`0.2`) is intentionally independent of
   package versions — see [`../ir/VERSIONING.md`](../ir/VERSIONING.md).

2. **Run the full verification suite** in the worktree:

   ```sh
   node scripts/verify_supply_chain.mjs
   gh actions-lock --verify --fail-on-warning
   pnpm --filter @shunirr/qntgen typecheck && pnpm --filter @shunirr/qntgen test
   (cd packages/qntgen_mbt && fvm dart pub get --enforce-lockfile && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
   (cd packages/qntgen_dart && fvm dart pub get --enforce-lockfile && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
   bash scripts/e2e.sh
   ```

   All must pass locally. Release PRs run only the fast build and security
   checks. See [local verification](verification.md).

3. **Finalize the changelogs.** For this release, the root `CHANGELOG.md` and
   each package changelog (`packages/qntgen/CHANGELOG.md`,
   `packages/qntgen_dart/CHANGELOG.md`, `packages/qntgen_mbt/CHANGELOG.md`)
   have the `0.2.2` entry. Each entry must describe only implemented features.
   Keep registry status clear in `README.md`, package READMEs, and
   `docs/usage.md`; update `docs/quint-coverage.md` only if coverage changed.

4. **Packaging validation (dry-run only).** Commit the release changes first so
   the dry-runs see a clean working tree:

   ```sh
   pnpm --filter @shunirr/qntgen build && (cd packages/qntgen && npm pack --dry-run)

   (cd packages/qntgen_mbt && fvm dart pub publish --dry-run)
   (cd packages/qntgen_dart && fvm dart pub publish --dry-run)
   ```

   Review each dry-run report: npm tarball contents (`dist`, `LICENSE`,
   `README.md`, `CHANGELOG.md`, `package.json`), no test fixture files inside
   the Dart packages via `.pubignore` (with only
   `qntgen_mbt/lib/src/generated/mbt_campaign.g.dart` retained as its
   self-hosted campaign machine), license presence, dependency bounds
   compatible with Dart `3.11.5`, and repository URLs. Dry-runs must report
   **0 warnings** (in particular, commit all changes before running them).

5. **Open the PR and merge through GitHub.** Push the worktree branch, create a
   PR with `gh pr create`, include the dry-run summary and verification
   results, wait for required checks, and merge via GitHub. Do not tag before
   the release commit is on `main`.

6. **Stop for approval, then publish.** After the release PR is merged and the
   maintainer explicitly approves the version/changelog/dry-run artifacts,
   publish from the merged `main` commit (or a clean worktree at that commit).
   For this v0.2.2 release, publish all three packages from the merged `main`
   commit:

   ```sh
   pnpm --filter @shunirr/qntgen build
   (cd packages/qntgen && npm publish --access public)
   (cd packages/qntgen_mbt && fvm dart pub publish)
   (cd packages/qntgen_dart && fvm dart pub publish)
   ```

   npm may require an OTP / browser confirmation and can take several minutes
   to make a new version downloadable. Use `fvm dart pub publish --dry-run`
   before approval and `fvm dart pub publish` after approval; authenticate
   with `fvm dart pub login` if needed. Verify both registry publish results
   before proceeding.

7. **Verify and finalize.** Confirm registry availability and installability,
   for example:

   ```sh
   npm view @shunirr/qntgen@0.2.2 version
   npx -y @shunirr/qntgen@0.2.2 --version
   curl -fsS https://pub.dev/api/packages/qntgen_mbt
   curl -fsS https://pub.dev/api/packages/qntgen_dart
   ```

   Record the published versions/links in `CHANGELOG.md` if not already present
   (via a follow-up worktree/PR if needed), then tag the final release commit
   on `main` and create the GitHub Release:

   ```sh
   git checkout main && git pull --ff-only
   git tag -a vX.Y.Z -m "qntgen X.Y.Z"
   git push origin vX.Y.Z
   gh release create vX.Y.Z --title "qntgen X.Y.Z" --notes-file <notes.md>
   ```

   Clean up release worktrees after the tag/release is complete.

## Post-release policy

- Package versions follow SemVer; the IR contract versions independently.
  Any change to the set of valid IR documents or their observable meaning
  requires a new `irVersion` — bumping a package does not.
- Regeneration must stay deterministic across point releases; any change to
  output bytes for identical inputs requires a changelog entry.
- Unsupported features stay unsupported until they arrive with specified
  semantics, conformance fixtures, and updated subset/coverage documentation.
