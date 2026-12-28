module turnstile {
  var locked: bool
  var coins: int

  action init = all {
    locked' = true,
    coins' = 0,
  }

  action coin = all {
    locked' = false,
    coins' = coins + 1,
  }

  action push = all {
    not(locked),
    locked' = true,
    coins' = coins,
  }

  action noop = all {
    locked' = locked,
    coins' = coins,
  }

  action step = any {
    coin,
    push,
    noop,
  }

  val coinsNonnegative = coins >= 0
}
