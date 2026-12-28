# quint_codegen

Deterministic Dart code and Model-Based Testing (MBT) harness generator for
Portable Model IR `0.1`.

`quint_codegen` validates Portable Model IR documents strictly against the
`0.1` schema and operational semantics, resolves Dart identifiers and reserved
words deterministically, and emits formatted Dart code:

- `<module>.g.dart`: immutable `<Module>State`, sealed `<Module>Event`, sealed
  `<Module>Transition` (`Applied` / `Rejected`), pure `<Module>Machine`
  (`initial()` and simultaneous-update `reduce(state, event)`), named record
  classes, sealed variant hierarchies, and pure helper definitions. Uses only the
  Dart SDK (`BigInt` arithmetic included) — zero dependency on Node.js, Quint,
  `quint_mbt`, `quint_codegen`, or Flutter.
- Optional MBT harness (`--test-out`): `<module>.mbt.g.dart`
  (`<Module>ReplayDriver` for `package:quint_mbt/quint_mbt.dart`) and
  `<module>_mbt_test.dart` (`package:test` entrypoint reading
  `QUINT_MBT_TRACE_DIR`).

## Usage

```sh
dart run quint_codegen:generate \
  --ir build/counter.ir.json \
  --out lib/generated \
  --test-out test/generated \
  --package-name my_app
```

## License

MIT — see [LICENSE](LICENSE).
