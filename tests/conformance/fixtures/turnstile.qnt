module turnstile {
  var locked: bool

  action init = locked' = false
  action push = all {
    not(locked),
    locked' = true,
  }
  action noop = locked' = locked

  action step = any {
    push,
    noop,
  }
}
