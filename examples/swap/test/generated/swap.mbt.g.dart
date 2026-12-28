// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/swap/specs/swap.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 8fc571e0bacf91612da533a57d407181a86314e44c07fc248395cb1a8f6d99ec
import 'package:swap_example/generated/swap.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class SwapReplayDriver implements ReplayDriver<SwapState, SwapEvent> {
  const SwapReplayDriver();
  @override
  String get modelName => 'swap';
  @override
  Set<String> get stateKeys => const {'left', 'right'};
  @override
  SwapState initial() => const SwapMachine().initial();
  @override
  SwapEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'swapValues':
        return const SwapValues();
      case 'bumpLeft':
        return BumpLeft(
          delta: (() {
            if (action.requirePick('d') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
        );
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<SwapState> apply(SwapState previous, SwapEvent event) {
    switch (const SwapMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(SwapState actual) => {
    'left': ItfInt(actual.left),
    'right': ItfInt(actual.right),
  };
}
