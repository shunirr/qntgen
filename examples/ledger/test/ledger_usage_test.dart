import 'package:ledger_example/generated/ledger.g.dart';
import 'package:test/test.dart';

void main() {
  group('ledger usage', () {
    const machine = LedgerMachine();

    test('initial state uses Quint integer division, remainder, and power', () {
      final initial = machine.initial();
      expect(initial.credit, BigInt.from(20));
      expect(initial.tier, const Basic());
      // (-7 / 2) == -3, (-7 % 2) == -1 (sign of dividend), 2^3 == 8.
      expect(initial.checksum, BigInt.from(-5));
      expect(initial.last, Receipt(amount: BigInt.zero, label: 'basic'));
    });

    test(
      'Gold payload match and conditional update choose the right branch',
      () {
        final initial = machine.initial();
        final result = machine.reduce(
          initial,
          GuardedApply(amount: BigInt.from(4)),
        );
        expect(result, isA<Applied>());
        final next = (result as Applied).state;
        expect(next.credit, BigInt.from(16));
        expect(next.tier, Gold(BigInt.from(3)));
        expect(next.last, Receipt(amount: BigInt.from(4), label: 'gold+'));
        expect(next.receipts, BigInt.one);
        // checksum = -5 + (4 / 3) + 2^2 + tierScore(Basic) = -5 + 1 + 4 + 0 = 0.
        expect(next.checksum, BigInt.zero);
        expect(
          machine.reduce(next, GuardedApply(amount: BigInt.one)),
          isA<Rejected>(),
        );
      },
    );

    test('reset restores the deterministic initial state', () {
      final initial = machine.initial();
      final applied = machine.reduce(initial, GuardedApply(amount: BigInt.one));
      final changed = (applied as Applied).state;
      final reset = machine.reduce(changed, const Reset());
      expect(reset, isA<Applied>());
      expect((reset as Applied).state, initial);
    });
  });
}
