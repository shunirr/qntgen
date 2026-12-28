module counter {
  var count: int

  action init = count' = 0
  action increment = count' = count + 1
  action reset = count' = 0

  action step = any {
    increment,
    reset
  }

  val nonnegative = count >= 0
}
