import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:qntgen_mbt/qntgen_mbt.dart';
import 'package:test/test.dart';

import 'test_support.dart';

/// Hand-written driver for the counter model (mirror of the Quint semantics).
final class CounterDriver implements ReplayDriver<CounterState, CounterEvent> {
  final BigInt initialCount;
  final BigInt incrementDelta;
  final Set<String> rejectActions;
  final bool dropCountFromSnapshot;
  final bool addExtraSnapshotKey;
  final bool throwOnInitial;
  int initialCalls = 0;
  int decodeCalls = 0;
  int applyCalls = 0;

  CounterDriver({
    BigInt? initialCount,
    BigInt? incrementDelta,
    this.rejectActions = const {},
    this.dropCountFromSnapshot = false,
    this.addExtraSnapshotKey = false,
    this.throwOnInitial = false,
  }) : initialCount = initialCount ?? BigInt.zero,
       incrementDelta = incrementDelta ?? BigInt.one;

  @override
  String get modelName => 'counter';

  @override
  Set<String> get stateKeys => {'count'};

  @override
  CounterState initial() {
    initialCalls++;
    if (throwOnInitial) {
      throw Exception('boom: cannot build the initial state');
    }
    return CounterState(initialCount);
  }

  @override
  CounterEvent decodeEvent(RecordedAction action) {
    decodeCalls++;
    switch (action.name) {
      case 'increment':
        return const Increment();
      case 'reset':
        return const Reset();
      default:
        throw MbtProtocolException(
          'unknown action "${action.name}" for model counter',
        );
    }
  }

  @override
  ReplayResult<CounterState> apply(CounterState previous, CounterEvent event) {
    applyCalls++;
    if (event is Increment) {
      if (rejectActions.contains('increment')) {
        return const ReplayRejected();
      }
      return ReplayApplied(CounterState(previous.count + incrementDelta));
    }
    // Remaining sealed case: Reset.
    if (rejectActions.contains('reset')) {
      return const ReplayRejected();
    }
    return ReplayApplied(CounterState(BigInt.zero));
  }

  @override
  Map<String, ItfValue> snapshot(CounterState actual) {
    final map = <String, ItfValue>{};
    if (!dropCountFromSnapshot) {
      map['count'] = ItfInt(actual.count);
    }
    if (addExtraSnapshotKey) {
      map['oops'] = ItfBool(true);
    }
    return map;
  }
}

final class CounterState {
  final BigInt count;

  const CounterState(this.count);
}

sealed class CounterEvent {
  const CounterEvent();
}

final class Increment extends CounterEvent {
  const Increment();
}

final class Reset extends CounterEvent {
  const Reset();
}

/// Hand-written driver for the parameterized counter model.
final class ParamDriver implements ReplayDriver<ParamState, ParamEvent> {
  @override
  String get modelName => 'param_test';

  @override
  Set<String> get stateKeys => {'lastDelta', 'total'};

  @override
  ParamState initial() => ParamState(BigInt.zero, BigInt.zero);

  @override
  ParamEvent decodeEvent(RecordedAction action) {
    switch (action.name) {
      case 'reset':
        return const ResetParam();
      case 'addAmount':
        final pick = action.requirePick('d');
        if (pick is ItfInt) {
          return AddAmount(pick.value);
        }
        throw MbtProtocolException(
          'nondet pick "d" of action "addAmount" must be an int, '
          'got ${pick.format()}',
        );
      default:
        throw MbtProtocolException(
          'unknown action "${action.name}" for model param_test',
        );
    }
  }

  @override
  ReplayResult<ParamState> apply(ParamState previous, ParamEvent event) {
    switch (event) {
      case ResetParam():
        // reset ignores the outer nondet binding and keeps lastDelta.
        return ReplayApplied(ParamState(previous.lastDelta, BigInt.zero));
      case AddAmount(d: final amount):
        return ReplayApplied(ParamState(amount, previous.total + amount));
    }
  }

  @override
  Map<String, ItfValue> snapshot(ParamState actual) => {
    'lastDelta': ItfInt(actual.lastDelta),
    'total': ItfInt(actual.total),
  };
}

final class ParamState {
  final BigInt lastDelta;
  final BigInt total;

  const ParamState(this.lastDelta, this.total);
}

sealed class ParamEvent {
  const ParamEvent();
}

final class ResetParam extends ParamEvent {
  const ResetParam();
}

final class AddAmount extends ParamEvent {
  final BigInt d;

  const AddAmount(this.d);
}

NamedTrace counterFixture() =>
    NamedTrace('counter_0.itf.json', decodePhase0Fixture('counter_0.itf.json'));

ItfState handState(
  int index,
  String action,
  Map<String, ItfValue> fields, {
  Map<String, ItfOption> picks = const {},
}) {
  return ItfState(
    index: index,
    actionTaken: action,
    nondetPicks: picks,
    fields: fields,
  );
}

MbtRunSummary replayHand(
  List<ItfState> states, {
  CounterDriver? driver,
  String? seed,
}) {
  final trace = ItfTrace(meta: const {}, vars: const ['count'], states: states);
  return const MbtRunner().replayTraces(
    [NamedTrace('hand.itf.json', trace)],
    driver ?? CounterDriver(),
    seed: seed,
  );
}

void main() {
  group('replay real phase 0 traces', () {
    test('counter_0 replays fully', () {
      final summary = const MbtRunner().replayTraces([
        counterFixture(),
      ], CounterDriver());
      expect(summary.ok, isTrue);
      expect(summary.tracesRun, 1);
      expect(summary.stepsReplayed, 10);
      expect(summary.actionCounts, {'init': 1, 'increment': 1, 'reset': 9});
      expect(summary.mismatches, isEmpty);
      expect(summary.missingActions, isEmpty);
      expect(summary.stepsRequiredButNone, isFalse);
    });

    test('counter_0 passes expectMbtConformance with coverage', () {
      final summary = expectMbtConformance(
        [counterFixture()],
        CounterDriver(),
        expectedActions: {'increment', 'reset'},
        requireCoverage: true,
        requireSteps: true,
      );
      expect(summary.ok, isTrue);
    });

    test('param_0 replays with nondet picks', () {
      final summary = const MbtRunner().replayTraces(
        [
          NamedTrace(
            'param_0.itf.json',
            decodePhase0Fixture('param_0.itf.json'),
          ),
        ],
        ParamDriver(),
        expectedActions: {'addAmount', 'reset'},
        requireCoverage: true,
      );
      expect(summary.ok, isTrue);
      expect(summary.tracesRun, 1);
      expect(summary.stepsReplayed, 10);
      expect(summary.actionCounts, {'init': 1, 'addAmount': 5, 'reset': 5});
    });

    test('replayDirectory runs every trace in a directory', () {
      final dir = tempTraceDirectory();
      final raw = File(
        p.join(phase0FixtureDir, 'counter_0.itf.json'),
      ).readAsStringSync();
      File(p.join(dir.path, 'b_0.itf.json')).writeAsStringSync(raw);
      File(p.join(dir.path, 'a_0.itf.json')).writeAsStringSync(raw);
      final summary = const MbtRunner().replayDirectory(dir, CounterDriver());
      expect(summary.ok, isTrue);
      expect(summary.tracesRun, 2);
      expect(summary.stepsReplayed, 20);
    });

    test('replayDirectory processes files in path order', () {
      final dir = tempTraceDirectory();
      final broken = jsonEncode(
        traceJson(
          states: [
            stateJson(0, 'init', {
              'count': {'#bigint': '999'},
            }),
          ],
        ),
      );
      File(p.join(dir.path, 'b_0.itf.json')).writeAsStringSync(broken);
      File(p.join(dir.path, 'a_0.itf.json')).writeAsStringSync(broken);
      final summary = const MbtRunner().replayDirectory(dir, CounterDriver());
      expect(summary.mismatches, hasLength(2));
      expect(summary.mismatches[0].trace, 'a_0.itf.json');
      expect(summary.mismatches[1].trace, 'b_0.itf.json');
    });
  });

  group('coverage and step requirements', () {
    test('missing action coverage fails', () {
      final summary = const MbtRunner().replayTraces(
        [counterFixture()],
        CounterDriver(),
        expectedActions: {'increment', 'reset', 'divide'},
        requireCoverage: true,
      );
      expect(summary.ok, isFalse);
      expect(summary.missingActions, ['divide']);
      expect(
        () => expectMbtConformance(
          [counterFixture()],
          CounterDriver(),
          expectedActions: {'divide'},
          requireCoverage: true,
        ),
        throwsA(isA<MbtFailureException>()),
      );
    });

    test('coverage is informational without requireCoverage', () {
      final summary = const MbtRunner().replayTraces(
        [counterFixture()],
        CounterDriver(),
        expectedActions: {'divide'},
        requireCoverage: false,
      );
      expect(summary.ok, isTrue);
      expect(summary.missingActions, isEmpty);
    });

    test('an init-only trace fails when steps are required', () {
      final initOnly = ItfTrace(
        meta: const {},
        vars: const ['count'],
        states: [
          handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
        ],
      );
      final required = const MbtRunner().replayTraces(
        [NamedTrace('init_only', initOnly)],
        CounterDriver(),
        requireSteps: true,
      );
      expect(required.ok, isFalse);
      expect(required.stepsRequiredButNone, isTrue);
      expect(required.stepsReplayed, 0);
      expect(
        required.format(),
        contains('0 steps were replayed although steps are required'),
      );

      final optional = const MbtRunner().replayTraces([
        NamedTrace('init_only', initOnly),
      ], CounterDriver());
      expect(optional.ok, isTrue);
    });
  });

  group('mismatch detection', () {
    test('init mismatch reports the field diff', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.from(999))}),
      ]);
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.model, 'counter');
      expect(mismatch.trace, 'hand.itf.json');
      expect(mismatch.step, 0);
      expect(mismatch.action, 'init');
      expect(mismatch.inputs, isEmpty);
      expect(mismatch.field, 'count');
      expect(mismatch.expected, '999');
      expect(mismatch.actual, '0');
      expect(mismatch.seed, isNull);
      expect(summary.format(), contains('Conformance mismatch'));
    });

    test('step mismatch reports the field diff', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
        handState(1, 'increment', {'count': ItfInt(BigInt.one)}),
      ], driver: CounterDriver(incrementDelta: BigInt.two));
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.step, 1);
      expect(mismatch.action, 'increment');
      expect(mismatch.field, 'count');
      expect(mismatch.expected, '1');
      expect(mismatch.actual, '2');
      expect(summary.stepsReplayed, 0);
    });

    test('ReplayRejected on a Quint-accepted step is a mismatch', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
        handState(1, 'increment', {'count': ItfInt(BigInt.one)}),
      ], driver: CounterDriver(rejectActions: {'increment'}));
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.step, 1);
      expect(mismatch.action, 'increment');
      expect(mismatch.field, isNull);
      expect(mismatch.expected, contains('Applied'));
      expect(mismatch.actual, 'Rejected');
    });

    test('a missing required nondet pick fails the step', () {
      final trace = ItfTrace(
        meta: const {},
        vars: const ['lastDelta', 'total'],
        states: [
          ItfState(
            index: 0,
            actionTaken: 'init',
            nondetPicks: {'d': const ItfNone()},
            fields: {
              'lastDelta': ItfInt(BigInt.zero),
              'total': ItfInt(BigInt.zero),
            },
          ),
          // addAmount requires pick "d" but records none.
          ItfState(
            index: 1,
            actionTaken: 'addAmount',
            fields: {
              'lastDelta': ItfInt(BigInt.one),
              'total': ItfInt(BigInt.one),
            },
          ),
        ],
      );
      final summary = const MbtRunner().replayTraces([
        NamedTrace('missing_pick', trace),
      ], ParamDriver());
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.step, 1);
      expect(mismatch.action, 'addAmount');
      expect(mismatch.field, 'd');
      expect(mismatch.expected, 'Some pick for input "d"');
      expect(mismatch.actual, contains('missing or None'));
    });

    test('a trace state missing a declared field is a mismatch', () {
      final summary = replayHand([handState(0, 'init', const {})]);
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.field, 'count');
      expect(mismatch.expected, contains('state field declared by the model'));
      expect(mismatch.actual, contains('missing from the trace state'));
    });

    test('a trace state with an extra unknown field is a mismatch', () {
      final summary = replayHand([
        handState(0, 'init', {
          'count': ItfInt(BigInt.zero),
          'oops': ItfBool(true),
        }),
      ]);
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.field, 'oops');
      expect(mismatch.expected, contains('no such state key declared'));
      expect(mismatch.actual, contains('unexpected field in the trace state'));
    });

    test('a snapshot missing a key is a mismatch', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
      ], driver: CounterDriver(dropCountFromSnapshot: true));
      expect(summary.ok, isFalse);
      expect(
        summary.mismatches.single.actual,
        contains('missing from the implementation snapshot'),
      );
    });

    test('a snapshot with an extra unknown key is a mismatch', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
      ], driver: CounterDriver(addExtraSnapshotKey: true));
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.field, 'oops');
      expect(
        mismatch.actual,
        contains('unexpected field in the implementation snapshot'),
      );
    });

    test('an unknown action is a protocol failure', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
        handState(1, 'divide', {'count': ItfInt(BigInt.one)}),
      ]);
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.step, 1);
      expect(mismatch.action, 'divide');
      expect(mismatch.field, isNull);
      expect(mismatch.actual, contains('unknown action "divide"'));
    });

    test('a throwing driver.initial() is reported, not propagated', () {
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
      ], driver: CounterDriver(throwOnInitial: true));
      expect(summary.ok, isFalse);
      final mismatch = summary.mismatches.single;
      expect(mismatch.step, 0);
      expect(mismatch.actual, contains('boom'));
    });

    test('a failed trace aborts its remaining steps', () {
      final driver = CounterDriver(incrementDelta: BigInt.two);
      final summary = replayHand([
        handState(0, 'init', {'count': ItfInt(BigInt.zero)}),
        handState(1, 'increment', {'count': ItfInt(BigInt.one)}),
        handState(2, 'reset', {'count': ItfInt(BigInt.zero)}),
      ], driver: driver);
      expect(summary.ok, isFalse);
      expect(summary.mismatches, hasLength(1));
      expect(summary.stepsReplayed, 0);
      expect(driver.applyCalls, 1);
    });

    test('traces are initialized independently', () {
      final driver = CounterDriver();
      final trace = counterFixture();
      const MbtRunner().replayTraces([trace, trace], driver);
      expect(driver.initialCalls, 2);
      // 10 recorded transitions per trace, replayed twice.
      expect(driver.decodeCalls, 20);
      expect(driver.applyCalls, 20);
    });

    test('the seed comes from "#meta" or the runner argument', () {
      final seeded = ItfTrace(
        meta: {'format': 'ITF', 'seed': '0x42'},
        vars: const ['count'],
        states: [
          handState(0, 'init', {'count': ItfInt(BigInt.from(9))}),
        ],
      );
      final fromMeta = const MbtRunner().replayTraces([
        NamedTrace('meta_seed', seeded),
      ], CounterDriver());
      expect(fromMeta.mismatches.single.seed, '0x42');

      final unseeded = ItfTrace(
        meta: const {},
        vars: const ['count'],
        states: [
          handState(0, 'init', {'count': ItfInt(BigInt.from(9))}),
        ],
      );
      final fromArgument = const MbtRunner().replayTraces(
        [NamedTrace('arg_seed', unseeded)],
        CounterDriver(),
        seed: '0x7',
      );
      expect(fromArgument.mismatches.single.seed, '0x7');
    });

    test('rejects forged states[0] whose actionTaken is not init', () {
      final forged = ItfTrace(
        meta: const {},
        vars: const ['count'],
        states: [
          handState(0, 'increment', {'count': ItfInt(BigInt.zero)}),
        ],
      );
      final summary = const MbtRunner().replayTraces(
        [NamedTrace('forged', forged)],
        CounterDriver(),
        expectedActions: const {'increment'},
        requireCoverage: true,
      );
      expect(summary.ok, isFalse);
      expect(summary.mismatches, hasLength(1));
      expect(summary.actionCounts['increment'] ?? 0, 0);
      expect(summary.missingActions, ['increment']);
    });

    test(
      'throws ArgumentError when requireCoverage is true without expectedActions',
      () {
        expect(
          () => const MbtRunner().replayTraces(
            [counterFixture()],
            CounterDriver(),
            requireCoverage: true,
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('RecordedAction', () {
    test('requirePick returns recorded Some values', () {
      final action = RecordedAction('go', {'n': ItfInt(BigInt.one)});
      expect(action.name, 'go');
      expect(action.nondetPicks, {'n': ItfInt(BigInt.one)});
      expect(action.requirePick('n'), ItfInt(BigInt.one));
    });

    test('requirePick throws for missing or None picks', () {
      final action = RecordedAction('go', const {});
      try {
        action.requirePick('n');
        fail('requirePick must throw');
      } on MbtProtocolException catch (error) {
        expect(error.pickKey, 'n');
        expect(error.message, contains('missing or None'));
      }
    });

    test('nondetPicks is an unmodifiable defensive copy', () {
      final input = <String, ItfValue>{'n': ItfInt(BigInt.one)};
      final action = RecordedAction('go', input);
      input['m'] = ItfBool(true);
      expect(action.nondetPicks.containsKey('m'), isFalse);
      expect(() {
        action.nondetPicks['x'] = ItfBool(true);
      }, throwsUnsupportedError);
    });
  });

  group('replayDirectory failure modes', () {
    test('an empty trace directory fails', () {
      final dir = tempTraceDirectory();
      expect(
        () => const MbtRunner().replayDirectory(dir, CounterDriver()),
        throwsA(isA<MbtFailureException>()),
      );
    });

    test('a missing trace directory fails', () {
      final dir = tempTraceDirectory();
      expect(
        () => const MbtRunner().replayDirectory(
          Directory(p.join(dir.path, 'nope')),
          CounterDriver(),
        ),
        throwsA(isA<MbtFailureException>()),
      );
    });

    test('a directory without .itf.json files fails', () {
      final dir = tempTraceDirectory();
      File(p.join(dir.path, 'notes.txt')).writeAsStringSync('hello');
      expect(
        () => const MbtRunner().replayDirectory(dir, CounterDriver()),
        throwsA(isA<MbtFailureException>()),
      );
    });

    test('a corrupt trace file fails with ItfDecodeException', () {
      final dir = tempTraceDirectory();
      File(p.join(dir.path, 'broken.itf.json')).writeAsStringSync('{oops');
      expect(
        () => const MbtRunner().replayDirectory(dir, CounterDriver()),
        throwsA(isA<ItfDecodeException>()),
      );
    });

    test('a structurally invalid trace file fails', () {
      final dir = tempTraceDirectory();
      File(
        p.join(dir.path, 'empty.itf.json'),
      ).writeAsStringSync(jsonEncode(traceJson(states: [])));
      expect(
        () => const MbtRunner().replayDirectory(dir, CounterDriver()),
        throwsA(isA<ItfDecodeException>()),
      );
      expect(
        () => const MbtRunner().replayDirectory(dir, CounterDriver()),
        throwsA(
          predicate(
            (Object error) => error.toString().contains('empty.itf.json'),
          ),
        ),
      );
    });

    test('an empty trace list fails', () {
      expect(
        () => const MbtRunner().replayTraces(<NamedTrace>[], CounterDriver()),
        throwsA(isA<MbtFailureException>()),
      );
    });
  });
}
