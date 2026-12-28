// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/turnstile/specs/turnstile.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: c5974ed49d72d4d5d01180aef5d7e36711cc40fe962f70bc961d12b5994606f1
import 'package:turnstile_example/generated/turnstile.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class TurnstileReplayDriver
    implements ReplayDriver<TurnstileState, TurnstileEvent> {
  const TurnstileReplayDriver();
  @override
  String get modelName => 'turnstile';
  @override
  Set<String> get stateKeys => const {'locked', 'coins'};
  @override
  TurnstileState initial() => const TurnstileMachine().initial();
  @override
  TurnstileEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'coin':
        return const Coin();
      case 'push':
        return const Push();
      case 'noop':
        return const Noop();
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<TurnstileState> apply(
    TurnstileState previous,
    TurnstileEvent event,
  ) {
    switch (const TurnstileMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(TurnstileState actual) => {
    'locked': ItfBool(actual.locked),
    'coins': ItfInt(actual.coins),
  };
}
