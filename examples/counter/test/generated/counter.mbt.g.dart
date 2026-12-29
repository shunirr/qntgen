// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 031e2095dc316e2650b651f618ff271eb7819eda41eea0319551e1c3dc5364e7
import 'package:counter_example/generated/counter.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class CounterReplayDriver
    implements qnt_mbt.ReplayDriver<CounterState, CounterEvent> {
  const CounterReplayDriver();
  @override
  String get modelName => 'counter';
  @override
  Set<String> get stateKeys => const {'count'};
  @override
  CounterState initial() => const CounterMachine().initial();
  @override
  CounterEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'increment':
        return const Increment();
      case 'reset':
        return const Reset();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<CounterState> apply(
    CounterState previous,
    CounterEvent event,
  ) {
    switch (const CounterMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(CounterState actual) => {
    'count': qnt_mbt.ItfInt(actual.count),
  };
}
