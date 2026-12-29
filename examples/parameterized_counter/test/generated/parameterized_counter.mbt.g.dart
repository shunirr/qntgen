// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/parameterized_counter/specs/parameterized_counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 731fb38e13a6d9cac7511a5a0645499ac23da27d3a5e498911327b33567541d3
import 'package:parameterized_counter_example/generated/parameterized_counter.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class ParameterizedCounterReplayDriver
    implements
        qnt_mbt.ReplayDriver<
          ParameterizedCounterState,
          ParameterizedCounterEvent
        > {
  const ParameterizedCounterReplayDriver();
  @override
  String get modelName => 'parameterized_counter';
  @override
  Set<String> get stateKeys => const {'total', 'lastDelta'};
  @override
  ParameterizedCounterState initial() =>
      const ParameterizedCounterMachine().initial();
  @override
  ParameterizedCounterEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'addAmount':
        return AddAmount(
          delta: (() {
            if (action.requirePick('d') case qnt_mbt.ItfInt(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
        );
      case 'reset':
        return const Reset();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<ParameterizedCounterState> apply(
    ParameterizedCounterState previous,
    ParameterizedCounterEvent event,
  ) {
    switch (const ParameterizedCounterMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(ParameterizedCounterState actual) => {
    'total': qnt_mbt.ItfInt(actual.total),
    'lastDelta': qnt_mbt.ItfInt(actual.lastDelta),
  };
}
