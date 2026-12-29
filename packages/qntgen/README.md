# qntgen

Deterministic Quint to Portable Model IR frontend, Swift backend, and CLI.

`qntgen` compiles a supported deterministic subset of Quint specs into
schema-validated Portable Model IR (`0.2`) using the pinned official Quint
CLI (`@informalsystems/quint@0.35.1`) with lossless `BigInt` JSON parsing.

The `0.2.2` release preparation includes the SwiftPM plugin entry-point fix
for older Xcode build systems and is version-aligned with the Dart packages.
It is not published yet; npm currently serves `0.2.1`.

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

The Swift target emits model-namespaced files. For a build-integrated setup
that keeps generated code out of source control, apply qntgen's
`QntgenBuildPlugin` to the app and test targets. The host app must include the
pinned `attaswift/BigInt` 6.0.1 product in both targets. See the repository's
[Swift usage guide](https://github.com/shunirr/qntgen/blob/main/docs/usage.md#swift-target)
for plugin configuration and trace replay.

The supported subset covers scalar/record/variant types and type aliases,
pure defs/vals, arbitrary-precision integer arithmetic (`+ - * / % ^`),
boolean logic, records, variants, `match`/`matchVariant`, guarded named
actions with simultaneous and conditional updates, action composition,
`any` dispatch, and `nondet` finite input bindings.

See the [repository documentation](https://github.com/shunirr/qntgen) for full
usage, supported Quint subset, coverage metrics, and Dart/Swift code generation
guides.
