# Changelog

All notable changes to `qntgen` are documented in this file.

## 0.2.2 - 2026-12-30

- Fixed the `QntgenPluginRunner` entry point filename so older Xcode build
  systems that omit `-parse-as-library` compile the SwiftPM plugin.
- Version aligned with `qntgen_dart` and `qntgen_mbt` 0.2.2; no other changes.

## 0.2.1 - 2026-12-29

- Fixed `QntgenBuildPlugin` Xcode project builds by matching
  `XcodeTarget.displayName` instead of the unavailable `name`.
- Added `Hashable` and `Sendable` conformances to generated Swift types, with
  hashing consistent with exact UTF-8 string equality and qualified Swift
  standard library names.
- Added `--allow-uncovered` and `QUINT_MBT_ALLOW_UNCOVERED=true` coverage
  relaxation for generated Swift MBT tests.
- Documented `_apalache-out/` as a `quint verify` artifact to add to
  `.gitignore`.

## 0.2.0 - 2026-12-29

- Added `qntgen generate --target swift` and the `generateSwiftFiles` API.
  Generated model-namespaced source includes immutable model types and a pure
  reducer; optional XCTest source replays official Quint ITF traces.
- Swift host targets use `BigInt` 6.0.1 for Quint's arbitrary-precision ints.
- Added the `QntgenBuildPlugin` SwiftPM/Xcode build plugin. It invokes a local
  qntgen npm installation and emits model and test source into build output.
- Preserve Quint's exact string equality in Swift, including nested record,
  variant, state, and event values, without Unicode normalization.

## 0.1.0 - 2026-12-29

- Initial version.
- Deterministic Quint subset checker and lowering to Portable Model IR 0.2
  using the pinned `@informalsystems/quint@0.35.1` CLI and lossless BigInt
  JSON parsing.
- Supported subset includes scalar/record/variant types and transparent type
  aliases, pure defs/vals and local bindings, arbitrary-precision `+ - * / % ^`,
  comparisons, short-circuit boolean operators (including n-ary `and`/`or`),
  `if`/`else`, records, variants, `match`/`matchVariant`, guarded named actions
  with simultaneous and conditional updates, action composition, `any`
  dispatch, and `nondet ... oneOf(Set(...))` finite input bindings.
- Structured diagnostics for unsupported or invalid input, schema + semantic
  IR validation, deterministic source fingerprints, and `qntgen check` /
  `qntgen compile` CLI plus programmatic TypeScript API.
