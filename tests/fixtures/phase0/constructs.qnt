module constructs {
  type Status = Idle | Pending(int) | Failed(str)
  type Pair = { a: int, b: bool }

  var status: Status
  var pair: Pair
  var label: str
  var flag: bool
  var neg: int

  pure def helper(x: int, y: bool): int = {
    val doubled = x * 2
    if (y and not(x == 0)) -doubled + 1 else doubled - 1
  }

  action init = all {
    status' = Idle,
    pair' = { a: 0, b: false },
    label' = "start",
    flag' = true,
    neg' = -5,
  }

  action go(n: int): bool = all {
    n != 0,
    status' = Pending(helper(n, flag)),
    pair' = { a: pair.a + n, b: not(pair.b) },
    label' = if (n > 0) "pos" else "neg",
    flag' = (flag iff (n > 0)),
    neg' = neg,
  }

  action recordFailure(msg: str): bool = all {
    status' = Failed(msg),
    pair' = pair,
    label' = msg,
    flag' = false,
    neg' = neg,
  }

  action step = any {
    {
      nondet n = oneOf(Set(1, -2))
      go(n)
    },
    {
      nondet m = oneOf(Set("err1", "err2"))
      recordFailure(m)
    },
  }
}
