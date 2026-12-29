# Portable Model IR 0.2

The unit of execution is a module. Validate the entire document against
`schema.json` and the static rules below before constructing an initial state
or generating code. Report invalid input with a structured diagnostic identifying
the offending declaration or JSON location. Reject duplicate JSON object keys.

## Names, types and scopes

IDs are opaque case-sensitive strings. IDs are unique within their category
(type, definition, state field, action), parameters within their declaration,
record field names within a record, and tags within a variant. Resolve references
by ID in the indicated category. A typeRef denotes exactly one named type.
Record and variant declarations introduce distinct types. A record value has
exactly the declared fields, each present once with its declared type. Each
variant value has one declared tag and its corresponding typed payload.
A nullary constructor carries the unique unit value. Values are immutable.

Every expression has a required static type annotation. Check it against the
rules below, including in unreachable branches. Types agree when their kinds
agree and, for named types, their IDs agree. There are no implicit conversions.
State references are in scope only in action guards and updates. Parameter
references are in scope in their declaring function body or action guard and
updates. A local reference resolves to the nearest enclosing let with that ID
whose body contains the reference. A let initializer uses the outer scope.

A val is closed and its value must have its declared type. A def body must
have its declared return type and can use its own ordered parameters.
Both may reference top-level pure definitions. The combined dependency graph
of calls and val references must be acyclic, including forward references.
Validate all references independently of declaration order.

## Evaluating expressions

Evaluate under an old state, parameter bindings and lexical local bindings,
restricted to the scopes above. Evaluation is deterministic.

| Expression | Result |
| --- | --- |
| integer, boolean, string, unit | The corresponding value. Integers use arbitrary precision throughout decoding, evaluation and serialization. Zero is spelled `"0"`. Strings compare by exact contents with no normalization. |
| stateRef, paramRef, localRef | Look up the given ID in the corresponding environment. |
| defRef | Evaluate the referenced val in an empty environment. |
| call | Evaluate arguments left to right, check arity and positional types against the referenced def, then evaluate its body with those parameter bindings and fresh local scope. |
| unary | neg computes mathematical integer negation. not complements a boolean. |
| binary | add, sub, mul, div, mod and pow use mathematical integer arithmetic. div truncates toward zero; mod has the sign of the dividend (`a - div(a, b) * b`). Division and modulus by zero are errors. pow requires a non-negative exponent; `0^0` is an error and any other base with exponent zero is `1`. lt, lte, gt and gte order integers and return bool. eq and neq compare two values of the same type and return bool. |
| binary boolean operators | Both operands have type bool. Evaluate the left operand first. For and, false returns false immediately. For or, true returns true immediately. For implies, false returns true immediately. Otherwise evaluate and return the right operand. iff evaluates both and returns whether they agree. |
| if | Evaluate the boolean condition, then evaluate only the selected arm. Both arms have the same type, which is the result type. |
| let | Evaluate value once, bind its value and type to id, and evaluate body in the extended lexical scope. The result has the body's type. |
| record | Evaluate each named field value and construct a record of the annotated record type. |
| field | Evaluate record and select its declared field by name. The result has the field's type. |
| variant | Construct the annotated variant type using tag and the evaluated payload. |
| matchVariant | Evaluate the scrutinee, which has a named variant type, once. Select the case whose tag matches the scrutinee tag, or the trailing wildcard case `_`. Bind the payload to the case's optional binding ID, then evaluate only the selected case body. Cases must cover every declared tag unless a wildcard case is present; duplicate tags and duplicate wildcards are invalid. A wildcard case has no binding. |

Equality is structural within a type. Integers and booleans compare by value,
unit always equals unit, records compare every named field recursively independent
of field order, and variants compare the tag and recursively the payload.

## Initial state and reduction

An assignment list must cover every state field ID exactly once, with an expression
of the declared field type. This holds independently for initial and for each
action's updates. Explicitly assign a stateRef to preserve a field.

For initialization evaluate all initial expressions in an empty environment and
construct a fresh state mapping each field ID to its result. No initial expression
can read a partially initialized field.

For a well-typed event select its action by ID and bind exactly its declared
parameters. An unknown action or malformed input is an error. Given state S:

1. Evaluate the boolean guard in S with these bindings. False yields Rejected,
   preserving S and skipping all update expressions.
2. For true, evaluate every update expression against the same S and bindings.
   Construct S′ from these results and return Applied(S′) atomically. Assignment
   order has no effect. If S′ equals S, this is an applied, observable no-op.

## Official Quint trace binding

Expected states come exclusively from official Quint MBT ITF traces. For each
trace initialize the implementation independently and compare its full snapshot
with states[0], whose actionTaken is init. State traceKey values must be unique
and distinct from reserved metadata keys (#meta and mbt::*). Deduplicate ITF
vars and separate MBT metadata. Require the exact declared state keys in every
snapshot after removing recognized metadata. Report malformed or unknown metadata.

For i greater than zero, states[i] records the transition from states[i−1].
Resolve its mbt::actionTaken string to exactly one action.trace.actionName
(unique across actions). Each action.trace.inputs must bind each parameter
exactly once. Look up its nondetKey in that destination state's
mbt::nondetPicks object and require a Some with a payload of the declared
parameter type. A missing key or None for a required input is an error.
Picks for other bindings do not become arguments. They can be None with a unit
payload or Some, even for a reset that ignores an outer nondet binding.

Decode ITF by declared type. Integers use an object with a #bigint decimal
string, unit is {"#tup":[]}, booleans and strings use JSON primitives, records
use their exact named fields, and variants use {"tag":tag,"value":payload}.
Replay against the previous **actual** state. Require Applied and compare every
resulting field to the independently decoded destination state, including for a
no-op. Never pass expected state values to the reducer or event decoder.
