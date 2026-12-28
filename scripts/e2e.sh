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

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> 1. Frontend typecheck & unit/negative tests"
pnpm --filter qntgen typecheck
pnpm --filter qntgen test

echo "==> 2. qntgen_mbt analyze, format check & tests"
(
  cd "$REPO_ROOT/packages/qntgen_mbt"
  run_dart pub get
  run_dart analyze
  run_dart format --output=none --set-exit-if-changed .
  run_dart test
)

echo "==> 3. qntgen_dart analyze, format check & tests"
(
  cd "$REPO_ROOT/packages/qntgen_dart"
  run_dart pub get
  run_dart analyze
  run_dart format --output=none --set-exit-if-changed .
  run_dart test
)

EXAMPLES=(
  counter
  turnstile
  swap
  parameterized_counter
  async_request
)

for ex in "${EXAMPLES[@]}"; do
  echo "==> 4. Example E2E: $ex"
  SPEC_REL="examples/$ex/specs/$ex.qnt"
  SPEC_ABS="$REPO_ROOT/$SPEC_REL"
  EX_DIR="$REPO_ROOT/examples/$ex"

  # Official Quint invariant / simulation check
  pnpm exec quint run "$SPEC_ABS" --main "$ex" --max-steps=30 --seed=0x42 --max-samples=100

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
    run_dart pub get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    QUINT_MBT_TRACE_DIR="$TRACE_DIR" run_dart test
  )
done

if [ -f "$REPO_ROOT/tests/conformance/pubspec.yaml" ]; then
  echo "==> 5. Conformance tests"
  (
    cd "$REPO_ROOT/tests/conformance"
    run_dart pub get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart test
  )
fi

if [ -f "$REPO_ROOT/tests/mutation/pubspec.yaml" ]; then
  echo "==> 6. Mutation negative control tests"
  (
    cd "$REPO_ROOT/tests/mutation"
    run_dart pub get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart test
  )
fi

echo "==> All E2E conformance and verification checks passed!"
