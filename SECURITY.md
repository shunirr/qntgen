# Security Policy

## Reporting a Vulnerability

Please report suspected security vulnerabilities privately via GitHub
Security Advisories or directly to the repository maintainers rather than
opening a public issue.

## Supply-Chain Security Controls

This repository enforces defense-in-depth controls across CI, JavaScript/Node,
and Dart dependencies:

- **GitHub Actions workflow lockfile**: Workflow `uses:` references in
  `.github/workflows/` are locked to immutable 40-character commit SHAs,
  `owner_id`, and `repo_id` (including transitive composite-action dependencies)
  in `.github/workflows/actions.lock`. `.github/workflows/security.yml` verifies
  provenance and lockfile integrity with `github/gh-actions-lock --verify
  --fail-on-warning` and audits workflows statically with `zizmor`.
- **Least-privilege tokens**: Workflows declare `permissions: {}` at top level,
  grant minimal job-scoped permissions (`contents: read` for checkouts,
  only `actions: read` for the regression history query, no write scopes),
  forbid `pull_request_target`, and disable credential persistence
  (`persist-credentials: false`).
- **Node.js / pnpm integrity**: `.npmrc` sets `ignore-dep-scripts=true`,
  `frozen-lockfile=true`, and pins the official npm registry. Root and workspace
  `package.json` manifests use exact versions with no lifecycle install hooks,
  and every resolved package in `pnpm-lock.yaml` carries a cryptographic
  `integrity` hash (`sha512`). The pinned Quint `0.35.1` release currently
  resolves `tar` to a vulnerable 7.x release, so the root manifest pins the
  reviewed compatible override `tar@8.2.3`; the supply-chain check rejects any
  other override and CI fails when npm audit reports a vulnerability.
- **Dart / pub integrity**: Every Dart package (`packages/`, `specs/`,
  `examples/`, `tests/`) commits `pubspec.lock` with SHA-256 content hashes for
  `https://pub.dev`, disallows `dependency_overrides` and `git` dependencies,
  and verifies lockfiles via `dart pub get --enforce-lockfile`.
- **Pinned toolchain**: Node.js `24.16.0`, pnpm `9.15.1`,
  `@informalsystems/quint` `0.35.1`, and Dart `3.11.5` (`.fvmrc` Flutter
  `3.41.9`) are checked against exact versions on every run.
- **Dependency cooldowns**: `.github/dependabot.yml` enforces a 7-day cooldown
  window before proposing routine dependency updates.
