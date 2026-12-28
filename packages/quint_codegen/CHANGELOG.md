# Changelog

All notable changes to `quint_codegen` are documented in this file.

## 0.1.0 - 2026-12-28

- Initial version.
- Strict Portable Model IR `0.1` loader and semantic validator (exact version
  dispatch, duplicate-key rejection, scope/type checks, exhaustive `initial`
  and `updates` verification).
- Deterministic Dart identifier sanitizer with reserved-word escaping and
  collision diagnostics.
- `code_builder` + `dart_style` emitter producing pure production Dart state
  machines (`State`, `Event`, `Transition`, `Machine`, records, variants,
  `BigInt` arithmetic) and optional `quint_mbt` replay harnesses.
- Atomic CLI (`bin/generate.dart`) with structured JSON validation errors.
