module swift_hasher_field {
  type Box = { hasher: str }

  var hasher: str
  var box: Box

  action init = all {
    hasher' = "a",
    box' = { hasher: "b" },
  }

  action copy = all {
    hasher' = hasher,
    box' = box,
  }

  action step = any { copy }
}
