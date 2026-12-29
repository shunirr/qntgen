// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 397985385f51e37925d23f6928a8dcdbcbf62cfadceefc77ac3ad78d29ab44ee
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
