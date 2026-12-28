import 'package:test/test.dart';
import 'package:turnstile_example/generated/turnstile.g.dart';

void main() {
  group('turnstile usage', () {
    const machine = TurnstileMachine();

    test('Push is Rejected while locked, Noop is Applied with same state', () {
      final initial = machine.initial();
      expect(initial.locked, isTrue);
      expect(initial.coins, BigInt.zero);

      final pushWhenLocked = machine.reduce(initial, const Push());
      expect(pushWhenLocked, isA<Rejected>());
      expect(pushWhenLocked, isNot(isA<Applied>()));

      final noopResult = machine.reduce(initial, const Noop());
      expect(noopResult, isA<Applied>());
      expect(noopResult, isNot(isA<Rejected>()));
      final noopState = (noopResult as Applied).state;
      expect(noopState, initial);
    });

    test('coin unlocks and push locks again while preserving coin count', () {
      final initial = machine.initial();
      final coinResult = machine.reduce(initial, const Coin());
      expect(coinResult, isA<Applied>());
      final unlocked = (coinResult as Applied).state;
      expect(unlocked.locked, isFalse);
      expect(unlocked.coins, BigInt.one);

      final pushResult = machine.reduce(unlocked, const Push());
      expect(pushResult, isA<Applied>());
      final locked = (pushResult as Applied).state;
      expect(locked.locked, isTrue);
      expect(locked.coins, BigInt.one);
    });
  });
}
