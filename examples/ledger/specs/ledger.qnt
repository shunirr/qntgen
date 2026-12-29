module ledger {
  type Credit = int
  type Tier = Basic | Gold(int)
  type Receipt = { amount: Credit, label: str }

  var credit: Credit
  var tier: Tier
  var receipts: int
  var checksum: int
  var last: Receipt

  val creditNonnegative = credit >= 0

  pure def labelFor(t: Tier): str =
    match t {
      | Basic => "basic"
      | Gold(bonus) => if (bonus > 2) "gold+" else "gold"
    }

  pure def tierScore(t: Tier): int =
    match t {
      | Basic => 0
      | Gold(bonus) => bonus + 1
    }

  pure def isPremium(t: Tier): bool =
    match t {
      | Gold(_) => true
      | _ => false
    }

  pure val baseChecksum = (-7 / 2) + (-7 % 2) * 10 + (2 ^ 3)

  action init = {
    val seed = 20
    all {
      credit' = seed,
      tier' = Basic,
      receipts' = 0,
      checksum' = baseChecksum,
      last' = { amount: 0, label: labelFor(Basic) },
    }
  }

  action apply(amount: Credit): bool = {
    val nextCredit = credit - amount
    all {
      credit >= amount,
      receipts' = receipts + 1,
      if (nextCredit >= 10) {
        all {
          credit' = nextCredit,
          tier' = Gold(3),
          checksum' = checksum + (amount / 3) + (2 ^ 2) + tierScore(tier),
          last' = { amount: amount, label: labelFor(Gold(3)) },
        }
      } else {
        all {
          credit' = nextCredit,
          tier' = Basic,
          checksum' = checksum + (amount % 3),
          last' = { amount: amount, label: labelFor(Basic) },
        }
      },
    }
  }

  action guardedApply(amount: Credit): bool = all {
    amount > 0,
    not(isPremium(tier)),
    apply(amount),
  }

  action reset = all {
    credit' = 20,
    tier' = Basic,
    receipts' = 0,
    checksum' = baseChecksum,
    last' = { amount: 0, label: labelFor(Basic) },
  }

  action step = any {
    {
      nondet amount = oneOf(Set(1, 4, 12))
      guardedApply(amount)
    },
    reset,
  }
}
