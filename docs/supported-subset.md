# Supported Quint subset (v0.1.0 / IR 0.2)

This page lists **exactly** which Quint constructs qntgen compiles to Portable
Model IR 0.2 and which it rejects. Anything not listed as supported **fails
with a structured diagnostic** (`error[E_*]` on the CLI, an `ir_validation` JSON
object on the Dart generator or a `CompileError` diagnostic from the Swift
generator). The tools never guess: unsupported input is
never compiled to `TODO`, `null`, `true`, or empty stubs.

The normative semantics live in [`ir/SEMANTICS.md`](../ir/SEMANTICS.md); this
page is the frontend's practical contract. A scored coverage dashboard and the
complete list of covered keywords/operators are in
[`docs/quint-coverage.md`](quint-coverage.md).

## Coverage summary

| Area | Supported / total | Coverage |
| --- | ---: | ---: |
| Types | 8 / 12 | 67% |
| Definitions and bindings | 5 / 7 | 71% |
| Expressions and operators | 13 / 16 | 81% |
| Actions and transitions | 9 / 12 | 75% |
| Modules and entrypoints | 2 / 4 | 50% |
| **Surface-language checklist** | **37 / 51** | **73%** |
| **Official Quint builtin opcodes (full support)** | **27 / 93** | **29%** |

See [`quint-coverage.md`](quint-coverage.md) for the itemized checklist,
opcode list, and the counting methodology.

## Supported

### Types

| Quint type | IR type | Generated Dart / Swift | Notes |
| --- | --- | --- | --- |
| `int` | `{"kind": "int"}` | Dart `BigInt`; Swift `BigInt` | Arbitrary-precision mathematical integer, end to end. |
| `bool` | `{"kind": "bool"}` | Dart `bool`; Swift `Bool` | No implicit truthy/falsy conversion. |
| `str` | `{"kind": "str"}` | `String` | Literals and equality/inequality comparison only (exact contents, no normalization). |
| unit | `{"kind": "unit"}` | generated unit value | Used by nullary variant constructors. |
| `type Alias = { f: T, ... }` | `{"kind": "record", ...}` | Dart immutable `final class`; Swift immutable `struct` | Named records; structural equality independent of field order. |
| `type T = A \| B(payload) \| ...` | `{"kind": "variant", ...}` | Dart sealed class + case classes; Swift enum | Named variants; tag + typed payload, never replaced by untagged `null`. |
| `type X = int` / `bool` / `str` / unit | underlying IR type | underlying target type | Transparent scalar/unit type aliases. |
| `type Y = X` (record/variant alias) | canonical named type | canonical target type | Transparent alias; no duplicate IR named type is emitted. |

### Definitions and bindings

| Quint construct | Supported form |
| --- | --- |
| `pure val name: T = expr` / `val name: T = expr` | Top-level closed value. Quint compile JSON qualifiers `pureval` and `val` are both lowered. |
| `pure def name(x: T, ...): R = expr` | Non-recursive, typed, first-order pure function. |
| `val name = expr` (local binding) | Local bindings inside pure expressions (Quint `val` syntax; `let` syntax is rejected by Quint itself with `QNT000`). Evaluated once; nearest enclosing binding wins. Nested shadowing is supported. |
| Action-local `val name = expr` | Pure local binding wrapping an action body (including `init` blocks). |
| Local `val` in `init` | Pure local binding wrapping the whole `init` action. |

The combined call/val dependency graph must be acyclic — recursive or
forward-cycling definitions are rejected with `E_RECURSIVE_DEF` / `E_CYCLE`.

### Expressions

| Category | Supported operators / forms |
| --- | --- |
| Literals | integer (arbitrary precision), `true`/`false`, string, unit |
| References | state variables, action/def parameters, local bindings, pure definitions (all resolved by IR ID, not by name) |
| Conditional | `if (cond) expr else expr` — condition must be `bool`; only the selected arm is evaluated |
| Unary | `-` (`neg`), `not` |
| Integer arithmetic | `+`, `-`, `*`, `/` (`idiv`), `%` (`imod`), `^` (`ipow`) — arbitrary precision. `/` truncates toward zero; `%` has the dividend's sign; division/modulus by zero are errors; `^` requires a non-negative exponent and `0^0` is an error. |
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` (integers; `==`/`!=` also on `bool`, `str`, records, variants) |
| Boolean | `and`, `or`, `implies`, `iff` — left-to-right short-circuit semantics; `and`/`or` accept one or more operands (`and { ... }`, `or { ... }`, `and(a, b, ...)`) |
| Record | construction `{ a: expr, b: expr }`, field access `rec.field` |
| Variant | constructor application `Tag(expr)` / `Tag` (nullary) |
| Pattern matching | `match scrutinee { \| Tag(binding) => expr \| ... }` and `matchVariant(scrutinee, "Tag", (binding) => expr, ...)` including `_` wildcard and payload bindings; cases must be exhaustive |
| Call | pure `def` call with positional arguments, arity- and type-checked |

### Actions and transitions

| Construct | Semantics |
| --- | --- |
| `action init = all { x' = e, ... }` | Must initialize **every** state variable exactly once, without reading state variables (`E_STATE_REF_IN_INIT`). Nondeterministic init is rejected (`E_NONDET_INIT`). Local pure `val` bindings may wrap the init body. |
| `action name(p: T, ...): bool = all { guard, x' = e, ... }` | Named action with typed parameters. The guard is a boolean expression evaluated against the pre-state; `false` yields **Rejected** and skips all update evaluation. |
| Simultaneous updates | Every action assigns **every** state variable exactly once (`E_MISSING_UPDATE` / `E_DUPLICATE_UPDATE`); keep a field unchanged explicitly with `x' = x`. All right-hand sides are evaluated against the same pre-state and the new state is applied atomically. |
| Conditional updates | `if (cond) thenAction else elseAction` inside an action body; both branches must update the same state fields (`E_CONDITIONAL_UPDATE` otherwise). Guards and update values are lowered to `if` expressions. |
| Named action composition | A named action may call another named action inside its body (including arguments derived from its parameters). Calls are inlined into guards/updates with parameter substitution; recursive/composition cycles are rejected. |
| Action-local `val` | `val next = e` wrapping an action body; visible in its guards and updates. |
| `action step = any { a, b, ... }` | Event dispatch: exactly one named action per step. Branch actions must be named (`E_ANONYMOUS_STEP_ACTION`); nesting `any` inside `any` is rejected (`E_NESTED_ANY`). |
| `nondet d = oneOf(Set(...))` | Finite input binding passed as the action parameter. The choice domain must be a literal finite `Set` of scalar literals (`int`, `bool`, `str`, `unit`), named records, or variant constructors (`E_UNSUPPORTED_NONDET`, `E_AMBIGUOUS_NONDET`). Place the `nondet` binding **inside each `any` branch** that uses it so Quint records picks only for the chosen action. |

Entrypoints default to `init` and `step`; both can be renamed per compile with
`qntgen compile --init <name> --step <name>`.

A step where the guard holds and every update keeps its old value is a valid,
observable **no-op** (`Applied(nextState)` where `nextState == state`) — it is
distinct from `Rejected`. See [`ir/SEMANTICS.md`](../ir/SEMANTICS.md) for the
normative reduction rules.

## Not supported / deferred

The following are **rejected by design**. Support is added only with specified
semantics plus conformance fixtures — never silently approximated.

| Construct | Status | Diagnostic / note |
| --- | --- | --- |
| `List` | Deferred | Collection semantics (ordering, equality, ITF encoding) not yet specified for codegen. |
| `Set` as a type or general expression | Partial | Literal `Set(...)` is supported **only** inside `oneOf` nondet choice domains; general Set values and operators are rejected. |
| `Map` | Deferred | Key equality, missing-key semantics and ordering not yet specified. |
| `Tuple` with non-unit arity | Deferred | Only the unit value (`{"#tup": []}`) is supported. |
| Collection operators and quantifiers (`exists`, `forall`, `in`, `union`, `fold`, ...) | Deferred | Rejected with `E_UNSUPPORTED_OPCODE` / `E_UNSUPPORTED_TYPE`; collection model not yet specified. |
| Recursive `def` | Rejected | `E_RECURSIVE_DEF`; the pure definition graph must be acyclic. |
| Lambda / higher-order function values | Rejected | `E_UNSUPPORTED_CONSTRUCT`; lambdas are only consumed by `matchVariant`/`match`. |
| Module `import` / `export` | Rejected | `E_UNSUPPORTED_IMPORT`; single-file specs only until dependency-closure hashing is fully specified. |
| Nested `any` | Rejected | `E_NESTED_ANY`; dispatch must select exactly one named action at each level. |
| Sequential composition (`then`) | Deferred | Reducers are single-transition `reduce -> Applied \| Rejected`; no multi-transition event semantics. |
| Temporal / fairness / model-checking operators (`always`, `eventually`, `leadsTo`, `next`, `reps`, ...) | Out of scope | Verify them with Quint itself (`quint run` / `quint verify`); they are not compiled into the implementation. |
| `build_runner` integration | Deferred | Use the standalone `qntgen_dart:generate` CLI; watch-mode generation may come later. |
| `Commands` side effects | Deferred | Reducers are pure: `reduce -> Applied \| Rejected` with no I/O, subscriptions, persistence, or timers. |
| Nondeterministic or parameterized `init` | Rejected | `E_NONDET_INIT` / `E_UNSUPPORTED_INIT`; init must produce a unique initial state. |
| Operators beyond the tables above | Rejected | `E_UNSUPPORTED_CONSTRUCT` / `E_UNSUPPORTED_TYPE` / `E_UNSUPPORTED_OPCODE`. |

## Validation contract

Every lowering pipeline run enforces, in order: Quint CLI success (type check),
import rejection, subset checking, semantic validation (unique IDs and trace
keys, typed references, exhaustive `init`/update coverage, acyclic definitions,
exactly-once trace input bindings, exhaustive variant matching), JSON Schema
validation of the emitted IR, and provenance stamping. A failure at any stage
aborts the whole compilation; no partial output is written. The Dart and Swift
generators independently revalidate the IR document before generating anything.
