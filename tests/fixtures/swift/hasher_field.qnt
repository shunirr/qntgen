module swift_hasher_field {
  type Hasher = { text: str }
  type Hashable = { hashableFlag: bool }
  type Sendable = { sendableFlag: int }
  type Array = { arrayFlag: str }
  type Box = { hasher: str }

  var hasher: str
  var box: Box
  var typed: Hasher
  var hashable: Hashable
  var sendable: Sendable
  var array: Array

  action init = all {
    hasher' = "a",
    box' = { hasher: "b" },
    typed' = { text: "c" },
    hashable' = { hashableFlag: true },
    sendable' = { sendableFlag: 1 },
    array' = { arrayFlag: "d" },
  }

  action copy = all {
    hasher' = hasher,
    box' = box,
    typed' = typed,
    hashable' = hashable,
    sendable' = sendable,
    array' = array,
  }

  action step = any { copy }
}
