# Changelog

All notable changes to `qntgen_dart` are documented in this file.

## 0.2.2 - 2026-12-30

- Version aligned with `@shunirr/qntgen` 0.2.2; no generator API or output
  behavior changes from 0.2.1.

## 0.2.1 - 2026-12-29

- Version aligned with `@shunirr/qntgen` 0.2.1; no generator API or output
  behavior changes from 0.1.0.

## 0.1.0 - 2026-12-29

- Initial version.
- Strict Portable Model IR `0.2` loader and semantic validator (exact version
  dispatch, duplicate-key rejection, scope/type checks, exhaustive `initial`
  and `updates` verification, `matchVariant` exhaustiveness and binding rules).
- Deterministic Dart identifier sanitizer with reserved-word escaping and
  collision diagnostics.
- `code_builder` + `dart_style` emitter producing pure production Dart state
  machines (`State`, `Event`, `Transition`, `Machine`, records, variants,
  `BigInt` arithmetic) and optional `qntgen_mbt` replay harnesses.
- Portable Model IR 0.2 operators `div`, `mod`, `pow` emitted through checked
  arbitrary-precision `BigInt` helpers, and `matchVariant` emitted as Dart
  `switch` expressions (payload bindings, unit payloads, wildcards).
- Atomic CLI (`bin/generate.dart`) with structured JSON validation errors.
