// GENERATED CODE - DO NOT MODIFY BY HAND.
// mainFile: examples/ledger/specs/ledger.qnt
// quintVersion: 0.35.1
// irVersion: 0.2
// generatorVersion: 0.1.0
// fingerprint: e531f447b28b6674375ce9c9e77309a5eb11351cfb7746257e7b8360225d1499
import 'package:ledger_example/generated/ledger.g.dart';
import 'package:qntgen_mbt/qntgen_mbt.dart' as qnt_mbt;

final class LedgerReplayDriver
    implements qnt_mbt.ReplayDriver<LedgerState, LedgerEvent> {
  const LedgerReplayDriver();
  @override
  String get modelName => 'ledger';
  @override
  Set<String> get stateKeys => const {
    'credit',
    'tier',
    'receipts',
    'checksum',
    'last',
  };
  @override
  LedgerState initial() => const LedgerMachine().initial();
  @override
  LedgerEvent decodeEvent(qnt_mbt.RecordedAction action) {
    switch (action.name) {
      case 'guardedApply':
        return GuardedApply(
          amount: (() {
            if (action.requirePick('amount') case qnt_mbt.ItfInt(
              :final value,
            )) {
              return value;
            }
            throw qnt_mbt.MbtProtocolException('Expected integer.');
          })(),
        );
      case 'reset':
        return const Reset();
      default:
        throw qnt_mbt.MbtProtocolException('Unknown action: ${action.name}');
    }
  }

  @override
  qnt_mbt.ReplayResult<LedgerState> apply(
    LedgerState previous,
    LedgerEvent event,
  ) {
    switch (const LedgerMachine().reduce(previous, event)) {
      case Applied(:final state):
        return qnt_mbt.ReplayApplied(state);
      case Rejected():
        return const qnt_mbt.ReplayRejected();
    }
  }

  @override
  Map<String, qnt_mbt.ItfValue> snapshot(LedgerState actual) => {
    'credit': qnt_mbt.ItfInt(actual.credit),
    'tier': _encodeTier(actual.tier),
    'receipts': qnt_mbt.ItfInt(actual.receipts),
    'checksum': qnt_mbt.ItfInt(actual.checksum),
    'last': _encodeReceipt(actual.last),
  };
  qnt_mbt.ItfValue _encodeTier(Tier value) => switch (value) {
    Basic() => qnt_mbt.ItfVariant('Basic', const qnt_mbt.ItfUnit()),
    Gold(:final value) => qnt_mbt.ItfVariant('Gold', qnt_mbt.ItfInt(value)),
  };
  qnt_mbt.ItfValue _encodeReceipt(Receipt value) => qnt_mbt.ItfRecord({
    'amount': qnt_mbt.ItfInt(value.amount),
    'label': qnt_mbt.ItfString(value.label),
  });
}
