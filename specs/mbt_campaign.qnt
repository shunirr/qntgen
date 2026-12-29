module mbt_campaign {
  // Pure Quint model of MbtRunner's replay campaign lifecycle.
  type CampaignStatus =
    CampaignIdle | CampaignRunning | CampaignPassed | CampaignFailed

  var status: CampaignStatus
  var tracesTotal: int
  var tracesCompleted: int
  var inTrace: bool
  var stepsReplayed: int
  var mismatches: int
  var stepsRequired: bool

  action init = all {
    status' = CampaignIdle,
    tracesTotal' = 0,
    tracesCompleted' = 0,
    inTrace' = false,
    stepsReplayed' = 0,
    mismatches' = 0,
    stepsRequired' = false,
  }

  action startCampaign(nTraces: int): bool = all {
    status == CampaignIdle,
    nTraces > 0,
    status' = CampaignRunning,
    tracesTotal' = nTraces,
    tracesCompleted' = 0,
    inTrace' = false,
    stepsReplayed' = 0,
    mismatches' = 0,
    stepsRequired' = false,
  }

  action beginTrace = all {
    status == CampaignRunning,
    not(inTrace),
    tracesCompleted < tracesTotal,
    status' = status,
    tracesTotal' = tracesTotal,
    tracesCompleted' = tracesCompleted,
    inTrace' = true,
    stepsReplayed' = stepsReplayed,
    mismatches' = mismatches,
    stepsRequired' = stepsRequired,
  }

  action recordStepApplied = all {
    status == CampaignRunning,
    inTrace,
    status' = status,
    tracesTotal' = tracesTotal,
    tracesCompleted' = tracesCompleted,
    inTrace' = inTrace,
    stepsReplayed' = stepsReplayed + 1,
    mismatches' = mismatches,
    stepsRequired' = stepsRequired,
  }

  action recordMismatch = all {
    status == CampaignRunning,
    inTrace,
    status' = status,
    tracesTotal' = tracesTotal,
    tracesCompleted' = tracesCompleted + 1,
    inTrace' = false,
    stepsReplayed' = stepsReplayed,
    mismatches' = mismatches + 1,
    stepsRequired' = stepsRequired,
  }

  action finishTrace = all {
    status == CampaignRunning,
    inTrace,
    status' = status,
    tracesTotal' = tracesTotal,
    tracesCompleted' = tracesCompleted + 1,
    inTrace' = false,
    stepsReplayed' = stepsReplayed,
    mismatches' = mismatches,
    stepsRequired' = stepsRequired,
  }

  action finalizeCampaign(hasCoverageGaps: bool, requireSteps: bool): bool =
    all {
      status == CampaignRunning,
      not(inTrace),
      tracesCompleted == tracesTotal,
      status' = if (mismatches == 0 and not(hasCoverageGaps) and (not(requireSteps) or stepsReplayed > 0))
        CampaignPassed
        else CampaignFailed,
      tracesTotal' = tracesTotal,
      tracesCompleted' = tracesCompleted,
      inTrace' = inTrace,
      stepsReplayed' = stepsReplayed,
      mismatches' = mismatches,
      stepsRequired' = requireSteps,
    }

  action step = any {
    {
      nondet nTraces = oneOf(Set(1, 2, 3))
      startCampaign(nTraces)
    },
    beginTrace,
    recordStepApplied,
    recordMismatch,
    finishTrace,
    {
      nondet hasCoverageGaps = oneOf(Set(true, false))
      nondet requireSteps = oneOf(Set(true, false))
      finalizeCampaign(hasCoverageGaps, requireSteps)
    },
  }

  val countersNonnegative =
    tracesTotal >= 0 and tracesCompleted >= 0 and stepsReplayed >= 0 and mismatches >= 0

  val completedWithinTotal = tracesCompleted <= tracesTotal

  val mismatchesWithinCompleted = mismatches <= tracesCompleted

  val inTraceImpliesRunning =
    inTrace implies status == CampaignRunning

  val idleIsZero = (status == CampaignIdle) implies (
    tracesTotal == 0 and tracesCompleted == 0 and not(inTrace) and stepsReplayed == 0 and mismatches == 0
  )

  val runningHasTraces = (status == CampaignRunning) implies tracesTotal > 0

  val passedImpliesClean = (status == CampaignPassed) implies (
    tracesCompleted == tracesTotal and not(inTrace) and mismatches == 0 and (not(stepsRequired) or stepsReplayed > 0)
  )

  val failedOnlyAfterAllTraces = (status == CampaignFailed) implies (
    tracesCompleted == tracesTotal and not(inTrace)
  )

  val terminalNotInTrace = (status == CampaignPassed or status == CampaignFailed) implies not(inTrace)
}
