module async_request {
  type Phase = Idle | InFlight(int) | Completed(str) | Failed(str)

  var phase: Phase
  var nextGen: int
  var activeGen: int
  var lastResponse: str

  action init = all {
    phase' = Idle,
    nextGen' = 1,
    activeGen' = 0,
    lastResponse' = "",
  }

  action startRequest = all {
    activeGen == 0,
    activeGen' = nextGen,
    nextGen' = nextGen + 1,
    phase' = InFlight(nextGen),
    lastResponse' = lastResponse,
  }

  action receiveSuccess(gen: int, body: str): bool = all {
    activeGen != 0,
    phase' = if (gen == activeGen) Completed(body) else phase,
    activeGen' = if (gen == activeGen) 0 else activeGen,
    nextGen' = nextGen,
    lastResponse' = if (gen == activeGen) body else lastResponse,
  }

  action receiveFailure(gen: int, err: str): bool = all {
    activeGen != 0,
    phase' = if (gen == activeGen) Failed(err) else phase,
    activeGen' = if (gen == activeGen) 0 else activeGen,
    nextGen' = nextGen,
    lastResponse' = if (gen == activeGen) err else lastResponse,
  }

  action reset = all {
    activeGen == 0,
    phase' = Idle,
    activeGen' = 0,
    nextGen' = nextGen,
    lastResponse' = lastResponse,
  }

  action step = any {
    startRequest,
    {
      nondet g = oneOf(Set(1, 2, 3))
      nondet b = oneOf(Set("ok1", "ok2"))
      receiveSuccess(g, b)
    },
    {
      nondet g = oneOf(Set(1, 2, 3))
      nondet e = oneOf(Set("timeout", "err"))
      receiveFailure(g, e)
    },
    reset,
  }

  val genInvariant = nextGen >= 1 and activeGen >= 0 and activeGen < nextGen
}
