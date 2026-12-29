# Changelog

All notable changes to `qntgen_mbt` are documented in this file.

## 0.2.2 - 2026-12-30

- Version aligned with `@shunirr/qntgen` 0.2.2; no runtime API or behavior
  changes from 0.2.1.

## 0.2.1 - 2026-12-29

- Version aligned with `@shunirr/qntgen` 0.2.1; no runtime API or behavior
  changes from 0.1.0.

## 0.1.0 - 2026-12-29

- Initial version.
- Strict ITF value model (`ItfInt`, `ItfBool`, `ItfString`, `ItfUnit`,
  `ItfRecord`, `ItfVariant`) with structural equality and strict JSON decoding
  rejecting unsupported encodings.
- Strict ITF trace decoder for official Quint MBT traces (`#meta` validation,
  deduplicated `vars`, `mbt::actionTaken`, `mbt::nondetPicks`).
- Generic `ReplayDriver` API and `MbtRunner` with deterministic trace order,
  exact state-key checks, action coverage checks and detailed conformance
  mismatch reports.
