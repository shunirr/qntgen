import 'package:qntgen_formal_specs/generated/mbt_replay_protocol.g.dart';
import 'package:test/test.dart';

void main() {
  const machine = MbtReplayProtocolMachine();

  test('a matching increment and reset can pass with zero mismatches', () {
    var state = machine.initial();
    state = _apply(machine, state, BeginCampaign(nTraces: BigInt.one));
    state = _apply(machine, state, const InitTrace(initMatches: true));
    state = _apply(
      machine,
      state,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: true,
        implDelta: BigInt.one,
        oracleDelta: BigInt.one,
      ),
    );
    state = _apply(
      machine,
      state,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: true,
        implDelta: -BigInt.one,
        oracleDelta: -BigInt.one,
      ),
    );
    state = _apply(machine, state, const FinishTrace());
    state = _apply(machine, state, const FinalizeCampaign());

    expect(state.phase, isA<Passed>());
    expect(state.mismatches, BigInt.zero);
    expect(state.stepsReplayed, BigInt.from(2));
    expect(state.coveredIncrement, isTrue);
    expect(state.coveredReset, isTrue);
  });

  test('a campaign with a mismatch cannot reach Passed', () {
    var state = machine.initial();
    state = _apply(machine, state, BeginCampaign(nTraces: BigInt.one));
    state = _apply(machine, state, const InitTrace(initMatches: false));
    state = _apply(
      machine,
      state,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: true,
        implDelta: BigInt.one,
        oracleDelta: BigInt.one,
      ),
    );
    state = _apply(
      machine,
      state,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: true,
        implDelta: -BigInt.one,
        oracleDelta: -BigInt.one,
      ),
    );
    state = _apply(machine, state, const FinishTrace());
    state = _apply(machine, state, const FinalizeCampaign());

    expect(state.phase, isA<Failed>());
    expect(state.phase, isNot(isA<Passed>()));
    expect(state.mismatches, greaterThan(BigInt.zero));
  });

  test('a rejected implementation step differs from an applied no-op', () {
    var state = machine.initial();
    state = _apply(machine, state, BeginCampaign(nTraces: BigInt.one));
    state = _apply(machine, state, const InitTrace(initMatches: true));
    final ready = state;

    final rejected = machine.reduce(
      state,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: false,
        implDelta: BigInt.zero,
        oracleDelta: BigInt.one,
      ),
    );
    expect(rejected, isA<Applied>());
    state = (rejected as Applied).state;
    expect(state.lastOutcome, isA<OutcomeRejected>());
    expect(state.mismatches, BigInt.one);
    expect(state.stepsReplayed, BigInt.zero);
    expect(state.oracleCount, BigInt.one);
    expect(state.implCount, BigInt.zero);

    final noOp = machine.reduce(
      ready,
      ReplayStep(
        oracleAccepted: true,
        guardHolds: true,
        implDelta: BigInt.zero,
        oracleDelta: BigInt.zero,
      ),
    );
    expect(noOp, isA<Applied>());
    state = (noOp as Applied).state;
    expect(state.lastOutcome, isA<OutcomeApplied>());
    expect(state.mismatches, BigInt.zero);
    expect(state.stepsReplayed, BigInt.one);
    expect(state.oracleCount, BigInt.zero);
    expect(state.implCount, BigInt.zero);
  });

  test('events with a false protocol guard are rejected without mutation', () {
    final initial = machine.initial();
    final transition = machine.reduce(initial, const FinalizeCampaign());

    expect(transition, isA<Rejected>());
    expect(initial.phase, isA<Idle>());
    expect(initial.mismatches, BigInt.zero);
  });
}

MbtReplayProtocolState _apply(
  MbtReplayProtocolMachine machine,
  MbtReplayProtocolState state,
  MbtReplayProtocolEvent event,
) {
  final transition = machine.reduce(state, event);
  expect(transition, isA<Applied>());
  return (transition as Applied).state;
}
