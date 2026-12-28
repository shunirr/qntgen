// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/turnstile/specs/turnstile.qnt
// quintVersion: 0.35.1
// irVersion: 0.1
// generatorVersion: 0.1.0
// fingerprint: c5974ed49d72d4d5d01180aef5d7e36711cc40fe962f70bc961d12b5994606f1
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

final class TurnstileState {
  const TurnstileState({required this.locked, required this.coins});
  final bool locked;
  final BigInt coins;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TurnstileState && other.locked == locked && other.coins == coins;
  @override
  int get hashCode => Object.hashAll([locked, coins]);
  @override
  String toString() => 'TurnstileState(locked: $locked, coins: $coins)';
}

sealed class TurnstileEvent {
  const TurnstileEvent();
}

final class Coin extends TurnstileEvent {
  const Coin();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Coin;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Coin()';
}

final class Push extends TurnstileEvent {
  const Push();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Push;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Push()';
}

final class Noop extends TurnstileEvent {
  const Noop();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Noop;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Noop()';
}

sealed class TurnstileTransition {
  const TurnstileTransition();
}

final class Applied extends TurnstileTransition {
  const Applied(this.state);
  final TurnstileState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends TurnstileTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class TurnstileMachine {
  const TurnstileMachine();
  TurnstileState initial() => TurnstileState(locked: true, coins: BigInt.zero);
  TurnstileTransition reduce(TurnstileState state, TurnstileEvent event) {
    switch (event) {
      case Coin():
        return Applied(
          TurnstileState(locked: false, coins: (state.coins + BigInt.one)),
        );
      case Push():
        if (!(!(state.locked))) {
          return const Rejected();
        }
        return Applied(TurnstileState(locked: true, coins: state.coins));
      case Noop():
        return Applied(
          TurnstileState(locked: state.locked, coins: state.coins),
        );
    }
  }
}
