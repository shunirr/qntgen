// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/parameterized_counter/specs/parameterized_counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: fd571cf681936095c7b566149ce09ba240e9cba8422d33fa906bd94c565b40b6
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

final class ParameterizedCounterState {
  const ParameterizedCounterState({
    required this.total,
    required this.lastDelta,
  });
  final BigInt total;
  final BigInt lastDelta;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParameterizedCounterState &&
          other.total == total &&
          other.lastDelta == lastDelta;
  @override
  int get hashCode => Object.hashAll([total, lastDelta]);
  @override
  String toString() =>
      'ParameterizedCounterState(total: $total, lastDelta: $lastDelta)';
}

sealed class ParameterizedCounterEvent {
  const ParameterizedCounterEvent();
}

final class AddAmount extends ParameterizedCounterEvent {
  const AddAmount({required this.delta});
  final BigInt delta;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AddAmount && other.delta == delta;
  @override
  int get hashCode => Object.hashAll([delta]);
  @override
  String toString() => 'AddAmount(delta: $delta)';
}

final class Reset extends ParameterizedCounterEvent {
  const Reset();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Reset;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Reset()';
}

sealed class ParameterizedCounterTransition {
  const ParameterizedCounterTransition();
}

final class Applied extends ParameterizedCounterTransition {
  const Applied(this.state);
  final ParameterizedCounterState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends ParameterizedCounterTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class ParameterizedCounterMachine {
  const ParameterizedCounterMachine();
  ParameterizedCounterState initial() =>
      ParameterizedCounterState(total: BigInt.zero, lastDelta: BigInt.zero);
  ParameterizedCounterTransition reduce(
    ParameterizedCounterState state,
    ParameterizedCounterEvent event,
  ) {
    switch (event) {
      case AddAmount(delta: final _p0):
        if (!((_p0 > BigInt.zero))) {
          return const Rejected();
        }
        return Applied(
          ParameterizedCounterState(total: (state.total + _p0), lastDelta: _p0),
        );
      case Reset():
        return Applied(
          ParameterizedCounterState(
            total: BigInt.zero,
            lastDelta: state.lastDelta,
          ),
        );
    }
  }
}
