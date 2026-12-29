# Quint coverage

This page summarizes how much of Quint qntgen can compile today. Coverage is
measured against two explicit inventories:

1. **Surface-language checklist** — types, definitions, expressions, actions,
   and module/entrypoint features listed below. Only features with specified
   semantics, code generation, and conformance tests count as supported.
2. **Official builtin opcodes** — the 93 opcode names in the pinned
   `@informalsystems/quint@0.35.1` JSON IR (`builtinOpCodes`). The official list
   also contains collection operators, temporal/fairness operators, and
   model-checker helpers that are outside qntgen's executable state-machine
   scope.

Partial support is never counted as full support; it is called out in the
notes. The normative contract remains [`supported-subset.md`](supported-subset.md)
and [`ir/SEMANTICS.md`](../ir/SEMANTICS.md).

## Coverage summary

| Area | Supported | Total | Coverage |
| --- | ---: | ---: | ---: |
| Types | 8 | 12 | 67% |
| Definitions and bindings | 5 | 7 | 71% |
| Expressions and operators | 13 | 16 | 81% |
| Actions and transitions | 9 | 12 | 75% |
| Modules and entrypoints | 2 | 4 | 50% |
| **Surface-language checklist** | **37** | **51** | **73%** |
| **Official Quint builtin opcodes (full support)** | **27** | **93** | **29%** |

The opcode percentage is intentionally literal: the official opcode list is
dominated by collections (`List`/`Set`/`Map` operations, quantifiers, folds)
and temporal/model-checking operators that qntgen does not generate. In
addition, `Set` is partially accepted as the finite literal choice domain of
`nondet ... oneOf(Set(...))`, and `Tup` is partially accepted for the unit
value `{"#tup": []}`; neither partial use is counted in the 27.

## Newly supported in this expansion

- Integer division, modulus, and exponentiation: `/` (`idiv`), `%` (`imod`),
  `^` (`ipow`), with arbitrary-precision Dart `BigInt` helpers matching Quint
  semantics for negative operands and defined errors.
- Variant matching: `match` syntax and `matchVariant(...)`, including payload
  bindings, wildcards, exhaustiveness checks, and nested expressions.
- N-ary boolean operators: `and { ... }`, `or { ... }`, and variadic
  `and(...)` / `or(...)`.
- Conditional action updates: `if (cond) ... else ...` inside actions (both
  entire actions and per-field update branches).
- Action-local pure `val` bindings, and local `val` bindings wrapping `init`.
- Named action composition inside action bodies (including parameter
  substitution and guard composition).
- Transparent scalar, unit, record, and variant type aliases.
- Top-level `pure val` definitions (Quint JSON qualifier `pureval`).

## Surface-language checklist

### Types (8 / 12)

| Quint construct | Status | Notes |
| --- | --- | --- |
| `int` | Supported | Arbitrary-precision `BigInt` end to end. |
| `bool` | Supported | No implicit truthy/falsy conversion. |
| `str` | Supported | Literals and equality/inequality comparison. |
| unit | Supported | Used by nullary variant constructors. |
| Named record `type R = { ... }` | Supported | Immutable class with structural equality. |
| Named variant `type V = A \| B(T)` | Supported | Sealed class + typed case classes. |
| Scalar/unit type alias `type X = int` | Supported | Erased to the underlying IR type. |
| Record/variant alias `type Y = X` | Supported | Reuses the canonical named IR type. |
| `List[T]` | Not supported | `E_UNSUPPORTED_TYPE`; semantics not yet specified. |
| `Set[T]` | Not supported | `E_UNSUPPORTED_TYPE`; only literal `Set(...)` choice domains are accepted inside `oneOf`. |
| `Map[K, V]` | Not supported | `E_UNSUPPORTED_TYPE`; key equality and missing-key semantics not yet specified. |
| Non-unit `Tuple` | Not supported | `E_UNSUPPORTED_TYPE`; only unit is supported. |

### Definitions and bindings (5 / 7)

| Quint construct | Status | Notes |
| --- | --- | --- |
| `pure val` / `val` top-level value | Supported | Closed and type-checked; supports `pureval` compile JSON. |
| `pure def` non-recursive function | Supported | Typed first-order parameters. |
| Local `val` / nested `let` in pure defs | Supported | Nearest enclosing binding shadows outer bindings; Dart generation is collision-safe. |
| Local `val` in actions and `init` | Supported | Pure value is evaluated in the action/init scope and inlined into lowered expressions. |
| `let` block nesting and shadowing | Supported | Including same-ID nested lets from Quint elaboration. |
| Recursive `def` | Not supported | `E_RECURSIVE_DEF` / `E_CYCLE`; termination semantics are not defined. |
| Lambda / higher-order function values | Not supported | `E_UNSUPPORTED_CONSTRUCT`; lambdas are only consumed by `matchVariant`/`match`. |

### Expressions and operators (13 / 16)

| Quint construct | Status | Notes |
| --- | --- | --- |
| Integer, boolean, string, unit literals | Supported | Lossless decimal integer strings in IR. |
| State, parameter, local, and definition references | Supported | Resolved by IR ID; Dart identifiers are generated deterministically. |
| `+`, `-`, `*` | Supported | Arbitrary-precision mathematical integers. |
| `/`, `%`, `^` | Supported | `idiv`/`imod`/`ipow`; division/modulus truncate toward zero and take the dividend sign; negative exponents and `0^0` are errors. |
| `==`, `!=`, `<`, `<=`, `>`, `>=` | Supported | Equality is structural within a type. |
| Unary `-`, `not` | Supported | `neg` / `not`. |
| `and`, `or`, `implies`, `iff` | Supported | Short-circuit behavior; `and` and `or` accept 1+ arguments. |
| `if (...) ... else ...` | Supported | Only the selected arm is evaluated. |
| `let` expression | Supported | Evaluated once; lexical scope. |
| Record construction and field access | Supported | Field access uses the named record type's field map. |
| Variant construction | Supported | Nullary and payload constructors. |
| `match` / `matchVariant` | Supported | Payload binding, `_` wildcard, exhaustiveness validation, nested matching. |
| Pure `def` calls | Supported | Arity- and type-checked; recursion rejected. |
| Collection operators and quantifiers (`exists`, `forall`, `in`, `union`, `map`, `fold`, ...) | Not supported | `E_UNSUPPORTED_OPCODE` / `E_UNSUPPORTED_TYPE`. |
| String operations beyond literals/equality | Not supported | No string builtins are exposed in the supported subset. |
| Temporal/model-checking expressions (`then`, `always`, `eventually`, `reps`, fairness, ...) | Not supported | Verify with official Quint instead. |

### Actions and transitions (9 / 12)

| Construct | Status | Notes |
| --- | --- | --- |
| Deterministic exhaustive `init` | Supported | Every state field exactly once, no state reads, no nondeterminism. |
| Named actions with typed parameters and guards | Supported | Guard false yields `Rejected` and skips update evaluation. |
| Exhaustive simultaneous updates | Supported | All RHS expressions read the same pre-state; atomic application. |
| Named action composition in action bodies | Supported | Inlines guards/updates with parameter substitution; cycles rejected. |
| Conditional updates (`if` action branches) | Supported | Branch update sets must match; lowered to guard/update `if` expressions. |
| Action-local pure `val` bindings | Supported | Also supported on `init` blocks. |
| `step = any { namedAction, ... }` dispatch | Supported | Named actions become typed events and MBT action names. |
| Single named action step | Supported | `step = actionName` is accepted. |
| `nondet ... oneOf(Set(...))` finite input binding | Supported | Domain must be finite literal int/bool/str/unit/record/variant values. |
| Nested `any` inside `any` or inside actions | Not supported | `E_NESTED_ANY`; trace metadata would be ambiguous. |
| Sequential composition (`then`) | Not supported | No multi-transition event semantics. |
| Nondeterministic or parameterized `init` | Not supported | `E_NONDET_INIT` / `E_UNSUPPORTED_INIT`; init must be unique and parameter-free. |

### Modules and entrypoints (2 / 4)

| Construct | Status | Notes |
| --- | --- | --- |
| Single-module specification | Supported | Main module selected by `--main` or compile JSON. |
| Custom `--init` / `--step` entrypoints | Supported | Defaults are `init` and `step`. |
| Module `import` / `export` | Not supported | `E_UNSUPPORTED_IMPORT`; dependency-closure hashing is not implemented. |
| Multi-module instances / `const` parameters | Not supported | Single-module executable model only. |

### Verification-only (outside executable codegen)

Invariants and temporal properties are intentionally not compiled into the
generated implementation. They are checked by the official Quint CLI
(`quint run` / `quint verify`); see the examples and `scripts/e2e.sh`.

## Official builtin opcode coverage (27 / 93)

Fully recognized opcodes in the frontend lowering pipeline:

`Rec`, `actionAll`, `actionAny`, `and`, `assign`, `eq`, `field`, `iadd`,
`idiv`, `iff`, `igt`, `igte`, `ilt`, `ilte`, `imod`, `implies`, `imul`,
`ipow`, `isub`, `ite`, `iuminus`, `matchVariant`, `neq`, `not`, `oneOf`, `or`,
`variant`.

Notably partial (not counted above): `Set` as a finite literal domain inside
`oneOf`, `Tup` for the unit value only.

Remaining opcodes are rejected with structured diagnostics: collection
constructors and operations (`List`, `Map`, `append`, `concat`, `contains`,
`exclude`, `exists`, `filter`, `flatten`, `fold`, `foldl`, `foldr`, `forall`,
`get`, `head`, `in`, `indices`, `intersect`, `item`, `keys`, `length`, `map`,
`mapBy`, `nth`, `powerset`, `put`, `range`, `replaceAt`, `select`, `set`,
`setBy`, `setOfMaps`, `setToMap`, `size`, `slice`, `subseteq`, `tail`, `to`,
`tuples`, `union`, `allLists`, `allListsUpTo`, `chooseSome`, `isFinite`,
`fieldNames`, `with`), assertions/debugging (`assert`, `expect`, `fail`,
`q::test`, `q::testOnce`, `q::debug`, `apalache::generate`), action sequencing
or repetition (`then`, `reps`), and temporal/fairness/model-checking operators
(`always`, `eventually`, `next`, `enabled`, `mustChange`, `orKeep`,
`leadsTo`, `strongFair`, `weakFair`).
