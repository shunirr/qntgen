# Supported Quint subset (v0.1.0)

This page lists **exactly** which Quint constructs qntgen v0.1.0 compiles
to Portable Model IR 0.1 and which it rejects. Anything not listed as supported
**fails with a structured diagnostic** (`error[E_*]` on the CLI, an
`ir_validation` JSON object on the Dart generator). The tools never guess:
unsupported input is never compiled to `TODO`, `null`, `true`, or empty stubs.

The normative semantics live in [`ir/SEMANTICS.md`](../ir/SEMANTICS.md); this
page is the frontend's practical contract for v0.1.0.

## Supported in 0.1.0

### Types

| Quint type | IR type | Generated Dart | Notes |
| --- | --- | --- | --- |
| `int` | `{"kind": "int"}` | `BigInt` | Arbitrary-precision mathematical integer, end to end. |
| `bool` | `{"kind": "bool"}` | `bool` | No implicit truthy/falsy conversion. |
| `str` | `{"kind": "str"}` | `String` | Literals and equality/inequality comparison only (exact contents, no normalization). |
| unit | `{"kind": "unit"}` | generated unit value | Used by nullary variant constructors. |
| `type Alias = { f: T, ... }` | `{"kind": "record", ...}` | immutable `final class` | Named records; structural equality independent of field order. |
| `type T = A \| B(payload) \| ...` | `{"kind": "variant", ...}` | sealed class + case classes | Named variants; tag + typed payload, never replaced by untagged `null`. |

### Definitions

| Quint construct | Supported form |
| --- | --- |
| `pure val name: T = expr` | Top-level pure value. Closed (no state/parameters); its value must have the declared type. |
| `pure def name(x: T, ...): R = expr` | Non-recursive, typed, first-order pure function. |
| `val name = expr` (local binding) | Local bindings inside expressions (Quint `val` syntax; `let` syntax is rejected by Quint itself with `QNT000`). Evaluated once; nearest enclosing binding wins. |

The combined call/val dependency graph must be acyclic — recursive or
forward-cycling definitions are rejected with `E_RECURSIVE_DEF` / `E_CYCLE`.

### Expressions

| Category | Supported operators / forms |
| --- | --- |
| Literals | integer (arbitrary precision), `true`/`false`, string, unit |
| References | state variables, action/def parameters, local bindings, pure definitions (all resolved by IR ID, not by name) |
| Conditional | `if (cond) expr else expr` — condition must be `bool`; only the selected arm is evaluated |
| Unary | `-` (`neg`), `not` |
| Integer arithmetic | `+`, `-`, `*` (mathematical integers, no overflow) |
| Comparison | `==`, `!=`, `<`, `<=`, `>`, `>=` (integers; `==`/`!=` also on `bool`, `str`, records, variants) |
| Boolean | `and`, `or`, `implies`, `iff` — left operand evaluated first with the documented short-circuit behavior |
| Record | construction `{ a: expr, b: expr }`, field access `rec.field` |
| Variant | constructor application `Tag(expr)` / `Tag` (nullary) |
| Call | pure `def` call with positional arguments, arity- and type-checked |

### Actions and transitions

| Construct | Semantics |
| --- | --- |
| `action init = all { x' = e, ... }` | Must initialize **every** state variable exactly once, without reading state variables (`E_STATE_REF_IN_INIT`). Nondeterministic init is rejected (`E_NONDET_INIT`). |
| `action name(p: T, ...): bool = all { guard, x' = e, ... }` | Named action with typed parameters. The guard is a boolean expression evaluated against the pre-state; `false` yields **Rejected** and skips all update evaluation. |
| Simultaneous updates | Every action assigns **every** state variable exactly once (`E_MISSING_UPDATE` / `E_DUPLICATE_UPDATE`); keep a field unchanged explicitly with `x' = x`. All right-hand sides are evaluated against the same pre-state and the new state is applied atomically. |
| `action step = any { a, b, ... }` | Event dispatch: exactly one named action per step. Branch actions must be named (`E_ANONYMOUS_STEP_ACTION`); nesting `any` inside `any` is rejected (`E_NESTED_ANY`). |
| `nondet d = oneOf(Set(...))` | Finite input binding passed as the action parameter. The choice domain must be a literal finite `Set` of scalar literals (`int`, `bool`, `str`, `unit`), named records, or variant constructors (`E_UNSUPPORTED_NONDET`, `E_AMBIGUOUS_NONDET`). Place the `nondet` binding **inside each `any` branch** that uses it so Quint records picks only for the chosen action. |

Entrypoints default to `init` and `step`; both can be renamed per compile with
`qntgen compile --init <name> --step <name>`.

A step where the guard holds and every update keeps its old value is a valid,
observable **no-op** (`Applied(nextState)` where `nextState == state`) — it is
distinct from `Rejected`. See [`ir/SEMANTICS.md`](../ir/SEMANTICS.md) for the
normative reduction rules.

## Not supported / deferred

The following are **rejected by design** in v0.1.0. Support is added only with
specified semantics plus conformance fixtures — never silently approximated.

| Construct | Status | Diagnostic / note |
| --- | --- | --- |
| `List` | Deferred | Collection semantics (ordering, equality, ITF encoding) not yet specified for codegen. |
| `Set` as a type | Deferred | Literal `Set(...)` is supported **only** inside `oneOf` nondet choice domains. |
| `Map` | Deferred | Key equality, missing-key semantics and ordering not yet specified. |
| `Tuple` with non-unit arity | Deferred | Only the unit value (`{"#tup": []}`) is supported. |
| `idiv`, `imod` (and rational `/`) | Deferred | Negative-operand and division-by-zero semantics must be verified against Quint before support. |
| `matchVariant` | Deferred | Variant matching is deferred beyond IR 0.1 per [`ir/SEMANTICS.md`](../ir/SEMANTICS.md). |
| Recursive `def` | Rejected | `E_RECURSIVE_DEF`; the pure definition graph must be acyclic. |
| Module `import` | Rejected | `E_UNSUPPORTED_IMPORT`; single-file specs only until dependency-closure hashing is fully specified. |
| Conditional updates (branches inside an action's updates) | Rejected | `E_CONDITIONAL_UPDATE`; encode the condition in the guard instead. |
| Nested `any` | Rejected | `E_NESTED_ANY`; dispatch must select exactly one named action. |
| `build_runner` integration | Deferred | Use the standalone `qntgen_dart:generate` CLI; watch-mode generation may come later. |
| `Commands` side effects | Deferred | v0.1.0 reducers are pure: `reduce -> Applied \| Rejected` with no I/O, subscriptions, persistence, or timers. |
| Invariants / temporal properties | Out of scope | Verify them with Quint itself (`quint run` / `quint verify`); they are not compiled into the implementation. |
| Nondeterministic or parameterized `init` | Rejected | `E_NONDET_INIT`; init must produce a unique initial state. |
| Higher-order functions, polymorphism, operators beyond the table above | Rejected | `E_UNSUPPORTED_CONSTRUCT` / `E_UNSUPPORTED_TYPE` / `E_UNSUPPORTED_OPCODE`. |

## Validation contract

Every lowering pipeline run enforces, in order: Quint CLI success (type check),
import rejection, subset checking, semantic validation (unique IDs and trace
keys, typed references, exhaustive `init`/update coverage, acyclic definitions,
exactly-once trace input bindings), JSON Schema validation of the emitted IR,
and provenance stamping. A failure at any stage aborts the whole compilation;
no partial output is written. The Dart generator independently revalidates the
IR document before generating anything.
