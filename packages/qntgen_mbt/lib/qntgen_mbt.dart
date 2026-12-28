/// Generic Dart runtime for replaying official Quint MBT ITF traces.
///
/// The runtime decodes ITF traces strictly (values, trace structure and Quint
/// MBT metadata), replays each recorded transition through a user-supplied
/// [ReplayDriver] and compares the implementation's own snapshots with the
/// trace states. It never feeds expected trace values into the
/// implementation. See the package README for a usage example.
library;

export 'src/itf_decoder.dart'
    show ItfState, ItfTrace, decodeItfTrace, decodeItfTraceJson;
export 'src/itf_value.dart'
    show
        ItfBool,
        ItfDecodeException,
        ItfInt,
        ItfNone,
        ItfOption,
        ItfRecord,
        ItfSome,
        ItfString,
        ItfUnit,
        ItfValue,
        ItfVariant,
        decodeItfValue;
export 'src/mbt_report.dart'
    show MbtFailureException, MbtMismatch, MbtRunSummary;
export 'src/mbt_runner.dart'
    show
        MbtRunner,
        NamedTrace,
        expectMbtConformance,
        expectMbtConformanceInDirectory;
export 'src/replay_driver.dart'
    show
        MbtProtocolException,
        RecordedAction,
        ReplayApplied,
        ReplayDriver,
        ReplayRejected,
        ReplayResult;
