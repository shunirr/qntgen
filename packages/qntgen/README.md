# qntgen

Deterministic Quint to Portable Model IR frontend and CLI.

`qntgen` compiles a supported deterministic subset of Quint specs into
schema-validated Portable Model IR (`0.2`) using the pinned official Quint
CLI (`@informalsystems/quint@0.35.1`) with lossless `BigInt` JSON parsing.

```sh
# Install globally (the executable name is `qntgen`)
npm install -g @shunirr/qntgen

# Or run directly with npx
npx @shunirr/qntgen check spec.qnt --main my_module
npx @shunirr/qntgen compile spec.qnt --main my_module --out build/my_module.ir.json
```

The supported subset covers scalar/record/variant types and type aliases,
pure defs/vals, arbitrary-precision integer arithmetic (`+ - * / % ^`),
boolean logic, records, variants, `match`/`matchVariant`, guarded named
actions with simultaneous and conditional updates, action composition,
`any` dispatch, and `nondet` finite input bindings.

See the [repository documentation](https://github.com/shunirr/qntgen) for full
usage, supported Quint subset, coverage metrics, and Dart code generation
guides.
