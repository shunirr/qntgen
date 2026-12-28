// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/counter/specs/counter.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: 397985385f51e37925d23f6928a8dcdbcbf62cfadceefc77ac3ad78d29ab44ee
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

final class CounterState {
  const CounterState({required this.count});
  final BigInt count;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CounterState && other.count == count;
  @override
  int get hashCode => Object.hashAll([count]);
  @override
  String toString() => 'CounterState(count: $count)';
}

sealed class CounterEvent {
  const CounterEvent();
}

final class Increment extends CounterEvent {
  const Increment();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Increment;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Increment()';
}

final class Reset extends CounterEvent {
  const Reset();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Reset;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Reset()';
}

sealed class CounterTransition {
  const CounterTransition();
}

final class Applied extends CounterTransition {
  const Applied(this.state);
  final CounterState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends CounterTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class CounterMachine {
  const CounterMachine();
  CounterState initial() => CounterState(count: BigInt.zero);
  CounterTransition reduce(CounterState state, CounterEvent event) {
    switch (event) {
      case Increment():
        return Applied(CounterState(count: (state.count + BigInt.one)));
      case Reset():
        return Applied(CounterState(count: BigInt.zero));
    }
  }
}
