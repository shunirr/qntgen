# Portable Model IR versions

The exact string `irVersion` selects both the schema and operational semantics.
Version 0.2 uses Draft-07. It is an additive expansion of 0.1: it adds the
`div`, `mod`, and `pow` binary operators and the `matchVariant` expression.
Package releases, the source Quint CLI version and the frontend generator
version are recorded independently. Updating a package does not itself change
the IR contract.

Readers dispatch on the exact version before validation. Reject missing or
unknown versions, unknown fields, kinds and operators, and invalid references
or types. An implementation supporting a subset must diagnose any unsupported
feature before generation. Readers supporting multiple versions validate each
under its own contract. Producers emit only features of the requested version.

Editorial clarifications preserving all accepted documents and results can
retain the version. Any change to the set of valid documents or their observable
meaning requires a new IR version, including additive fields or operators.
Conversion between versions requires an explicit semantics-preserving migration.

## Reproducible provenance

Use UTF-8, deterministic declaration and property order, LF JSON formatting and
project-relative slash-separated paths with no dot segments. Omit timestamps.
The 0.2 fingerprint (unchanged encoding from 0.1) is lowercase SHA-256 of a sequence of length-prefixed
byte strings. For each component append its unpadded decimal byte length in
ASCII, one ASCII colon, then the bytes. Strings use UTF-8. In order, include:

1. irVersion, quintVersion, generatorVersion, module, mainFile.
2. Effective init and step entrypoint names (the examples use init and step).
3. For each source file in the resolved dependency closure, sorted by UTF-8
   bytes of its project-relative path, append the path and the exact file bytes.

The examples use the repository as project root. A producer must resolve the
full closure or reject imports. This profile covers configuration consisting of
the module and entrypoints. Reject additional lowering options affecting output
until their fingerprint encoding is specified. File bytes include original line
endings. Hashing uses no machine-specific checkout prefix.
