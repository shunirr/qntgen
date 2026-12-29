# qntgen

Deterministic Quint to Portable Model IR frontend, Swift backend, and CLI.

`qntgen` compiles a supported deterministic subset of Quint specs into
schema-validated Portable Model IR (`0.2`) using the pinned official Quint
CLI (`@informalsystems/quint@0.35.1`) with lossless `BigInt` JSON parsing.

The published npm `0.1.0` release predates the Swift target. The `generate`
command below is available from the repository build and will be included in a
subsequent npm release.

```sh
# Install globally (the executable name is `qntgen`)
npm install -g @shunirr/qntgen

# Or run directly with npx
npx @shunirr/qntgen check spec.qnt --main my_module
npx @shunirr/qntgen compile spec.qnt --main my_module --out build/my_module.ir.json
npx @shunirr/qntgen generate spec.qnt --main my_module --target swift \
  --out Sources/MyApp/Generated \
  --test-out Tests/MyAppTests/Generated --swift-module MyApp
```

The Swift target emits files into an existing app's source and test targets; it
does not create a nested Swift package. The host app must include the pinned
`attaswift/BigInt` 6.0.1 product in its model target, and in its test target
when `--test-out` is used. See the repository's [Swift usage guide](https://github.com/shunirr/qntgen/blob/main/docs/usage.md#swift-target) for
the manifest entries and trace replay command.

The supported subset covers scalar/record/variant types and type aliases,
pure defs/vals, arbitrary-precision integer arithmetic (`+ - * / % ^`),
boolean logic, records, variants, `match`/`matchVariant`, guarded named
actions with simultaneous and conditional updates, action composition,
`any` dispatch, and `nondet` finite input bindings.

See the [repository documentation](https://github.com/shunirr/qntgen) for full
usage, supported Quint subset, coverage metrics, and Dart/Swift code generation
guides.
