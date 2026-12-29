module swift_arithmetic {
  var quotient: int
  var remainder: int
  var power: int

  action init = all {
    quotient' = -7 / 3,
    remainder' = -7 % 3,
    power' = 2 ^ 100,
  }

  action hold = all {
    quotient' = quotient,
    remainder' = remainder,
    power' = power,
  }

  action step = any { hold }
}
