# Release guide

Release process for qntgen packages. v0.1.0 is the initial release; the
gate below mirrors the v0.1.0 release checklist in
[`DESIGN.md` § 9.1](DESIGN.md#91-v010-release-gate).

## Rule: publishing requires explicit approval

**Actual publication to npm or pub.dev is never automatic.** CI never
publishes; release automation stops at dry-run validation. A registry publish
(`npm publish` / `dart pub publish`) is executed by a developer only after
explicit approval of the version, the changelog, and the dry-run artifacts.

Release-prep status: `packages/qntgen_dart/pubspec.yaml` no longer has
`publish_to: none`, so both Dart packages can run `dart pub publish --dry-run`.
Actual registry publication still stops here until the maintainer authenticates
and approves the final dry-run artifacts.

## Toolchain pins (verify before anything else)

| Tool | Required |
| --- | --- |
| Node.js | `24.16.0` |
| pnpm | `9.15.1` |
| `@informalsystems/quint` | `0.35.1` |
| Dart SDK | `3.11.5` via `fvm dart` (Flutter `3.41.9`) |

## v0.1.0 release gate

- [ ] Quint version pinned; every example type-checks, runs, and compiles
      with the official CLI.
- [ ] `counter` (and the other shipped examples: turnstile, swap,
      parameterized action, small async_request) run as independent samples.
- [ ] Generated `State` / `Event` / `Machine` are usable from Dart without
      editing generated code; production code contains no Quint/Node/test
      dependencies.
- [ ] Running IR → Dart → harness generation **twice** from the same inputs,
      settings, and toolchain versions produces byte-identical output.
- [ ] Generated Dart passes `fvm dart analyze`,
      `fvm dart format --output=none --set-exit-if-changed .`, and
      `fvm dart test`.
- [ ] ITF traces generated from the original spec replay through the full
      pipeline, comparing the initial state and every step on **all** state
      variables.
- [ ] `Rejected` vs. valid no-op (`Applied` with unchanged state) and
      simultaneous multi-field updates are covered by fixtures.
- [ ] Unsupported syntax, invalid IR, and unknown metadata fail as errors;
      zero-trace campaigns are never treated as success.
- [ ] Unreached required actions are detected; fixed seeds and fixtures are
      recorded in the repository.
- [ ] At least one semantic mutation of the generation logic produces an MBT
      mismatch, and dropping a compared state field is also detected
      (mutation negative controls).
- [ ] Quickstart, supported subset, constraints, IR schema + semantics, test
      instructions, known limitations, and license are publication-ready
      (`README.md`, `docs/supported-subset.md`, `docs/usage.md`,
      `docs/architecture.md`, `ir/schema.json`, `ir/SEMANTICS.md`, and
      `LICENSE`).

## Release procedure

1. **Freeze versions.** Confirm they agree everywhere:

   | Location | Value |
   | --- | --- |
   | root `package.json` | `0.1.0` |
   | `packages/qntgen/package.json` | `0.1.0` |
   | `GENERATOR_VERSION` in `packages/qntgen/src/ir/types.ts` | `0.1.0` |
   | `packages/qntgen_dart/pubspec.yaml` | `0.1.0` |
   | `packages/qntgen_mbt/pubspec.yaml` | `0.1.0` |

   The Portable Model IR `irVersion` (`0.2`) is intentionally independent of
   package versions — see [`../ir/VERSIONING.md`](../ir/VERSIONING.md).

2. **Run the full verification suite:**

   ```sh
   node scripts/verify_supply_chain.mjs
   gh actions-lock --verify --fail-on-warning
   pnpm --filter @shunirr/qntgen typecheck && pnpm --filter @shunirr/qntgen test
   (cd packages/qntgen_mbt && fvm dart pub get --enforce-lockfile && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
   (cd packages/qntgen_dart && fvm dart pub get --enforce-lockfile && fvm dart analyze && fvm dart format --output=none --set-exit-if-changed . && fvm dart test)
   bash scripts/e2e.sh
   ```

   All must pass; CI (`.github/workflows/ci.yml` and `.github/workflows/security.yml`) runs the same set on the release commit.

3. **Finalize the changelog.** Ensure `CHANGELOG.md` has an accurate
   `[0.1.0]` entry with the release date and the implemented capabilities —
   no unbuilt or unpublished features.

4. **Tag the release.**

   ```sh
   git tag -a v0.1.0 -m "qntgen 0.1.0"
   git push origin v0.1.0
   ```

5. **Packaging validation (dry-run only).**

   npm (from `packages/qntgen`):

   ```sh
   pnpm --filter @shunirr/qntgen build && (cd packages/qntgen && npm pack --dry-run)
   ```

   pub.dev (per Dart package; run inside each package directory):

   ```sh
   cd packages/qntgen_mbt && fvm dart pub publish --dry-run
   cd packages/qntgen_dart && fvm dart pub publish --dry-run   # requires removing publish_to: none first
   ```

   Review each dry-run report: file lists (`files: ["dist", "LICENSE", "README.md"]`
   for the npm package; no test fixture files inside the Dart packages via
   `.pubignore`, with only `qntgen_mbt/lib/src/generated/mbt_campaign.g.dart`
   retained as its self-hosted campaign machine), license presence, dependency
   bounds compatible with Dart `3.11.5`, and repository URLs.

6. **Stop for approval.** Present the dry-run results, the changelog, and the
   tag to the maintainer. Only after explicit approval:

   ```sh
   # npm (`@shunirr/qntgen`, packages/qntgen, after pnpm --filter @shunirr/qntgen build;
   # pass --provenance from OIDC-enabled CI):
   (cd packages/qntgen && npm pack && npm publish --provenance --access public)

   # pub.dev (each package, with publish_to: none removed where applicable):
   (cd packages/qntgen_mbt && fvm dart pub publish)
   (cd packages/qntgen_dart && fvm dart pub publish)
   ```

7. **After publishing**, record the published versions in `CHANGELOG.md`,
   update the install instructions in `README.md`/`docs/usage.md` to use the
   registry packages, and link the release from the repository.

## Post-release policy

- Package versions follow SemVer; the IR contract versions independently.
  Any change to the set of valid IR documents or their observable meaning
  requires a new `irVersion` — bumping a package does not.
- Regeneration must stay deterministic across point releases; any change to
  output bytes for identical inputs requires a changelog entry.
- Unsupported features stay unsupported until they arrive with specified
  semantics, conformance fixtures, and updated subset documentation.
