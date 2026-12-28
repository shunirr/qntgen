// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/async_request/specs/async_request.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: ff97ca729d5c259196a489b30123076f3c568a1c46e39990a3d9d91199332a39
import 'package:async_request_example/generated/async_request.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart';

final class AsyncRequestReplayDriver
    implements ReplayDriver<AsyncRequestState, AsyncRequestEvent> {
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
  AsyncRequestEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'startRequest':
        return const StartRequest();
      case 'receiveSuccess':
        return ReceiveSuccess(
          gen: (() {
            if (action.requirePick('g') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
          body: (() {
            if (action.requirePick('b') case ItfString(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected string.');
          })(),
        );
      case 'receiveFailure':
        return ReceiveFailure(
          gen: (() {
            if (action.requirePick('g') case ItfInt(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected integer.');
          })(),
          err: (() {
            if (action.requirePick('e') case ItfString(:final value)) {
              return value;
            }
            throw MbtProtocolException('Expected string.');
          })(),
        );
      case 'reset':
        return const Reset();
      default:
        throw MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  ReplayResult<AsyncRequestState> apply(
    AsyncRequestState previous,
    AsyncRequestEvent event,
  ) {
    switch (const AsyncRequestMachine().reduce(previous, event)) {
      case Applied(:final state):
        return ReplayApplied(state);
      case Rejected():
        return const ReplayRejected();
    }
  }

  @override
  Map<String, ItfValue> snapshot(AsyncRequestState actual) => {
    'phase': switch (actual.phase) {
      Idle() => ItfVariant('Idle', const ItfUnit()),
      InFlight(:final value) => ItfVariant('InFlight', ItfInt(value)),
      Completed(:final value) => ItfVariant('Completed', ItfString(value)),
      Failed(:final value) => ItfVariant('Failed', ItfString(value)),
    },
    'nextGen': ItfInt(actual.nextGen),
    'activeGen': ItfInt(actual.activeGen),
    'lastResponse': ItfString(actual.lastResponse),
  };
}
