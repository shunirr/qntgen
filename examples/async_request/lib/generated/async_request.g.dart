// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/async_request/specs/async_request.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: ff97ca729d5c259196a489b30123076f3c568a1c46e39990a3d9d91199332a39
// ignore_for_file: dead_code

final class QuintUnit {
  const QuintUnit();
  @override
  bool operator ==(Object other) => other is QuintUnit;
  @override
  int get hashCode => 0;
  @override
  String toString() => '()';
}

sealed class Phase {
  const Phase();
}

final class Idle extends Phase {
  const Idle();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Idle;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Idle()';
}

final class InFlight extends Phase {
  const InFlight(this.value);
  final BigInt value;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is InFlight && other.value == this.value;
  @override
  int get hashCode => Object.hashAll([value]);
  @override
  String toString() => 'InFlight(value: $value)';
}

final class Completed extends Phase {
  const Completed(this.value);
  final String value;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Completed && other.value == this.value;
  @override
  int get hashCode => Object.hashAll([value]);
  @override
  String toString() => 'Completed(value: $value)';
}

final class Failed extends Phase {
  const Failed(this.value);
  final String value;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Failed && other.value == this.value;
  @override
  int get hashCode => Object.hashAll([value]);
  @override
  String toString() => 'Failed(value: $value)';
}

final class AsyncRequestState {
  const AsyncRequestState({
    required this.phase,
    required this.nextGen,
    required this.activeGen,
    required this.lastResponse,
  });
  final Phase phase;
  final BigInt nextGen;
  final BigInt activeGen;
  final String lastResponse;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AsyncRequestState &&
          other.phase == this.phase &&
          other.nextGen == this.nextGen &&
          other.activeGen == this.activeGen &&
          other.lastResponse == this.lastResponse;
  @override
  int get hashCode => Object.hashAll([phase, nextGen, activeGen, lastResponse]);
  @override
  String toString() =>
      'AsyncRequestState(phase: $phase, nextGen: $nextGen, activeGen: $activeGen, lastResponse: $lastResponse)';
}

sealed class AsyncRequestEvent {
  const AsyncRequestEvent();
}

final class StartRequest extends AsyncRequestEvent {
  const StartRequest();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is StartRequest;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'StartRequest()';
}

final class ReceiveSuccess extends AsyncRequestEvent {
  const ReceiveSuccess({required this.gen, required this.body});
  final BigInt gen;
  final String body;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReceiveSuccess &&
          other.gen == this.gen &&
          other.body == this.body;
  @override
  int get hashCode => Object.hashAll([gen, body]);
  @override
  String toString() => 'ReceiveSuccess(gen: $gen, body: $body)';
}

final class ReceiveFailure extends AsyncRequestEvent {
  const ReceiveFailure({required this.gen, required this.err});
  final BigInt gen;
  final String err;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReceiveFailure && other.gen == this.gen && other.err == this.err;
  @override
  int get hashCode => Object.hashAll([gen, err]);
  @override
  String toString() => 'ReceiveFailure(gen: $gen, err: $err)';
}

final class Reset extends AsyncRequestEvent {
  const Reset();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Reset;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Reset()';
}

sealed class AsyncRequestTransition {
  const AsyncRequestTransition();
}

final class Applied extends AsyncRequestTransition {
  const Applied(this.state);
  final AsyncRequestState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == this.state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends AsyncRequestTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class AsyncRequestMachine {
  const AsyncRequestMachine();
  AsyncRequestState initial() => AsyncRequestState(
    phase: const Idle(),
    nextGen: BigInt.one,
    activeGen: BigInt.zero,
    lastResponse: "",
  );
  AsyncRequestTransition reduce(
    AsyncRequestState state,
    AsyncRequestEvent event,
  ) {
    switch (event) {
      case StartRequest():
        if (!((state.activeGen == BigInt.zero))) {
          return const Rejected();
        }
        return Applied(
          AsyncRequestState(
            activeGen: state.nextGen,
            nextGen: (state.nextGen + BigInt.one),
            phase: InFlight(state.nextGen),
            lastResponse: state.lastResponse,
          ),
        );
      case ReceiveSuccess(gen: final _p0, body: final _p1):
        if (!((state.activeGen != BigInt.zero))) {
          return const Rejected();
        }
        return Applied(
          AsyncRequestState(
            phase: ((_p0 == state.activeGen) ? Completed(_p1) : state.phase),
            activeGen: ((_p0 == state.activeGen)
                ? BigInt.zero
                : state.activeGen),
            nextGen: state.nextGen,
            lastResponse: ((_p0 == state.activeGen) ? _p1 : state.lastResponse),
          ),
        );
      case ReceiveFailure(gen: final _p0, err: final _p1):
        if (!((state.activeGen != BigInt.zero))) {
          return const Rejected();
        }
        return Applied(
          AsyncRequestState(
            phase: ((_p0 == state.activeGen) ? Failed(_p1) : state.phase),
            activeGen: ((_p0 == state.activeGen)
                ? BigInt.zero
                : state.activeGen),
            nextGen: state.nextGen,
            lastResponse: ((_p0 == state.activeGen) ? _p1 : state.lastResponse),
          ),
        );
      case Reset():
        if (!((state.activeGen == BigInt.zero))) {
          return const Rejected();
        }
        return Applied(
          AsyncRequestState(
            phase: const Idle(),
            activeGen: BigInt.zero,
            nextGen: state.nextGen,
            lastResponse: state.lastResponse,
          ),
        );
    }
  }
}
