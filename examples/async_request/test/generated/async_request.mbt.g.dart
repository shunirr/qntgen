// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/async_request/specs/async_request.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.1.0
// fingerprint: 17f3717c023078256933c5e3d1f92315040598c31357934409cfe4e51d62b788
import 'package:async_request_example/generated/async_request.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class AsyncRequestReplayDriver
    implements qnt_mbt.ReplayDriver<AsyncRequestState, AsyncRequestEvent> {
  const AsyncRequestReplayDriver();
  @override
  String get modelName => 'async_request';
  @override
  Set<String> get stateKeys => const {
    'phase',
    'nextGen',
    'activeGen',
    'lastResponse',
  };
  @override
  AsyncRequestState initial() => const AsyncRequestMachine().initial();
  @override
  AsyncRequestEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'startRequest':
        return const StartRequest();
      case 'receiveSuccess':
        return ReceiveSuccess(
          gen: (() {
            if (action.requirePick('g') case qnt_mbt.ItfInt(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
          body: (() {
            if (action.requirePick('b') case qnt_mbt.ItfString(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected string.');
          })(),
        );
      case 'receiveFailure':
        return ReceiveFailure(
          gen: (() {
            if (action.requirePick('g') case qnt_mbt.ItfInt(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
          err: (() {
            if (action.requirePick('e') case qnt_mbt.ItfString(:final value)) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected string.');
          })(),
        );
      case 'reset':
        return const Reset();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<AsyncRequestState> apply(
    AsyncRequestState previous,
    AsyncRequestEvent event,
  ) {
    switch (const AsyncRequestMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(AsyncRequestState actual) => {
    'phase': _encodePhase(actual.phase),
    'nextGen': qnt_mbt.ItfInt(actual.nextGen),
    'activeGen': qnt_mbt.ItfInt(actual.activeGen),
    'lastResponse': qnt_mbt.ItfString(actual.lastResponse),
  };
  qnt_mbt.ItfValue _encodePhase(Phase value) => switch (value) {
    Idle() => qnt_mbt.ItfVariant('Idle', const qnt_mbt.ItfUnit()),
    InFlight(:final value) => qnt_mbt.ItfVariant(
      'InFlight',
      qnt_mbt.ItfInt(value),
    ),
    Completed(:final value) => qnt_mbt.ItfVariant(
      'Completed',
      qnt_mbt.ItfString(value),
    ),
    Failed(:final value) => qnt_mbt.ItfVariant(
      'Failed',
      qnt_mbt.ItfString(value),
    ),
  };
}
