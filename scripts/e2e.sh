#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> 1. Frontend typecheck & unit/negative tests"
pnpm --filter quint-codegen typecheck
pnpm --filter quint-codegen test

echo "==> 2. quint_mbt analyze, format check & tests"
(
  cd "$REPO_ROOT/packages/quint_mbt"
  fvm dart pub get
  fvm dart analyze
  fvm dart format --output=none --set-exit-if-changed .
  fvm dart test
)

echo "==> 3. quint_codegen analyze, format check & tests"
(
  cd "$REPO_ROOT/packages/quint_codegen"
  fvm dart pub get
  fvm dart analyze
  fvm dart format --output=none --set-exit-if-changed .
  fvm dart test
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
  node "$REPO_ROOT/packages/frontend-quint/dist/cli/index.js" check "$SPEC_REL" --main "$ex"
  node "$REPO_ROOT/packages/frontend-quint/dist/cli/index.js" compile "$SPEC_REL" --main "$ex" --out "$TMP_DIR/$ex.ir.1.json"
  node "$REPO_ROOT/packages/frontend-quint/dist/cli/index.js" compile "$SPEC_REL" --main "$ex" --out "$TMP_DIR/$ex.ir.2.json"
  cmp -s "$TMP_DIR/$ex.ir.1.json" "$TMP_DIR/$ex.ir.2.json"

  # Deterministic Dart + harness generation & committed artifact diff check
  GEN1="$TMP_DIR/$ex-gen1"
  GEN2="$TMP_DIR/$ex-gen2"
  (
    cd "$EX_DIR"
    fvm dart run "$REPO_ROOT/packages/quint_codegen/bin/generate.dart" \
      --ir "$TMP_DIR/$ex.ir.1.json" \
      --out "$GEN1/lib/generated" \
      --test-out "$GEN1/test/generated" \
      --package-name "${ex}_example"
    fvm dart run "$REPO_ROOT/packages/quint_codegen/bin/generate.dart" \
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
    fvm dart pub get
    fvm dart analyze
    fvm dart format --output=none --set-exit-if-changed .
    QUINT_MBT_TRACE_DIR="$TRACE_DIR" fvm dart test
  )
done

if [ -f "$REPO_ROOT/tests/conformance/pubspec.yaml" ]; then
  echo "==> 5. Conformance tests"
  (
    cd "$REPO_ROOT/tests/conformance"
    fvm dart pub get
    fvm dart analyze
    fvm dart format --output=none --set-exit-if-changed .
    fvm dart test
  )
fi

if [ -f "$REPO_ROOT/tests/mutation/pubspec.yaml" ]; then
  echo "==> 6. Mutation negative control tests"
  (
    cd "$REPO_ROOT/tests/mutation"
    fvm dart pub get
    fvm dart analyze
    fvm dart format --output=none --set-exit-if-changed .
    fvm dart test
  )
fi

echo "==> All E2E conformance and verification checks passed!"
