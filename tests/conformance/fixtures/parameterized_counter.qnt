module parameterized_counter {
  var count: int

  action init = count' = 0
  action addAmount(delta: int): bool = all {
    delta > 0,
    count' = count + delta,
  }

  action step = {
    nondet delta = oneOf(Set(100000000000000000000))
    any {
      addAmount(delta),
    }
  }
}
