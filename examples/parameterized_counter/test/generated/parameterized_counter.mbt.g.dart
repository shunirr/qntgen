// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/parameterized_counter/specs/parameterized_counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: fd571cf681936095c7b566149ce09ba240e9cba8422d33fa906bd94c565b40b6
import 'package:parameterized_counter_example/generated/parameterized_counter.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class ParameterizedCounterReplayDriver
    implements
        ReplayDriver<ParameterizedCounterState, ParameterizedCounterEvent> {
  const ParameterizedCounterReplayDriver();
  @override
  String get modelName => 'parameterized_counter';
  @override
  Set<String> get stateKeys => const {'total', 'lastDelta'};
  @override
  ParameterizedCounterState initial() =>
      const ParameterizedCounterMachine().initial();
  @override
  ParameterizedCounterEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'addAmount':
        return AddAmount(
          delta: (() {
            if (action.requirePick('d') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
        );
      case 'reset':
        return const Reset();
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<ParameterizedCounterState> apply(
    ParameterizedCounterState previous,
    ParameterizedCounterEvent event,
  ) {
    switch (const ParameterizedCounterMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(ParameterizedCounterState actual) => {
    'total': ItfInt(actual.total),
    'lastDelta': ItfInt(actual.lastDelta),
  };
}
