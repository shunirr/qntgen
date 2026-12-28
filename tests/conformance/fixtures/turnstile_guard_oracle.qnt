module turnstile_guard_oracle {
  var locked: bool

  action init = locked' = true
  action push = all {
    not(locked),
    locked' = true,
  }

  action step = push
}
