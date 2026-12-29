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
SWIFT_ROOT="$TMP_DIR/swift-conformance"
mkdir -p "$SWIFT_ROOT/Sources" "$SWIFT_ROOT/Tests"

if ! command -v swift >/dev/null 2>&1; then
  echo "Swift 6.4 or newer is required for Swift target conformance." >&2
  exit 1
fi
swift --version

if command -v xcode-select >/dev/null 2>&1 && command -v xcrun >/dev/null 2>&1; then
  XCODE_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
  if [ -n "$XCODE_DEV_DIR" ]; then
    XCODE_CONTENTS="$(cd "$XCODE_DEV_DIR/.." 2>/dev/null && pwd || true)"
    XCODE_PLUGIN_API="$XCODE_CONTENTS/SharedFrameworks/SwiftPM.framework/Versions/A/SharedSupport/PluginAPI"
    if [ -d "$XCODE_PLUGIN_API/XcodeProjectPlugin.swiftmodule" ]; then
      echo "==> Swift plugin Xcode API typecheck"
      xcrun swiftc -typecheck -parse-as-library -module-name QntgenBuildPlugin \
        -package-description-version 6.0 -I "$XCODE_PLUGIN_API" \
        "$REPO_ROOT/packages/qntgen_swift_plugin/Plugins/QntgenBuildPlugin/plugin.swift"
    fi
  fi
fi

echo "==> Swift plugin runner entrypoint check"
if [ -f "$REPO_ROOT/packages/qntgen_swift_plugin/Sources/QntgenPluginRunner/main.swift" ] &&
  grep -q '@main' "$REPO_ROOT/packages/qntgen_swift_plugin/Sources/QntgenPluginRunner/main.swift"; then
  echo "QntgenPluginRunner must not use @main in main.swift (older Xcode builds omit -parse-as-library)." >&2
  exit 1
fi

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

swift_module_name() {
  case "$1" in
    counter) echo "Counter" ;;
    turnstile) echo "Turnstile" ;;
    swap) echo "Swap" ;;
    parameterized_counter) echo "ParameterizedCounter" ;;
    async_request) echo "AsyncRequest" ;;
    ledger) echo "Ledger" ;;
    swift_arithmetic) echo "SwiftArithmetic" ;;
    swift_unicode_strings) echo "SwiftUnicodeStrings" ;;
    swift_hasher_field) echo "SwiftHasherField" ;;
    *) return 1 ;;
  esac
}

collect_swift_package() {
  local package_dir="$1"
  local module_name="$2"
  cp -R "$package_dir/Sources/$module_name" "$SWIFT_ROOT/Sources/"
  cp -R "$package_dir/Tests/${module_name}Tests" "$SWIFT_ROOT/Tests/"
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

  # Deterministic Swift app-target source and XCTest generation.
  SWIFT_MODULE="$(swift_module_name "$ex")"
  SWIFT_GEN1="$TMP_DIR/$ex-swift1"
  SWIFT_GEN2="$TMP_DIR/$ex-swift2"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SPEC_REL" --main "$ex" --target swift \
    --out "$SWIFT_GEN1/Sources/$SWIFT_MODULE" \
    --test-out "$SWIFT_GEN1/Tests/${SWIFT_MODULE}Tests" --swift-module "$SWIFT_MODULE"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SPEC_REL" --main "$ex" --target swift \
    --out "$SWIFT_GEN2/Sources/$SWIFT_MODULE" \
    --test-out "$SWIFT_GEN2/Tests/${SWIFT_MODULE}Tests" --swift-module "$SWIFT_MODULE"
  diff -ru "$SWIFT_GEN1" "$SWIFT_GEN2"
  collect_swift_package "$SWIFT_GEN1" "$SWIFT_MODULE"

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

echo "==> Swift backend: arbitrary-precision arithmetic and MBT conformance"
SWIFT_ARITHMETIC_SPEC="tests/fixtures/swift/arithmetic.qnt"
SWIFT_ARITHMETIC_MODULE="$(swift_module_name swift_arithmetic)"
SWIFT_ARITHMETIC_GEN1="$TMP_DIR/swift-arithmetic1"
SWIFT_ARITHMETIC_GEN2="$TMP_DIR/swift-arithmetic2"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_ARITHMETIC_SPEC" \
  --main swift_arithmetic --target swift \
  --out "$SWIFT_ARITHMETIC_GEN1/Sources/$SWIFT_ARITHMETIC_MODULE" \
  --test-out "$SWIFT_ARITHMETIC_GEN1/Tests/${SWIFT_ARITHMETIC_MODULE}Tests" \
  --swift-module "$SWIFT_ARITHMETIC_MODULE"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_ARITHMETIC_SPEC" \
  --main swift_arithmetic --target swift \
  --out "$SWIFT_ARITHMETIC_GEN2/Sources/$SWIFT_ARITHMETIC_MODULE" \
  --test-out "$SWIFT_ARITHMETIC_GEN2/Tests/${SWIFT_ARITHMETIC_MODULE}Tests" \
  --swift-module "$SWIFT_ARITHMETIC_MODULE"
diff -ru "$SWIFT_ARITHMETIC_GEN1" "$SWIFT_ARITHMETIC_GEN2"
collect_swift_package "$SWIFT_ARITHMETIC_GEN1" "$SWIFT_ARITHMETIC_MODULE"

SWIFT_ARITHMETIC_TRACES="$TMP_DIR/traces-swift-arithmetic"
mkdir -p "$SWIFT_ARITHMETIC_TRACES"
pnpm exec quint run "$SWIFT_ARITHMETIC_SPEC" --main swift_arithmetic --mbt \
  --seed=0x42 --max-steps=10 --n-traces=5 --max-samples=100 \
  --out-itf="$SWIFT_ARITHMETIC_TRACES/{seq}.itf.json"

echo "==> Swift backend: exact Unicode string equality"
SWIFT_UNICODE_SPEC="tests/fixtures/swift/unicode_strings.qnt"
SWIFT_UNICODE_MODULE="$(swift_module_name swift_unicode_strings)"
SWIFT_UNICODE_GEN1="$TMP_DIR/swift-unicode1"
SWIFT_UNICODE_GEN2="$TMP_DIR/swift-unicode2"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_UNICODE_SPEC" \
  --main swift_unicode_strings --target swift \
  --out "$SWIFT_UNICODE_GEN1/Sources/$SWIFT_UNICODE_MODULE" \
  --test-out "$SWIFT_UNICODE_GEN1/Tests/${SWIFT_UNICODE_MODULE}Tests" \
  --swift-module "$SWIFT_UNICODE_MODULE"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_UNICODE_SPEC" \
  --main swift_unicode_strings --target swift \
  --out "$SWIFT_UNICODE_GEN2/Sources/$SWIFT_UNICODE_MODULE" \
  --test-out "$SWIFT_UNICODE_GEN2/Tests/${SWIFT_UNICODE_MODULE}Tests" \
  --swift-module "$SWIFT_UNICODE_MODULE"
diff -ru "$SWIFT_UNICODE_GEN1" "$SWIFT_UNICODE_GEN2"
collect_swift_package "$SWIFT_UNICODE_GEN1" "$SWIFT_UNICODE_MODULE"

SWIFT_UNICODE_TRACES="$TMP_DIR/traces-swift-unicode-strings"
mkdir -p "$SWIFT_UNICODE_TRACES"
pnpm exec quint run "$SWIFT_UNICODE_SPEC" --main swift_unicode_strings --mbt \
  --seed=0x42 --max-steps=10 --n-traces=5 --max-samples=100 \
  --out-itf="$SWIFT_UNICODE_TRACES/{seq}.itf.json"

echo "==> Swift backend: fields named hasher do not shadow the hash parameter"
SWIFT_HASHER_SPEC="tests/fixtures/swift/hasher_field.qnt"
SWIFT_HASHER_MODULE="$(swift_module_name swift_hasher_field)"
SWIFT_HASHER_GEN1="$TMP_DIR/swift-hasher1"
SWIFT_HASHER_GEN2="$TMP_DIR/swift-hasher2"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_HASHER_SPEC" \
  --main swift_hasher_field --target swift \
  --out "$SWIFT_HASHER_GEN1/Sources/$SWIFT_HASHER_MODULE" \
  --test-out "$SWIFT_HASHER_GEN1/Tests/${SWIFT_HASHER_MODULE}Tests" \
  --swift-module "$SWIFT_HASHER_MODULE"
node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$SWIFT_HASHER_SPEC" \
  --main swift_hasher_field --target swift \
  --out "$SWIFT_HASHER_GEN2/Sources/$SWIFT_HASHER_MODULE" \
  --test-out "$SWIFT_HASHER_GEN2/Tests/${SWIFT_HASHER_MODULE}Tests" \
  --swift-module "$SWIFT_HASHER_MODULE"
diff -ru "$SWIFT_HASHER_GEN1" "$SWIFT_HASHER_GEN2"
collect_swift_package "$SWIFT_HASHER_GEN1" "$SWIFT_HASHER_MODULE"

echo "==> SwiftPM build plugin: generated code stays in build output and models coexist"
SWIFT_PLUGIN_APP="$TMP_DIR/swift-plugin-app"
SWIFT_PLUGIN_PACKAGE_ID="${REPO_ROOT##*/}"
mkdir -p "$SWIFT_PLUGIN_APP/Specs" "$SWIFT_PLUGIN_APP/Sources/PluginSmokeApp" "$SWIFT_PLUGIN_APP/Tests/PluginSmokeAppTests"
cp "$REPO_ROOT/examples/ledger/specs/ledger.qnt" "$SWIFT_PLUGIN_APP/Specs/ledger.qnt"
sed 's/^module ledger {/module ledger_copy {/' "$REPO_ROOT/examples/ledger/specs/ledger.qnt" \
  > "$SWIFT_PLUGIN_APP/Specs/ledger_copy.qnt"
cat > "$SWIFT_PLUGIN_APP/qntgen.json" <<'QNTGEN_CONFIG'
{
  "schemaVersion": 1,
  "models": [
    {
      "input": "Specs/ledger.qnt",
      "main": "ledger",
      "sourceTarget": "PluginSmokeApp",
      "testTarget": "PluginSmokeAppTests",
      "swiftModule": "PluginSmokeApp"
    },
    {
      "input": "Specs/ledger_copy.qnt",
      "main": "ledger_copy",
      "sourceTarget": "PluginSmokeApp",
      "testTarget": "PluginSmokeAppTests",
      "swiftModule": "PluginSmokeApp"
    }
  ]
}
QNTGEN_CONFIG
cat > "$SWIFT_PLUGIN_APP/Package.swift" <<SWIFT_PLUGIN_PACKAGE
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "QntgenPluginSmoke",
  dependencies: [
    .package(path: "$REPO_ROOT"),
    .package(url: "https://github.com/attaswift/BigInt.git", exact: "6.0.1"),
  ],
  targets: [
    .target(
      name: "PluginSmokeApp",
      dependencies: [.product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "$SWIFT_PLUGIN_PACKAGE_ID")],
    ),
    .testTarget(
      name: "PluginSmokeAppTests",
      dependencies: ["PluginSmokeApp", .product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "$SWIFT_PLUGIN_PACKAGE_ID")],
    ),
  ],
)
SWIFT_PLUGIN_PACKAGE
cat > "$SWIFT_PLUGIN_APP/Sources/PluginSmokeApp/placeholder.swift" <<'SWIFT_APP_SOURCE'
public enum PluginSmokeAppMarker {}
SWIFT_APP_SOURCE
cat > "$SWIFT_PLUGIN_APP/Tests/PluginSmokeAppTests/GeneratedModelsTest.swift" <<'SWIFT_APP_TEST'
import XCTest
import PluginSmokeApp

final class GeneratedModelsTest: XCTestCase {
  func testModelsWithSharedQuintNamesCompileInOneTarget() {
    _ = LedgerModel.LedgerMachine().initial()
    _ = LedgerCopyModel.LedgerCopyMachine().initial()
  }
}
SWIFT_APP_TEST
QNTGEN_CLI="$REPO_ROOT/packages/qntgen/dist/cli/index.js" \
  swift test --package-path "$SWIFT_PLUGIN_APP" --jobs 2

cat > "$SWIFT_ROOT/Package.swift" <<'SWIFT_PACKAGE'
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "QntgenSwiftConformance",
  dependencies: [
    .package(url: "https://github.com/attaswift/BigInt.git", exact: "6.0.1"),
  ],
  targets: [
    .target(name: "Counter", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "Turnstile", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "Swap", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "ParameterizedCounter", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "AsyncRequest", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "Ledger", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "SwiftArithmetic", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "SwiftUnicodeStrings", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .target(name: "SwiftHasherField", dependencies: [.product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "CounterTests", dependencies: ["Counter", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "TurnstileTests", dependencies: ["Turnstile", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "SwapTests", dependencies: ["Swap", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "ParameterizedCounterTests", dependencies: ["ParameterizedCounter", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "AsyncRequestTests", dependencies: ["AsyncRequest", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "LedgerTests", dependencies: ["Ledger", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "SwiftArithmeticTests", dependencies: ["SwiftArithmetic", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "SwiftUnicodeStringsTests", dependencies: ["SwiftUnicodeStrings", .product(name: "BigInt", package: "BigInt")]),
    .testTarget(name: "SwiftHasherFieldTests", dependencies: ["SwiftHasherField", .product(name: "BigInt", package: "BigInt")]),
  ],
)
SWIFT_PACKAGE

cat > "$SWIFT_ROOT/Tests/SwiftUnicodeStringsTests/GeneratedTypesUsageTests.swift" <<'SWIFT_USAGE_TEST'
import XCTest
import SwiftUnicodeStrings

final class GeneratedTypesUsageTests: XCTestCase {
  private func requireSendable<T: Sendable>(_: T) {}

  func testGeneratedTypesAreHashableAndSendable() {
    let machine = SwiftUnicodeStringsModel.SwiftUnicodeStringsMachine()
    let initial = machine.initial()
    let event = SwiftUnicodeStringsModel.SwiftUnicodeStringsEvent.inspect
    let transition = machine.reduce(initial, event)
    requireSendable(machine)
    requireSendable(initial)
    requireSendable(event)
    requireSendable(transition)
    XCTAssertEqual(Set([initial]).count, 1)
    XCTAssertEqual(Set([transition]).count, 1)

    let record = SwiftUnicodeStringsModel.Label(text: "é")
    let canonicalEquivalent = SwiftUnicodeStringsModel.Label(text: "e\u{0301}")
    XCTAssertNotEqual(record, canonicalEquivalent)
    var records: Set<SwiftUnicodeStringsModel.Label> = [record, canonicalEquivalent]
    XCTAssertEqual(records.count, 2)
    records.insert(SwiftUnicodeStringsModel.Label(text: "é"))
    XCTAssertEqual(records.count, 2)
    let variants: Set<SwiftUnicodeStringsModel.Caption> = [.plain("é"), .plain("e\u{0301}")]
    XCTAssertEqual(variants.count, 2)
  }
}
SWIFT_USAGE_TEST

QUINT_MBT_TRACE_DIR_COUNTER="$TMP_DIR/traces-counter" \
QUINT_MBT_TRACE_DIR_TURNSTILE="$TMP_DIR/traces-turnstile" \
QUINT_MBT_TRACE_DIR_SWAP="$TMP_DIR/traces-swap" \
QUINT_MBT_TRACE_DIR_PARAMETERIZED_COUNTER="$TMP_DIR/traces-parameterized_counter" \
QUINT_MBT_TRACE_DIR_ASYNC_REQUEST="$TMP_DIR/traces-async_request" \
QUINT_MBT_TRACE_DIR_LEDGER="$TMP_DIR/traces-ledger" \
QUINT_MBT_TRACE_DIR_SWIFT_ARITHMETIC="$SWIFT_ARITHMETIC_TRACES" \
QUINT_MBT_TRACE_DIR_SWIFT_UNICODE_STRINGS="$SWIFT_UNICODE_TRACES" \
  swift test --package-path "$SWIFT_ROOT" --quiet

COUNTER_PARTIAL_TRACES="$TMP_DIR/traces-counter-partial"
mkdir -p "$COUNTER_PARTIAL_TRACES"
pnpm exec quint run "$REPO_ROOT/examples/counter/specs/counter.qnt" --main counter --mbt \
  --seed=0x42 --max-steps=1 --n-traces=1 --max-samples=100 \
  --out-itf="$COUNTER_PARTIAL_TRACES/{seq}.itf.json"
if QUINT_MBT_TRACE_DIR_COUNTER="$COUNTER_PARTIAL_TRACES" \
  swift test --package-path "$SWIFT_ROOT" --filter CounterMBTTests \
  >"$TMP_DIR/swift-partial-require.log" 2>&1; then
  echo "Swift MBT conformance unexpectedly passed without all actions covered" >&2
  exit 1
fi
grep -q "Quint traces did not cover all actions" "$TMP_DIR/swift-partial-require.log"
QUINT_MBT_ALLOW_UNCOVERED=true \
QUINT_MBT_TRACE_DIR_COUNTER="$COUNTER_PARTIAL_TRACES" \
  swift test --package-path "$SWIFT_ROOT" --filter CounterMBTTests --quiet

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
