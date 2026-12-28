module swap {
  var a: int
  var b: int

  action init = all {
    a' = 1,
    b' = 2,
  }
  action swap = all {
    a' = b,
    b' = a,
  }

  action step = swap
}
