// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 397985385f51e37925d23f6928a8dcdbcbf62cfadceefc77ac3ad78d29ab44ee
import 'package:counter_example/generated/counter.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class CounterReplayDriver
    implements ReplayDriver<CounterState, CounterEvent> {
  const CounterReplayDriver();
  @override
  String get modelName => 'counter';
  @override
  Set<String> get stateKeys => const {'count'};
  @override
  CounterState initial() => const CounterMachine().initial();
  @override
  CounterEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'increment':
        return const Increment();
      case 'reset':
        return const Reset();
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<CounterState> apply(CounterState previous, CounterEvent event) {
    switch (const CounterMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(CounterState actual) => {
    'count': ItfInt(actual.count),
  };
}
