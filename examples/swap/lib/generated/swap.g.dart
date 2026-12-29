// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/swap/specs/swap.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.0
// fingerprint: 308eb92deafd515b9a2fdf25366cd6b688a62e64621fa77d981d7448806a80ca
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

final class SwapState {
  const SwapState({required this.left, required this.right});
  final BigInt left;
  final BigInt right;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SwapState && other.left == left && other.right == right;
  @override
  int get hashCode => Object.hashAll([left, right]);
  @override
  String toString() => 'SwapState(left: $left, right: $right)';
}

sealed class SwapEvent {
  const SwapEvent();
}

final class SwapValues extends SwapEvent {
  const SwapValues();
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SwapValues;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'SwapValues()';
}

final class BumpLeft extends SwapEvent {
  const BumpLeft({required this.delta});
  final BigInt delta;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is BumpLeft && other.delta == delta;
  @override
  int get hashCode => Object.hashAll([delta]);
  @override
  String toString() => 'BumpLeft(delta: $delta)';
}

sealed class SwapTransition {
  const SwapTransition();
}

final class Applied extends SwapTransition {
  const Applied(this.state);
  final SwapState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends SwapTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class SwapMachine {
  const SwapMachine();
  SwapState initial() => SwapState(left: BigInt.one, right: BigInt.parse('2'));
  SwapTransition reduce(SwapState state, SwapEvent event) {
    switch (event) {
      case SwapValues():
        return Applied(SwapState(left: state.right, right: state.left));
      case BumpLeft(delta: final _p0):
        if (!((_p0 > BigInt.zero))) {
          return const Rejected();
        }
        return Applied(SwapState(left: (state.left + _p0), right: state.right));
    }
  }
}
