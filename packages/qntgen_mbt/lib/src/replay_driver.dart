/// The adapter interface between an ITF trace and a concrete Dart state
/// machine.
///
/// A driver connects the generic replay runtime to one model. It is
/// responsible for building the actual initial state, decoding recorded
/// actions into typed events, applying them and exposing the observable state
/// as ITF values.
library;

import 'itf_value.dart';

/// Thrown when a recorded action cannot be turned into a typed event because
/// the trace does not satisfy the driver's input contract (for example a
/// required nondet pick that is missing or `None`).
class MbtProtocolException implements Exception {
  /// Human-readable description of the protocol violation.
  final String message;

  /// The nondet pick key whose `Some` value was required, when known.
  final String? pickKey;

  const MbtProtocolException(this.message, {this.pickKey});

  @override
  String toString() => 'MbtProtocolException: $message';
}

/// The action recorded in an ITF trace state, with the nondet picks that were
/// bound as `Some` on that step.
///
/// Picks recorded as `None` are not part of [nondetPicks]; requesting them via
/// [requirePick] throws.
final class RecordedAction {
  /// The recorded `"mbt::actionTaken"` value.
  final String name;

  /// Recorded `Some` picks by nondet binding name. Unmodifiable.
  final Map<String, ItfValue> nondetPicks;

  RecordedAction(this.name, Map<String, ItfValue> nondetPicks)
    : nondetPicks = Map.unmodifiable(Map<String, ItfValue>.of(nondetPicks));

  /// Returns the recorded value for the nondet binding [key].
  ///
  /// Throws [MbtProtocolException] when the pick is absent from the trace
  /// state (missing key or recorded as `None`).
  ItfValue requirePick(String key) {
    final value = nondetPicks[key];
    if (value == null) {
      throw MbtProtocolException(
        'action "$name" requires nondet pick "$key" but it is missing or None',
        pickKey: key,
      );
    }
    return value;
  }

  @override
  String toString() => 'RecordedAction($name, $nondetPicks)';
}

/// The outcome of applying an event to a state.
sealed class ReplayResult<S> {
  const ReplayResult();
}

/// The action was applicable; [state] is the next actual state.
///
/// An applied transition whose result equals the previous state is an applied,
/// observable no-op and still counts as applied.
final class ReplayApplied<S> extends ReplayResult<S> {
  final S state;

  const ReplayApplied(this.state);
}

/// The action's guard did not hold for the given state and event.
final class ReplayRejected<S> extends ReplayResult<S> {
  const ReplayRejected();
}

/// Adapter between an ITF trace and a concrete Dart state machine.
///
/// Implementations must be deterministic and MUST NOT depend on the expected
/// values of the trace: the runtime never passes the expected next state to
/// [decodeEvent] or [apply]. Expected values are only used for comparison
/// after [snapshot] has been taken from the actual state.
abstract interface class ReplayDriver<S, E> {
  /// Model name used in conformance reports.
  String get modelName;

  /// The exact set of state keys the model declares. Every decoded trace state
  /// and every [snapshot] result must have exactly these keys; missing or
  /// unexpected extra keys are conformance failures.
  Set<String> get stateKeys;

  /// The actual initial state, built independently of the trace.
  S initial();

  /// Decodes the recorded action (name and `Some` nondet picks) into a typed
  /// event. Use [RecordedAction.requirePick] for required inputs; a missing
  /// or `None` pick must throw [MbtProtocolException] (or report it
  /// differently) instead of guessing a value.
  E decodeEvent(RecordedAction action);

  /// Applies [event] to the previous ACTUAL state and returns
  /// [ReplayApplied] with the next actual state, or [ReplayRejected] when the
  /// action's guard does not hold. A rejected step that Quint accepted is a
  /// conformance mismatch.
  ReplayResult<S> apply(S previous, E event);

  /// Extracts the observable state fields from the ACTUAL state [actual].
  /// The returned map must have exactly [stateKeys] keys and must be derived
  /// from the implementation state only.
  Map<String, ItfValue> snapshot(S actual);
}
