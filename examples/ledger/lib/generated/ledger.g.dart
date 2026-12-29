// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/ledger/specs/ledger.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.2.1
// fingerprint: 44905f98d40a40f1c05de882d515956eb9a84fd93bcd74026222aada25df37da
// ignore_for_file: dead_code, no_leading_underscores_for_local_identifiers

BigInt _qntgenDiv(BigInt left, BigInt right) {
  if (right == BigInt.zero) {
    throw StateError('Quint division by zero');
  }
  return left ~/ right;
}

BigInt _qntgenMod(BigInt left, BigInt right) {
  if (right == BigInt.zero) {
    throw StateError('Quint modulus by zero');
  }
  return left.remainder(right);
}

BigInt _qntgenPow(BigInt base, BigInt exponent) {
  if (exponent < BigInt.zero) {
    throw StateError(
      'Quint exponentiation is undefined for a negative exponent',
    );
  }
  if (base == BigInt.zero && exponent == BigInt.zero) {
    throw StateError('Quint 0^0 is undefined');
  }
  var result = BigInt.one;
  var factor = base;
  var remaining = exponent;
  while (remaining > BigInt.zero) {
    if (remaining.isOdd) {
      result *= factor;
    }
    remaining = remaining ~/ BigInt.from(2);
    if (remaining > BigInt.zero) {
      factor *= factor;
    }
  }
  return result;
}

final class QuintUnit {
  const QuintUnit();
  @override
  bool operator ==(Object other) => other is QuintUnit;
  @override
  int get hashCode => 0;
  @override
  String toString() => '()';
}

sealed class Tier {
  const Tier();
}

final class Basic extends Tier {
  const Basic();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Basic;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Basic()';
}

final class Gold extends Tier {
  const Gold(this.value);
  final BigInt value;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Gold && other.value == value;
  @override
  int get hashCode => Object.hashAll([value]);
  @override
  String toString() => 'Gold(value: $value)';
}

final class Receipt {
  const Receipt({required this.amount, required this.label});
  final BigInt amount;
  final String label;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Receipt && other.amount == amount && other.label == label;
  @override
  int get hashCode => Object.hashAll([amount, label]);
  @override
  String toString() => 'Receipt(amount: $amount, label: $label)';
}

String labelFor(Tier t) => (switch (t) {
  Basic() => "basic",
  Gold(value: final _mv0) => ((_mv0 > BigInt.parse('2')) ? "gold+" : "gold"),
});

BigInt tierScore(Tier t) => (switch (t) {
  Basic() => BigInt.zero,
  Gold(value: final _mv0) => (_mv0 + BigInt.one),
});

bool isPremium(Tier t) => (switch (t) {
  Gold() => true,
  _ => false,
});

final baseChecksum =
    ((_qntgenDiv(BigInt.parse('-7'), BigInt.parse('2')) +
        (_qntgenMod(BigInt.parse('-7'), BigInt.parse('2')) *
            BigInt.parse('10'))) +
    _qntgenPow(BigInt.parse('2'), BigInt.parse('3')));

final class LedgerState {
  const LedgerState({
    required this.credit,
    required this.tier,
    required this.receipts,
    required this.checksum,
    required this.last,
  });
  final BigInt credit;
  final Tier tier;
  final BigInt receipts;
  final BigInt checksum;
  final Receipt last;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LedgerState &&
          other.credit == credit &&
          other.tier == tier &&
          other.receipts == receipts &&
          other.checksum == checksum &&
          other.last == last;
  @override
  int get hashCode => Object.hashAll([credit, tier, receipts, checksum, last]);
  @override
  String toString() =>
      'LedgerState(credit: $credit, tier: $tier, receipts: $receipts, checksum: $checksum, last: $last)';
}

sealed class LedgerEvent {
  const LedgerEvent();
}

final class GuardedApply extends LedgerEvent {
  const GuardedApply({required this.amount});
  final BigInt amount;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GuardedApply && other.amount == amount;
  @override
  int get hashCode => Object.hashAll([amount]);
  @override
  String toString() => 'GuardedApply(amount: $amount)';
}

final class Reset extends LedgerEvent {
  const Reset();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Reset;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Reset()';
}

sealed class LedgerTransition {
  const LedgerTransition();
}

final class Applied extends LedgerTransition {
  const Applied(this.state);
  final LedgerState state;
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Applied && other.state == state;
  @override
  int get hashCode => Object.hashAll([state]);
  @override
  String toString() => 'Applied(state: $state)';
}

final class Rejected extends LedgerTransition {
  const Rejected();
  @override
  bool operator ==(Object other) => identical(this, other) || other is Rejected;
  @override
  int get hashCode => Object.hashAll([]);
  @override
  String toString() => 'Rejected()';
}

final class LedgerMachine {
  const LedgerMachine();
  LedgerState initial() => LedgerState(
    credit: (() {
      final _l0 = BigInt.parse('20');
      return _l0;
    })(),
    tier: (() {
      final _ = BigInt.parse('20');
      return const Basic();
    })(),
    receipts: (() {
      final _ = BigInt.parse('20');
      return BigInt.zero;
    })(),
    checksum: (() {
      final _ = BigInt.parse('20');
      return baseChecksum;
    })(),
    last: (() {
      final _ = BigInt.parse('20');
      return Receipt(amount: BigInt.zero, label: labelFor(const Basic()));
    })(),
  );
  LedgerTransition reduce(LedgerState state, LedgerEvent event) {
    switch (event) {
      case GuardedApply(amount: final _p0):
        if (!((((_p0 > BigInt.zero) && !(isPremium(state.tier))) &&
            (() {
              final _ = (state.credit - _p0);
              return (state.credit >= _p0);
            })()))) {
          return const Rejected();
        }
        return Applied(
          LedgerState(
            receipts: (() {
              final _ = (state.credit - _p0);
              return (state.receipts + BigInt.one);
            })(),
            credit: (() {
              final _l0 = (state.credit - _p0);
              return ((_l0 >= BigInt.parse('10')) ? _l0 : _l0);
            })(),
            tier: (() {
              final _l1 = (state.credit - _p0);
              return ((_l1 >= BigInt.parse('10'))
                  ? Gold(BigInt.parse('3'))
                  : const Basic());
            })(),
            checksum: (() {
              final _l2 = (state.credit - _p0);
              return ((_l2 >= BigInt.parse('10'))
                  ? (((state.checksum + _qntgenDiv(_p0, BigInt.parse('3'))) +
                            _qntgenPow(BigInt.parse('2'), BigInt.parse('2'))) +
                        tierScore(state.tier))
                  : (state.checksum + _qntgenMod(_p0, BigInt.parse('3'))));
            })(),
            last: (() {
              final _l3 = (state.credit - _p0);
              return ((_l3 >= BigInt.parse('10'))
                  ? Receipt(
                      amount: _p0,
                      label: labelFor(Gold(BigInt.parse('3'))),
                    )
                  : Receipt(amount: _p0, label: labelFor(const Basic())));
            })(),
          ),
        );
      case Reset():
        return Applied(
          LedgerState(
            credit: BigInt.parse('20'),
            tier: const Basic(),
            receipts: BigInt.zero,
            checksum: baseChecksum,
            last: Receipt(amount: BigInt.zero, label: labelFor(const Basic())),
          ),
        );
    }
  }
}
