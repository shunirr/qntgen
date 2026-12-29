// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/swap/specs/swap.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 308eb92deafd515b9a2fdf25366cd6b688a62e64621fa77d981d7448806a80ca
import 'package:swap_example/generated/swap.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class SwapReplayDriver
    implements qnt_mbt.ReplayDriver<SwapState, SwapEvent> {
  const SwapReplayDriver();
  @override
  String get modelName => 'swap';
  @override
  Set<String> get stateKeys => const {'left', 'right'};
  @override
  SwapState initial() => const SwapMachine().initial();
  @override
  SwapEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'swapValues':
        return const SwapValues();
      case 'bumpLeft':
        return BumpLeft(
          delta: (() {
            if (action.requirePick('d') case qnt_mbt.ItfInt(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
        );
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<SwapState> apply(SwapState previous, SwapEvent event) {
    switch (const SwapMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(SwapState actual) => {
    'left': qnt_mbt.ItfInt(actual.left),
    'right': qnt_mbt.ItfInt(actual.right),
  };
}
