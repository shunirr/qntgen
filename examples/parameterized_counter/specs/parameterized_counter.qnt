module parameterized_counter {
  var total: int
  var lastDelta: int

  action init = all {
    total' = 0,
    lastDelta' = 0,
  }

  action addAmount(delta: int): bool = all {
    delta > 0,
    total' = total + delta,
    lastDelta' = delta,
  }

  action reset = all {
    total' = 0,
    lastDelta' = lastDelta,
  }

  action step = any {
    {
      nondet d = oneOf(Set(-1, 1, 2, 100000000000000000000))
      addAmount(d)
    },
    reset,
  }

  val totalNonnegative = total >= 0
}
