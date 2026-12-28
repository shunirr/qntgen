import 'package:swap_example/generated/swap.g.dart';
import 'package:test/test.dart';

void main() {
  group('swap usage', () {
    const machine = SwapMachine();

    test('SwapValues swaps simultaneously without aliasing', () {
      final initial = machine.initial();
      expect(initial.left, BigInt.one);
      expect(initial.right, BigInt.from(2));

      final result = machine.reduce(initial, const SwapValues());
      expect(result, isA<Applied>());
      final swapped = (result as Applied).state;
      // Simultaneous update produces (2, 1), never aliased (2, 2).
      expect(swapped, SwapState(left: BigInt.from(2), right: BigInt.one));
      expect(swapped.left, BigInt.from(2));
      expect(swapped.right, BigInt.one);
      expect(swapped.left == swapped.right, isFalse);
    });

    test('BumpLeft adds positive delta and rejects non-positive delta', () {
      final initial = machine.initial();
      final bumpedResult = machine.reduce(
        initial,
        BumpLeft(delta: BigInt.from(3)),
      );
      expect(bumpedResult, isA<Applied>());
      final bumped = (bumpedResult as Applied).state;
      expect(bumped, SwapState(left: BigInt.from(4), right: BigInt.from(2)));

      expect(
        machine.reduce(initial, BumpLeft(delta: BigInt.zero)),
        isA<Rejected>(),
      );
      expect(
        machine.reduce(initial, BumpLeft(delta: BigInt.from(-1))),
        isA<Rejected>(),
      );
    });
  });
}
