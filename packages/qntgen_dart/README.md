# qntgen_dart

Deterministic Dart code and Model-Based Testing (MBT) harness generator for
Portable Model IR `0.2`.

`qntgen_dart` validates Portable Model IR documents strictly against the
`0.2` schema and operational semantics, resolves Dart identifiers and reserved
words deterministically, and emits formatted Dart code:

- `<module>.g.dart`: immutable `<Module>State`, sealed `<Module>Event`, sealed
  `<Module>Transition` (`Applied` / `Rejected`), pure `<Module>Machine`
  (`initial()` and simultaneous-update `reduce(state, event)`), named record
  classes, sealed variant hierarchies, and pure helper definitions. Uses only the
  Dart SDK (`BigInt` arithmetic included) — zero dependency on Node.js, Quint,
  `qntgen_mbt`, `qntgen_dart`, or Flutter.
- Portable Model IR 0.2 support: arbitrary-precision integer `/` (`div`), `%`
  (`mod`), and `^` (`pow`) helpers with checked division/modulus/negative
  exponent errors, plus `matchVariant` emitted as exhaustive Dart `switch`
  expressions with payload bindings and wildcard arms.
- Optional MBT harness (`--test-out`): `<module>.mbt.g.dart`
  (`<Module>ReplayDriver` for `package:qntgen_mbt/qntgen_mbt.dart`) and
  `<module>_mbt_test.dart` (`package:test` entrypoint reading
  `QUINT_MBT_TRACE_DIR_<MODULE>`, with `QUINT_MBT_TRACE_DIR` as a fallback).

## Usage

```sh
dart pub add --dev qntgen_dart
dart run qntgen_dart:generate \
  --ir build/counter.ir.json \
  --out lib/generated \
  --test-out test/generated \
  --package-name my_app
```

## License

MIT — see [LICENSE](LICENSE).
