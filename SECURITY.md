# Security Policy

## Reporting a Vulnerability

Please report suspected security vulnerabilities privately via GitHub
Security Advisories or directly to the repository maintainers rather than
opening a public issue.

## Supply-Chain Security Controls

This repository enforces defense-in-depth controls across CI, JavaScript/Node,
and Dart dependencies:

- **GitHub Actions pinning & lockfile**: Every third-party action in
  `.github/workflows/` is pinned to an immutable 40-character commit SHA and
  tracked in `.github/workflows/actions.lock` (verified in CI by
  `github/gh-actions-lock --verify --fail-on-warning` and audited statically by
  `zizmor`).
- **Least-privilege tokens**: Workflows declare `permissions: {}` at top level,
  grant minimal job-scoped permissions (`contents: read`), and disable credential
  persistence (`persist-credentials: false`).
- **Node.js / pnpm integrity**: `.npmrc` sets `ignore-dep-scripts=true`,
  `frozen-lockfile=true`, and pins the official npm registry. Every package in
  `pnpm-lock.yaml` carries a cryptographic `integrity` hash (`sha512`).
- **Dart / pub integrity**: Every Dart package (`packages/`, `specs/`,
  `examples/`, `tests/`) commits `pubspec.lock` with SHA-256 content hashes and
  verifies them via `dart pub get --enforce-lockfile`.
- **Pinned toolchain**: Node.js `24.16.0`, pnpm `9.15.1`,
  `@informalsystems/quint` `0.35.1`, and Dart `3.9.2` (`.fvmrc` Flutter
  `3.35.7`) are checked against exact versions on every run.
- **Dependency cooldowns**: `.github/dependabot.yml` enforces a 7-day cooldown
  window before proposing routine dependency updates.
