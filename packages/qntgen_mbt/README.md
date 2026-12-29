# qntgen_mbt

Generic Dart runtime for replaying official Quint MBT ITF traces against a Dart
state machine — generated or hand-written. Zero dependency on code generation,
Node.js, the Quint CLI, or Flutter.

The runtime decodes ITF traces produced by `quint run --mbt --out-itf=...`
(pinned Quint `0.35.1`) strictly, replays every recorded transition through a
user-provided `ReplayDriver`, and compares the implementation's own snapshots
with the trace states. Expected trace values are never fed into the
implementation: `decodeEvent` and `apply` never see the next expected state.

## Supported ITF value encodings

| Quint type | ITF JSON encoding                      | Dart value   |
|------------|----------------------------------------|--------------|
| `int`      | `{"#bigint": "<decimal>"}`             | `ItfInt`     |
| `bool`     | `true` / `false`                       | `ItfBool`    |
| `str`      | JSON string                            | `ItfString`  |
| unit       | `{"#tup": []}`                         | `ItfUnit`    |
| Record     | `{"field": <value>, ...}`              | `ItfRecord`  |
| Variant    | `{"tag": "Tag", "value": <payload>}`   | `ItfVariant` |

Integers are arbitrary precision (`BigInt`) and are decoded from the decimal
string, never from a lossy JSON number. Unsupported encodings — sets, maps,
non-empty tuples, raw JSON numbers, `null`, JSON arrays and unknown
`#`-prefixed objects — are rejected with `ItfDecodeException`. Records have
order-independent structural equality; variants compare tag and payload
recursively.

Quint MBT metadata (`#meta`, `mbt::actionTaken`, `mbt::nondetPicks`) is
validated separately from state fields: Quint `0.35.1` duplicates
`mbt::actionTaken` / `mbt::nondetPicks` in `vars`, which the decoder
deduplicates, and unknown `mbt::*` keys are rejected instead of skipped.

## Installation

```sh
dart pub add --dev qntgen_mbt
```

## Usage

Implement a `ReplayDriver` for your state machine:

```dart
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class CounterState {
  const CounterState(this.count);
  final BigInt count;
}

sealed class CounterEvent {
  const CounterEvent();
}

final class Increment extends CounterEvent {
  const Increment();
}

final class Reset extends CounterEvent {
  const Reset();
}

final class CounterDriver implements ReplayDriver<CounterState, CounterEvent> {
  @override
  String get modelName => 'counter';

  @override
  Set<String> get stateKeys => {'count'};

  @override
  CounterState initial() => const CounterState(BigInt.zero);

  @override
  CounterEvent decodeEvent(RecordedAction action) => switch (action.name) {
        'increment' => const Increment(),
        'reset' => const Reset(),
        _ => throw MbtProtocolException('unknown action "${action.name}"'),
      };

  @override
  ReplayResult<CounterState> apply(CounterState previous, CounterEvent event) =>
      switch (event) {
        Increment() =>
          ReplayApplied(CounterState(previous.count + BigInt.one)),
        Reset() => ReplayApplied(const CounterState(BigInt.zero)),
      };

  @override
  Map<String, ItfValue> snapshot(CounterState actual) =>
      {'count': ItfInt(actual.count)};
}
```

Replay a trace directory (all `*.itf.json` files, sorted deterministically by
path; a directory without trace files fails):

```dart
import 'dart:io';

void main() {
  final summary = const MbtRunner().replayDirectory(
    Directory('build/traces'),
    CounterDriver(),
    expectedActions: {'increment', 'reset'},
    requireCoverage: true,
    requireSteps: true,
  );
  if (!summary.ok) {
    throw MbtFailureException(summary.format());
  }
}
```

Or use the convenience helper that throws `MbtFailureException` with the full
formatted report:

```dart
expectMbtConformanceInDirectory(
  Directory('build/traces'),
  CounterDriver(),
  expectedActions: {'increment', 'reset'},
  requireCoverage: true,
);
```

A failure report identifies model, trace, step, action, inputs, field,
expected, actual and seed:

```text
Conformance mismatch
  model: counter
  trace: counter_008.itf.json
  step: 7
  action: increment
  inputs: {}
  field: count
  expected: 8
  actual: 7
  seed: 0x42
```

## Rules enforced by the runtime

- The initial state and every transition step are compared with **exact key
  sets** (`ReplayDriver.stateKeys`) and structural equality for **every**
  field. Missing or unexpected extra state fields fail on either side
  (trace or implementation snapshot).
- A `ReplayRejected` result for a step Quint accepted is a conformance
  mismatch, as is a required nondet pick that is missing or `None`.
- Empty trace directories, empty trace lists, empty `states`, wrong
  `states[0]` init metadata and malformed metadata fail loudly; nothing is
  silently skipped.
- Action coverage: with `expectedActions` + `requireCoverage`, any expected
  action with zero recorded executions fails; with `requireSteps`, a campaign
  that replayed zero transition steps fails.
- Traces are replayed independently: each trace starts from
  `ReplayDriver.initial()`.

## License

MIT — see [LICENSE](LICENSE).
