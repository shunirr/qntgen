import 'package:async_request_example/generated/async_request.g.dart';
import 'package:test/test.dart';

void main() {
  group('async_request usage', () {
    const machine = AsyncRequestMachine();

    test('normal flow: StartRequest then matching ReceiveSuccess', () {
      final initial = machine.initial();
      expect(initial.phase, const Idle());
      expect(initial.nextGen, BigInt.one);
      expect(initial.activeGen, BigInt.zero);
      expect(initial.lastResponse, '');

      final startedResult = machine.reduce(initial, const StartRequest());
      expect(startedResult, isA<Applied>());
      final started = (startedResult as Applied).state;
      expect(started.phase, InFlight(BigInt.one));
      expect(started.activeGen, BigInt.one);
      expect(started.nextGen, BigInt.from(2));
      expect(started.lastResponse, '');

      final successResult = machine.reduce(
        started,
        ReceiveSuccess(gen: BigInt.one, body: 'ok1'),
      );
      expect(successResult, isA<Applied>());
      final completed = (successResult as Applied).state;
      expect(completed.phase, const Completed('ok1'));
      expect(completed.activeGen, BigInt.zero);
      expect(completed.nextGen, BigInt.from(2));
      expect(completed.lastResponse, 'ok1');
    });

    test('stale response is discarded as an applied no-op', () {
      final startedResult = machine.reduce(
        machine.initial(),
        const StartRequest(),
      );
      expect(startedResult, isA<Applied>());
      final started = (startedResult as Applied).state;
      expect(started.activeGen, BigInt.one);

      final staleSuccessResult = machine.reduce(
        started,
        ReceiveSuccess(gen: BigInt.from(2), body: 'stale'),
      );
      expect(staleSuccessResult, isA<Applied>());
      expect(staleSuccessResult, isNot(isA<Rejected>()));
      final staleState = (staleSuccessResult as Applied).state;
      expect(staleState, started);
      expect(staleState.phase, InFlight(BigInt.one));
      expect(staleState.activeGen, BigInt.one);
      expect(staleState.nextGen, BigInt.from(2));
      expect(staleState.lastResponse, '');

      final staleFailureResult = machine.reduce(
        staleState,
        ReceiveFailure(gen: BigInt.from(3), err: 'late timeout'),
      );
      expect(staleFailureResult, isA<Applied>());
      expect((staleFailureResult as Applied).state, staleState);
    });

    test('Reset is rejected while a request is active', () {
      final startedResult = machine.reduce(
        machine.initial(),
        const StartRequest(),
      );
      expect(startedResult, isA<Applied>());
      final started = (startedResult as Applied).state;
      expect(machine.reduce(started, const Reset()), isA<Rejected>());

      final successResult = machine.reduce(
        started,
        ReceiveSuccess(gen: BigInt.one, body: 'ok1'),
      );
      expect(successResult, isA<Applied>());
      final completed = (successResult as Applied).state;

      final resetResult = machine.reduce(completed, const Reset());
      expect(resetResult, isA<Applied>());
      final resetState = (resetResult as Applied).state;
      expect(resetState.phase, const Idle());
      expect(resetState.activeGen, BigInt.zero);
      expect(resetState.nextGen, BigInt.from(2));
      expect(resetState.lastResponse, 'ok1');
    });

    test('ReceiveFailure with matching generation transitions to Failed', () {
      final startedResult = machine.reduce(
        machine.initial(),
        const StartRequest(),
      );
      expect(startedResult, isA<Applied>());
      final started = (startedResult as Applied).state;

      final failureResult = machine.reduce(
        started,
        ReceiveFailure(gen: BigInt.one, err: 'timeout'),
      );
      expect(failureResult, isA<Applied>());
      final failed = (failureResult as Applied).state;
      expect(failed.phase, const Failed('timeout'));
      expect(failed.activeGen, BigInt.zero);
      expect(failed.lastResponse, 'timeout');
    });
  });
}
