module swift_hasher_field {
  type BOOL = { enabled: bool }
  type Hasher = { text: str }
  type Hashable = { hashableFlag: bool }
  type Sendable = { sendableFlag: int }
  type Array = { arrayFlag: str }
  type Box = { hasher: str }

  var flag: BOOL
  var hasher: str
  var box: Box
  var typed: Hasher
  var hashable: Hashable
  var sendable: Sendable
  var array: Array

  action init = all {
    flag' = { enabled: true },
    hasher' = "a",
    box' = { hasher: "b" },
    typed' = { text: "c" },
    hashable' = { hashableFlag: true },
    sendable' = { sendableFlag: 1 },
    array' = { arrayFlag: "d" },
  }

  action copy = all {
    flag' = flag,
    hasher' = hasher,
    box' = box,
    typed' = typed,
    hashable' = hashable,
    sendable' = sendable,
    array' = array,
  }

  action step = any { copy }
}
