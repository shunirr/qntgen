module mbt_replay_protocol {
  type CampaignPhase = Idle | Running | Passed | Failed(str)
  type StepOutcome = OutcomeNone | OutcomeApplied | OutcomeRejected | OutcomeProtocolError

  type StepObservation = {
    oracleAccepted: bool,
    guardHolds: bool,
    implDelta: int,
    oracleDelta: int,
  }

  var phase: CampaignPhase
  var tracesRemaining: int
  var stepsReplayed: int
  var currentStepIndex: int
  var mismatches: int
  var coveredIncrement: bool
  var coveredReset: bool
  var lastOutcome: StepOutcome
  var oracleCount: int
  var implCount: int

  action init = all {
    phase' = Idle,
    tracesRemaining' = 0,
    stepsReplayed' = 0,
    currentStepIndex' = 0,
    mismatches' = 0,
    coveredIncrement' = false,
    coveredReset' = false,
    lastOutcome' = OutcomeNone,
    oracleCount' = 0,
    implCount' = 0,
  }

  action beginCampaign(nTraces: int): bool = all {
    phase == Idle,
    nTraces > 0,
    phase' = Running,
    tracesRemaining' = nTraces,
    stepsReplayed' = 0,
    currentStepIndex' = 0,
    mismatches' = 0,
    coveredIncrement' = false,
    coveredReset' = false,
    lastOutcome' = OutcomeNone,
    oracleCount' = 0,
    implCount' = 0,
  }

  // A trace initializes the implementation independently before replay starts.
  action initTrace(initMatches: bool): bool = all {
    phase == Running,
    currentStepIndex == 0,
    tracesRemaining > 0,
    phase' = phase,
    tracesRemaining' = tracesRemaining,
    stepsReplayed' = stepsReplayed,
    currentStepIndex' = 1,
    mismatches' = if (initMatches) mismatches else mismatches + 1,
    coveredIncrement' = coveredIncrement,
    coveredReset' = coveredReset,
    lastOutcome' = if (initMatches) OutcomeNone else OutcomeProtocolError,
    oracleCount' = 0,
    implCount' = 0,
  }

  pure def stepMatches(
    observation: StepObservation,
    priorOracleCount: int,
    priorImplCount: int,
  ): bool =
    observation.oracleAccepted and observation.guardHolds and
      priorOracleCount + observation.oracleDelta == priorImplCount + observation.implDelta

  pure def stepIsIncrement(
    observation: StepObservation,
    priorOracleCount: int,
    priorImplCount: int,
  ): bool =
    stepMatches(observation, priorOracleCount, priorImplCount) and observation.oracleDelta > 0

  pure def stepIsReset(
    observation: StepObservation,
    priorOracleCount: int,
    priorImplCount: int,
  ): bool =
    stepMatches(observation, priorOracleCount, priorImplCount) and priorOracleCount != 0 and priorImplCount != 0 and
      priorOracleCount + observation.oracleDelta == 0 and
      priorImplCount + observation.implDelta == 0

  // Quint-accepted events must be Applied by the implementation and match the
  // independently recorded oracle state. A rejected implementation event or
  // any state difference records a mismatch while preserving replay progress.
  action replayStep(oracleAccepted: bool, guardHolds: bool, implDelta: int, oracleDelta: int): bool = all {
    phase == Running,
    currentStepIndex > 0,
    tracesRemaining > 0,
    phase' = phase,
    tracesRemaining' = tracesRemaining,
    stepsReplayed' = stepsReplayed + if (stepMatches({ oracleAccepted: oracleAccepted, guardHolds: guardHolds, implDelta: implDelta, oracleDelta: oracleDelta }, oracleCount, implCount)) 1 else 0,
    currentStepIndex' = currentStepIndex + 1,
    mismatches' = mismatches + if (stepMatches({ oracleAccepted: oracleAccepted, guardHolds: guardHolds, implDelta: implDelta, oracleDelta: oracleDelta }, oracleCount, implCount)) 0 else 1,
    coveredIncrement' = if (coveredIncrement) true else stepIsIncrement({ oracleAccepted: oracleAccepted, guardHolds: guardHolds, implDelta: implDelta, oracleDelta: oracleDelta }, oracleCount, implCount),
    coveredReset' = if (coveredReset) true else stepIsReset({ oracleAccepted: oracleAccepted, guardHolds: guardHolds, implDelta: implDelta, oracleDelta: oracleDelta }, oracleCount, implCount),
    lastOutcome' = if (not(oracleAccepted)) OutcomeProtocolError
      else if (not(guardHolds)) OutcomeRejected
      else if (stepMatches({ oracleAccepted: oracleAccepted, guardHolds: guardHolds, implDelta: implDelta, oracleDelta: oracleDelta }, oracleCount, implCount)) OutcomeApplied
      else OutcomeProtocolError,
    oracleCount' = if (oracleAccepted)
      oracleCount + oracleDelta
      else oracleCount,
    implCount' = if (guardHolds)
      implCount + implDelta
      else implCount,
  }

  action finishTrace = all {
    phase == Running,
    currentStepIndex > 0,
    tracesRemaining > 0,
    phase' = phase,
    tracesRemaining' = tracesRemaining - 1,
    stepsReplayed' = stepsReplayed,
    currentStepIndex' = 0,
    mismatches' = mismatches,
    coveredIncrement' = coveredIncrement,
    coveredReset' = coveredReset,
    lastOutcome' = lastOutcome,
    oracleCount' = oracleCount,
    implCount' = implCount,
  }

  action finalizeCampaign = all {
    phase == Running,
    currentStepIndex == 0,
    tracesRemaining == 0,
    phase' = if (mismatches == 0 and stepsReplayed > 0 and coveredIncrement and coveredReset)
      Passed
      else Failed("replay campaign failed"),
    tracesRemaining' = tracesRemaining,
    stepsReplayed' = stepsReplayed,
    currentStepIndex' = currentStepIndex,
    mismatches' = if (mismatches == 0 and stepsReplayed > 0 and coveredIncrement and coveredReset)
      mismatches
      else if (mismatches == 0) 1 else mismatches,
    coveredIncrement' = coveredIncrement,
    coveredReset' = coveredReset,
    lastOutcome' = lastOutcome,
    oracleCount' = oracleCount,
    implCount' = implCount,
  }

  action step = any {
    {
      nondet nTraces = oneOf(Set(1, 2, 3))
      beginCampaign(nTraces)
    },
    {
      nondet initMatches = oneOf(Set(true, false))
      initTrace(initMatches)
    },
    {
      nondet oracleAccepted = oneOf(Set(true, false))
      nondet guardHolds = oneOf(Set(true, false))
      nondet oracleDelta = oneOf(Set(-1, 0, 1))
      nondet implDelta = oneOf(Set(-1, 0, 1))
      replayStep(oracleAccepted, guardHolds, implDelta, oracleDelta)
    },
    finishTrace,
    finalizeCampaign,
  }

  val mismatchesNonnegative = mismatches >= 0
  val countersNonnegative = tracesRemaining >= 0 and stepsReplayed >= 0 and currentStepIndex >= 0
  val passedImpliesNoMismatches = (phase == Passed) implies
    (mismatches == 0 and stepsReplayed > 0 and coveredIncrement and coveredReset)
  val failedImpliesMismatch = (phase == Failed("replay campaign failed")) implies mismatches > 0
  val rejectedImpliesMismatch = (lastOutcome == OutcomeRejected) implies mismatches > 0
  val protocolErrorImpliesMismatch = (lastOutcome == OutcomeProtocolError) implies mismatches > 0
  val passedOnlyAfterAllTraces = (phase == Passed) implies
    (tracesRemaining == 0 and currentStepIndex == 0)
}
