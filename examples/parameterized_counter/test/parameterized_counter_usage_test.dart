import 'package:parameterized_counter_example/generated/parameterized_counter.g.dart';
import 'package:test/test.dart';

void main() {
  group('parameterized_counter usage', () {
    const machine = ParameterizedCounterMachine();

    test('AddAmount preserves arbitrary-precision arithmetic', () {
      final initial = machine.initial();
      final big = BigInt.parse('100000000000000000000');

      final firstResult = machine.reduce(initial, AddAmount(delta: big));
      expect(firstResult, isA<Applied>());
      final first = (firstResult as Applied).state;
      expect(first.total, big);
      expect(first.lastDelta, big);

      final secondResult = machine.reduce(first, AddAmount(delta: big));
      expect(secondResult, isA<Applied>());
      final second = (secondResult as Applied).state;
      expect(second.total, BigInt.parse('200000000000000000000'));
      expect(second.lastDelta, big);
    });

    test('AddAmount rejects zero delta', () {
      final initial = machine.initial();
      final result = machine.reduce(initial, AddAmount(delta: BigInt.zero));
      expect(result, isA<Rejected>());
    });

    test('Reset clears total and preserves lastDelta', () {
      final initial = machine.initial();
      final added =
          (machine.reduce(initial, AddAmount(delta: BigInt.from(2))) as Applied)
              .state;
      final resetResult = machine.reduce(added, const Reset());
      expect(resetResult, isA<Applied>());
      final resetState = (resetResult as Applied).state;
      expect(resetState.total, BigInt.zero);
      expect(resetState.lastDelta, BigInt.from(2));
    });
  });
}
