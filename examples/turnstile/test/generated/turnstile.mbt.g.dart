// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/turnstile/specs/turnstile.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: b9ee3c60ae51cc7c6a8a3084706ab0eb27654476462d3452cefb29490d56903f
import 'package:turnstile_example/generated/turnstile.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class TurnstileReplayDriver
    implements qnt_mbt.ReplayDriver<TurnstileState, TurnstileEvent> {
  const TurnstileReplayDriver();
  @override
  String get modelName => 'turnstile';
  @override
  Set<String> get stateKeys => const {'locked', 'coins'};
  @override
  TurnstileState initial() => const TurnstileMachine().initial();
  @override
  TurnstileEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'coin':
        return const Coin();
      case 'push':
        return const Push();
      case 'noop':
        return const Noop();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<TurnstileState> apply(
    TurnstileState previous,
    TurnstileEvent event,
  ) {
    switch (const TurnstileMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(TurnstileState actual) => {
    'locked': qnt_mbt.ItfBool(actual.locked),
    'coins': qnt_mbt.ItfInt(actual.coins),
  };
}
