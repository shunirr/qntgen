#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if command -v fvm >/dev/null 2>&1; then
  run_dart() {
    fvm dart "$@"
  }
else
  run_dart() {
    dart "$@"
  }
fi

run_dart_test() {
  node "$REPO_ROOT/scripts/dart_test_runner.mjs" "$@"
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> 0. Supply-chain lockfiles, hashes, and toolchain pins"
node "$REPO_ROOT/scripts/verify_supply_chain.mjs"

echo "==> 1. Frontend typecheck & unit/PBT/regression tests"
pnpm --filter @shunirr/qntgen typecheck
pnpm --filter @shunirr/qntgen test

echo "==> 2. qntgen_mbt analyze, format check & tests (including self-hosted MbtCampaignMachine)"
(
  cd "$REPO_ROOT/packages/qntgen_mbt"
  run_dart pub get --enforce-lockfile
  run_dart analyze
  run_dart format --output=none --set-exit-if-changed .
  run_dart_test
)

echo "==> 3. qntgen_dart analyze, format check & PBT/regression tests"
(
  cd "$REPO_ROOT/packages/qntgen_dart"
  run_dart pub get --enforce-lockfile
  run_dart analyze
  run_dart format --output=none --set-exit-if-changed .
  run_dart_test
)

echo "==> 4. Formal specs & self-hosting verification"
node "$REPO_ROOT/scripts/install_apalache.mjs"

verify_quint() {
  printf 'Apalache bounded check: %s through 10 steps\n' "$1"
  pnpm exec quint verify "$@" --apalache-version=0.62.4 --max-steps=10 --verbosity=0
}

pnpm exec quint run "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol \
  --invariants mismatchesNonnegative countersNonnegative passedImpliesNoMismatches \
    failedImpliesMismatch rejectedImpliesMismatch protocolErrorImpliesMismatch \
    passedOnlyAfterAllTraces \
  --max-steps=40 --n-traces=100 --max-samples=100 --seed=0x42
verify_quint "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol \
  --invariants mismatchesNonnegative countersNonnegative passedImpliesNoMismatches \
    failedImpliesMismatch rejectedImpliesMismatch protocolErrorImpliesMismatch \
    passedOnlyAfterAllTraces

pnpm exec quint run "$REPO_ROOT/specs/mbt_campaign.qnt" --main mbt_campaign \
  --invariants countersNonnegative completedWithinTotal mismatchesWithinCompleted \
    inTraceImpliesRunning idleIsZero runningHasTraces passedImpliesClean \
    failedOnlyAfterAllTraces terminalNotInTrace \
  --max-steps=40 --n-traces=100 --max-samples=100 --seed=0x42
verify_quint "$REPO_ROOT/specs/mbt_campaign.qnt" --main mbt_campaign \
  --invariants countersNonnegative completedWithinTotal mismatchesWithinCompleted \
    inTraceImpliesRunning idleIsZero runningHasTraces passedImpliesClean \
    failedOnlyAfterAllTraces terminalNotInTrace

node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol --out "$TMP_DIR/mbt_replay_protocol.ir.json"
(
  cd "$REPO_ROOT/specs"
  run_dart run "$REPO_ROOT/packages/qntgen_dart/bin/generate.dart" \
    --ir "$TMP_DIR/mbt_replay_protocol.ir.json" \
    --out "$TMP_DIR/specs-gen/lib/generated" \
    --test-out "$TMP_DIR/specs-gen/test/generated" \
    --package-name qntgen_formal_specs
)
diff -ru "$REPO_ROOT/specs/lib/generated" "$TMP_DIR/specs-gen/lib/generated"
diff -ru "$REPO_ROOT/specs/test/generated" "$TMP_DIR/specs-gen/test/generated"

TRACE_DIR_SPEC="$TMP_DIR/traces-mbt-replay-protocol"
mkdir -p "$TRACE_DIR_SPEC"
pnpm exec quint run "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol --mbt \
  --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
  --out-itf="$TRACE_DIR_SPEC/mbt_replay_protocol_{seq}.itf.json"
(
  cd "$REPO_ROOT/specs"
  run_dart pub get --enforce-lockfile
  run_dart analyze
  run_dart format --output=none --set-exit-if-changed .
  QUINT_MBT_TRACE_DIR="$TRACE_DIR_SPEC" run_dart_test
)

node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "specs/mbt_campaign.qnt" --main mbt_campaign --out "$TMP_DIR/mbt_campaign.ir.json"
(
  cd "$REPO_ROOT/packages/qntgen_mbt"
  run_dart run "$REPO_ROOT/packages/qntgen_dart/bin/generate.dart" \
    --ir "$TMP_DIR/mbt_campaign.ir.json" \
    --out "$TMP_DIR/selfhost-gen"
)
diff -u "$REPO_ROOT/packages/qntgen_mbt/lib/src/generated/mbt_campaign.g.dart" "$TMP_DIR/selfhost-gen/mbt_campaign.g.dart"

TRACE_DIR_CAMPAIGN="$TMP_DIR/traces-mbt-campaign"
mkdir -p "$TRACE_DIR_CAMPAIGN"
pnpm exec quint run "$REPO_ROOT/specs/mbt_campaign.qnt" --main mbt_campaign --mbt \
  --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
  --out-itf="$TRACE_DIR_CAMPAIGN/mbt_campaign_{seq}.itf.json"
(
  cd "$REPO_ROOT/packages/qntgen_mbt"
  QUINT_MBT_CAMPAIGN_TRACE_DIR="$TRACE_DIR_CAMPAIGN" \
    run_dart_test --file test/selfhost_campaign_test.dart
)

EXAMPLES=(
  counter
  turnstile
  swap
  parameterized_counter
  async_request
  ledger
)

example_invariant() {
  case "$1" in
    counter) echo "nonnegative" ;;
    turnstile) echo "coinsNonnegative" ;;
    swap) echo "sumPreservedPositive" ;;
    parameterized_counter) echo "totalNonnegative" ;;
    async_request) echo "genInvariant" ;;
    ledger) echo "creditNonnegative" ;;
    *) return 1 ;;
  esac
}

for ex in "${EXAMPLES[@]}"; do
  echo "==> 5. Example E2E: $ex"
  SPEC_REL="examples/$ex/specs/$ex.qnt"
  SPEC_ABS="$REPO_ROOT/$SPEC_REL"
  EX_DIR="$REPO_ROOT/examples/$ex"
  EX_INV="$(example_invariant "$ex")"

  # Official Quint invariant / simulation check
  pnpm exec quint run "$SPEC_ABS" --main "$ex" --invariant="$EX_INV" --max-steps=30 --seed=0x42 --max-samples=100
  verify_quint "$SPEC_ABS" --main "$ex" --invariants "$EX_INV"

  # Frontend check & deterministic IR compilation
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" check "$SPEC_REL" --main "$ex"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "$SPEC_REL" --main "$ex" --out "$TMP_DIR/$ex.ir.1.json"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "$SPEC_REL" --main "$ex" --out "$TMP_DIR/$ex.ir.2.json"
  cmp -s "$TMP_DIR/$ex.ir.1.json" "$TMP_DIR/$ex.ir.2.json"

  # Deterministic Dart + harness generation & committed artifact diff check
  GEN1="$TMP_DIR/$ex-gen1"
  GEN2="$TMP_DIR/$ex-gen2"
  (
    cd "$EX_DIR"
    run_dart run "$REPO_ROOT/packages/qntgen_dart/bin/generate.dart" \
      --ir "$TMP_DIR/$ex.ir.1.json" \
      --out "$GEN1/lib/generated" \
      --test-out "$GEN1/test/generated" \
      --package-name "${ex}_example"
    run_dart run "$REPO_ROOT/packages/qntgen_dart/bin/generate.dart" \
      --ir "$TMP_DIR/$ex.ir.1.json" \
      --out "$GEN2/lib/generated" \
      --test-out "$GEN2/test/generated" \
      --package-name "${ex}_example"
  )
  diff -ru "$GEN1" "$GEN2"
  diff -ru "$EX_DIR/lib/generated" "$GEN1/lib/generated"
  diff -ru "$EX_DIR/test/generated" "$GEN1/test/generated"

  # Official Quint oracle ITF trace generation
  TRACE_DIR="$TMP_DIR/traces-$ex"
  mkdir -p "$TRACE_DIR"
  pnpm exec quint run "$SPEC_ABS" --main "$ex" --mbt \
    --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
    --out-itf="$TRACE_DIR/${ex}_{seq}.itf.json"

  # Dart analyze, format check, and full MBT + usage test suite
  (
    cd "$EX_DIR"
    run_dart pub get --enforce-lockfile
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    QUINT_MBT_TRACE_DIR="$TRACE_DIR" run_dart_test
  )
done

if [ -f "$REPO_ROOT/tests/conformance/pubspec.yaml" ]; then
  echo "==> 6. Conformance tests"
  (
    cd "$REPO_ROOT/tests/conformance"
    run_dart pub get --enforce-lockfile
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart_test
  )
fi

if [ -f "$REPO_ROOT/tests/mutation/pubspec.yaml" ]; then
  echo "==> 7. Generated-code mutation negative control tests"
  (
    cd "$REPO_ROOT/tests/mutation"
    run_dart pub get --enforce-lockfile
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart_test
  )
fi

echo "==> 8. Source-level mutation testing (qntgen, qntgen_dart, qntgen_mbt)"
node "$REPO_ROOT/scripts/mutation_test.mjs"

echo "==> All E2E conformance, formal verification, PBT, and mutation checks passed!"
