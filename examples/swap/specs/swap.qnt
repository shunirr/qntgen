module swap {
  var left: int
  var right: int

  action init = all {
    left' = 1,
    right' = 2,
  }

  action swapValues = all {
    left' = right,
    right' = left,
  }

  action bumpLeft(delta: int): bool = all {
    delta > 0,
    left' = left + delta,
    right' = right,
  }

  action step = any {
    swapValues,
    {
      nondet d = oneOf(Set(1, 3))
      bumpLeft(d)
    },
  }

  val sumPreservedPositive = left + right >= 3
}
