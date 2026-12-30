#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SUITE="all"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --suite)
      if [ "$#" -lt 2 ]; then
        echo "Missing value for --suite" >&2
        exit 1
      fi
      SUITE="$2"
      shift 2
      ;;
    --suite=*)
      SUITE="${1#--suite=}"
      shift
      ;;
    -h|--help)
      echo "Usage: bash scripts/e2e.sh [--suite all|frontend|dart-packages|formal-specs|examples-dart|swift|mutation]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: bash scripts/e2e.sh [--suite all|frontend|dart-packages|formal-specs|examples-dart|swift|mutation]" >&2
      exit 1
      ;;
  esac
done

case "$SUITE" in
  all|frontend|dart-packages|formal-specs|examples-dart|swift|mutation) ;;
  *)
    echo "Unknown suite: $SUITE" >&2
    echo "Valid suites: all, frontend, dart-packages, formal-specs, examples-dart, swift, mutation" >&2
    exit 1
    ;;
esac

DART_BIN=""
if command -v fvm >/dev/null 2>&1; then
  RESOLVED_DART="$(fvm exec which dart 2>/dev/null | tail -n 1 || true)"
  if [ -n "$RESOLVED_DART" ] && [ -x "$RESOLVED_DART" ]; then
    DART_BIN="$RESOLVED_DART"
  fi
fi

if [ -n "$DART_BIN" ]; then
  run_dart() {
    "$DART_BIN" "$@"
  }
  export QNTGEN_DART_EXECUTABLE="$DART_BIN"
elif command -v fvm >/dev/null 2>&1; then
  run_dart() {
    fvm dart "$@"
  }
else
  run_dart() {
    dart "$@"
  }
fi

run_dart_pub_get() {
  if ! run_dart pub get --offline --enforce-lockfile >/dev/null 2>&1; then
    run_dart pub get --enforce-lockfile
  fi
}

run_dart_test() {
  node "$REPO_ROOT/scripts/dart_test_runner.mjs" "$@"
}

if [ -x "$REPO_ROOT/node_modules/.bin/quint" ]; then
  run_quint() {
    "$REPO_ROOT/node_modules/.bin/quint" "$@"
  }
else
  run_quint() {
    pnpm exec quint "$@"
  }
fi

TMP_DIR="$(mktemp -d)"
APALACHE_PID=""
APALACHE_PORT=""
QNTGEN_BUILT=0
QUINT_EVALUATOR_READY=0
GENERATE_DILL=""
SWIFT_ROOT="$TMP_DIR/swift-conformance"
mkdir -p "$SWIFT_ROOT/Sources" "$SWIFT_ROOT/Tests"

cleanup() {
  if [ -n "$APALACHE_PID" ] && kill -0 "$APALACHE_PID" 2>/dev/null; then
    kill "$APALACHE_PID" 2>/dev/null || true
    wait "$APALACHE_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

ensure_qntgen_built() {
  if [ "$QNTGEN_BUILT" -eq 0 ]; then
    pnpm --filter @shunirr/qntgen build
    QNTGEN_BUILT=1
  fi
}

ensure_quint_evaluator() {
  if [ "$QUINT_EVALUATOR_READY" -eq 0 ]; then
    node "$REPO_ROOT/scripts/install_quint_evaluator.mjs"
    QUINT_EVALUATOR_READY=1
  fi
}

ensure_generate_kernel() {
  if [ -n "$GENERATE_DILL" ]; then
    return
  fi
  (
    cd "$REPO_ROOT/packages/qntgen_dart"
    run_dart_pub_get
  )
  GENERATE_DILL="$TMP_DIR/generate.dill"
  (
    cd "$REPO_ROOT/packages/qntgen_dart"
    run_dart compile kernel bin/generate.dart -o "$GENERATE_DILL" >/dev/null
  )
}

run_dart_generate() {
  ensure_generate_kernel
  run_dart "$GENERATE_DILL" "$@"
}

start_apalache_server() {
  if [ -n "$APALACHE_PID" ]; then
    return
  fi
  node "$REPO_ROOT/scripts/install_apalache.mjs"
  local apalache_bin="$HOME/.quint/apalache-dist-0.62.4/apalache/bin/apalache-mc"
  APALACHE_PORT="$(node -e 'const net=require("net");const s=net.createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close();});')"
  "$apalache_bin" server --port="$APALACHE_PORT" >"$TMP_DIR/apalache-server.log" 2>&1 &
  APALACHE_PID=$!

  local ready=0
  for _ in $(seq 1 300); do
    if ! kill -0 "$APALACHE_PID" 2>/dev/null; then
      echo "Apalache server exited unexpectedly during startup:" >&2
      cat "$TMP_DIR/apalache-server.log" >&2 || true
      exit 1
    fi
    if node -e "const n=require('net');const s=n.connect(${APALACHE_PORT},'127.0.0.1',()=>{s.end();process.exit(0)});s.on('error',()=>process.exit(1));" 2>/dev/null; then
      ready=1
      break
    fi
    sleep 0.2
  done
  if [ "$ready" -ne 1 ]; then
    echo "Timed out waiting for Apalache server on localhost:$APALACHE_PORT" >&2
    cat "$TMP_DIR/apalache-server.log" >&2 || true
    exit 1
  fi
}

verify_quint() {
  start_apalache_server
  printf 'Apalache bounded check: %s through 10 steps\n' "$1"
  run_quint verify "$@" --apalache-version=0.62.4 --server-endpoint="localhost:$APALACHE_PORT" --max-steps=10 --verbosity=0
}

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

ensure_example_traces() {
  local ex="$1"
  local trace_dir="$TMP_DIR/traces-$ex"
  if [ -d "$trace_dir" ]; then
    return
  fi
  mkdir -p "$trace_dir"
  run_quint run "$REPO_ROOT/examples/$ex/specs/$ex.qnt" --main "$ex" --mbt \
    --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
    --out-itf="$trace_dir/${ex}_{seq}.itf.json"
}

run_frontend_suite() {
  echo "==> 0. Supply-chain lockfiles, hashes, and toolchain pins"
  node "$REPO_ROOT/scripts/verify_supply_chain.mjs"

  ensure_quint_evaluator

  echo "==> 1. Frontend typecheck & unit/PBT/regression tests"
  pnpm --filter @shunirr/qntgen typecheck
  pnpm --filter @shunirr/qntgen test
  QNTGEN_BUILT=1
}

run_dart_packages_suite() {
  ensure_qntgen_built
  ensure_quint_evaluator

  echo "==> 2. qntgen_mbt analyze, format check & tests (including self-hosted MbtCampaignMachine)"
  (
    cd "$REPO_ROOT/packages/qntgen_mbt"
    run_dart_pub_get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart_test
  )

  echo "==> 3. qntgen_dart analyze, format check & PBT/regression tests"
  (
    cd "$REPO_ROOT/packages/qntgen_dart"
    run_dart_pub_get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    run_dart_test
  )

  if [ -f "$REPO_ROOT/tests/conformance/pubspec.yaml" ]; then
    echo "==> 6. Conformance tests"
    (
      cd "$REPO_ROOT/tests/conformance"
      run_dart_pub_get
      run_dart analyze
      run_dart format --output=none --set-exit-if-changed .
      run_dart_test
    )
  fi
}

run_formal_specs_suite() {
  ensure_qntgen_built
  ensure_quint_evaluator
  ensure_generate_kernel

  echo "==> 4. Formal specs & self-hosting verification"
  start_apalache_server

  run_quint run "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol \
    --invariants mismatchesNonnegative countersNonnegative passedImpliesNoMismatches \
      failedImpliesMismatch rejectedImpliesMismatch protocolErrorImpliesMismatch \
      passedOnlyAfterAllTraces \
    --max-steps=40 --n-traces=100 --max-samples=100 --seed=0x42
  verify_quint "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol \
    --invariants mismatchesNonnegative countersNonnegative passedImpliesNoMismatches \
      failedImpliesMismatch rejectedImpliesMismatch protocolErrorImpliesMismatch \
      passedOnlyAfterAllTraces

  run_quint run "$REPO_ROOT/specs/mbt_campaign.qnt" --main mbt_campaign \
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
    run_dart_generate \
      --ir "$TMP_DIR/mbt_replay_protocol.ir.json" \
      --out "$TMP_DIR/specs-gen/lib/generated" \
      --test-out "$TMP_DIR/specs-gen/test/generated" \
      --package-name qntgen_formal_specs
  )
  diff -ru "$REPO_ROOT/specs/lib/generated" "$TMP_DIR/specs-gen/lib/generated"
  diff -ru "$REPO_ROOT/specs/test/generated" "$TMP_DIR/specs-gen/test/generated"

  local trace_dir_spec="$TMP_DIR/traces-mbt-replay-protocol"
  mkdir -p "$trace_dir_spec"
  run_quint run "$REPO_ROOT/specs/mbt_replay_protocol.qnt" --main mbt_replay_protocol --mbt \
    --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
    --out-itf="$trace_dir_spec/mbt_replay_protocol_{seq}.itf.json"
  (
    cd "$REPO_ROOT/specs"
    run_dart_pub_get
    run_dart analyze
    run_dart format --output=none --set-exit-if-changed .
    QUINT_MBT_TRACE_DIR="$trace_dir_spec" run_dart_test
  )

  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "specs/mbt_campaign.qnt" --main mbt_campaign --out "$TMP_DIR/mbt_campaign.ir.json"
  (
    cd "$REPO_ROOT/packages/qntgen_mbt"
    run_dart_generate \
      --ir "$TMP_DIR/mbt_campaign.ir.json" \
      --out "$TMP_DIR/selfhost-gen"
  )
  diff -u "$REPO_ROOT/packages/qntgen_mbt/lib/src/generated/mbt_campaign.g.dart" "$TMP_DIR/selfhost-gen/mbt_campaign.g.dart"

  local trace_dir_campaign="$TMP_DIR/traces-mbt-campaign"
  mkdir -p "$trace_dir_campaign"
  run_quint run "$REPO_ROOT/specs/mbt_campaign.qnt" --main mbt_campaign --mbt \
    --seed=0x42 --max-steps=30 --n-traces=20 --max-samples=200 \
    --out-itf="$trace_dir_campaign/mbt_campaign_{seq}.itf.json"
  (
    cd "$REPO_ROOT/packages/qntgen_mbt"
    run_dart_pub_get
    QUINT_MBT_CAMPAIGN_TRACE_DIR="$trace_dir_campaign" \
      run_dart_test --file test/selfhost_campaign_test.dart
  )
}

run_examples_dart_suite() {
  ensure_qntgen_built
  ensure_quint_evaluator
  ensure_generate_kernel
  start_apalache_server

  for ex in "${EXAMPLES[@]}"; do
    echo "==> 5. Example E2E (Apalache + IR + Dart): $ex"
    local spec_rel="examples/$ex/specs/$ex.qnt"
    local spec_abs="$REPO_ROOT/$spec_rel"
    local ex_dir="$REPO_ROOT/examples/$ex"
    local ex_inv
    ex_inv="$(example_invariant "$ex")"

    # Official Quint invariant / simulation check
    run_quint run "$spec_abs" --main "$ex" --invariant="$ex_inv" --max-steps=30 --seed=0x42 --max-samples=100
    verify_quint "$spec_abs" --main "$ex" --invariants "$ex_inv"

    # Frontend check & deterministic IR compilation
    node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" check "$spec_rel" --main "$ex"
    node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "$spec_rel" --main "$ex" --out "$TMP_DIR/$ex.ir.1.json"
    node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" compile "$spec_rel" --main "$ex" --out "$TMP_DIR/$ex.ir.2.json"
    cmp -s "$TMP_DIR/$ex.ir.1.json" "$TMP_DIR/$ex.ir.2.json"

    # Deterministic Dart + harness generation & committed artifact diff check
    local gen1="$TMP_DIR/$ex-gen1"
    local gen2="$TMP_DIR/$ex-gen2"
    (
      cd "$ex_dir"
      run_dart_generate \
        --ir "$TMP_DIR/$ex.ir.1.json" \
        --out "$gen1/lib/generated" \
        --test-out "$gen1/test/generated" \
        --package-name "${ex}_example"
      run_dart_generate \
        --ir "$TMP_DIR/$ex.ir.1.json" \
        --out "$gen2/lib/generated" \
        --test-out "$gen2/test/generated" \
        --package-name "${ex}_example"
    )
    diff -ru "$gen1" "$gen2"
    diff -ru "$ex_dir/lib/generated" "$gen1/lib/generated"
    diff -ru "$ex_dir/test/generated" "$gen1/test/generated"

    # Official Quint oracle ITF trace generation
    ensure_example_traces "$ex"

    # Dart analyze, format check, and full MBT + usage test suite
    (
      cd "$ex_dir"
      run_dart_pub_get
      run_dart analyze
      run_dart format --output=none --set-exit-if-changed .
      QUINT_MBT_TRACE_DIR="$TMP_DIR/traces-$ex" run_dart_test
    )
  done
}

check_swift_prereqs() {
  if ! command -v swift >/dev/null 2>&1; then
    echo "Swift 6.4 or newer is required for Swift target conformance." >&2
    exit 1
  fi
  swift --version

  if command -v xcode-select >/dev/null 2>&1 && command -v xcrun >/dev/null 2>&1; then
    local xcode_dev_dir
    xcode_dev_dir="$(xcode-select -p 2>/dev/null || true)"
    if [ -n "$xcode_dev_dir" ]; then
      local xcode_contents
      xcode_contents="$(cd "$xcode_dev_dir/.." 2>/dev/null && pwd || true)"
      local xcode_plugin_api="$xcode_contents/SharedFrameworks/SwiftPM.framework/Versions/A/SharedSupport/PluginAPI"
      if [ -d "$xcode_plugin_api/XcodeProjectPlugin.swiftmodule" ]; then
        echo "==> Swift plugin Xcode API typecheck"
        xcrun swiftc -typecheck -parse-as-library -module-name QntgenBuildPlugin \
          -package-description-version 6.0 -I "$xcode_plugin_api" \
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
}

run_swift_suite() {
  ensure_qntgen_built
  ensure_quint_evaluator

  for ex in "${EXAMPLES[@]}"; do
    echo "==> Swift backend: example $ex"
    local spec_rel="examples/$ex/specs/$ex.qnt"
    local swift_module
    swift_module="$(swift_module_name "$ex")"
    local swift_gen1="$TMP_DIR/$ex-swift1"
    local swift_gen2="$TMP_DIR/$ex-swift2"
    node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$spec_rel" --main "$ex" --target swift \
      --out "$swift_gen1/Sources/$swift_module" \
      --test-out "$swift_gen1/Tests/${swift_module}Tests" --swift-module "$swift_module"
    node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$spec_rel" --main "$ex" --target swift \
      --out "$swift_gen2/Sources/$swift_module" \
      --test-out "$swift_gen2/Tests/${swift_module}Tests" --swift-module "$swift_module"
    diff -ru "$swift_gen1" "$swift_gen2"
    collect_swift_package "$swift_gen1" "$swift_module"
    ensure_example_traces "$ex"
  done

  echo "==> Swift backend: arbitrary-precision arithmetic and MBT conformance"
  local swift_arithmetic_spec="tests/fixtures/swift/arithmetic.qnt"
  local swift_arithmetic_module
  swift_arithmetic_module="$(swift_module_name swift_arithmetic)"
  local swift_arithmetic_gen1="$TMP_DIR/swift-arithmetic1"
  local swift_arithmetic_gen2="$TMP_DIR/swift-arithmetic2"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_arithmetic_spec" \
    --main swift_arithmetic --target swift \
    --out "$swift_arithmetic_gen1/Sources/$swift_arithmetic_module" \
    --test-out "$swift_arithmetic_gen1/Tests/${swift_arithmetic_module}Tests" \
    --swift-module "$swift_arithmetic_module"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_arithmetic_spec" \
    --main swift_arithmetic --target swift \
    --out "$swift_arithmetic_gen2/Sources/$swift_arithmetic_module" \
    --test-out "$swift_arithmetic_gen2/Tests/${swift_arithmetic_module}Tests" \
    --swift-module "$swift_arithmetic_module"
  diff -ru "$swift_arithmetic_gen1" "$swift_arithmetic_gen2"
  collect_swift_package "$swift_arithmetic_gen1" "$swift_arithmetic_module"

  local swift_arithmetic_traces="$TMP_DIR/traces-swift-arithmetic"
  mkdir -p "$swift_arithmetic_traces"
  run_quint run "$swift_arithmetic_spec" --main swift_arithmetic --mbt \
    --seed=0x42 --max-steps=10 --n-traces=5 --max-samples=100 \
    --out-itf="$swift_arithmetic_traces/{seq}.itf.json"

  echo "==> Swift backend: exact Unicode string equality"
  local swift_unicode_spec="tests/fixtures/swift/unicode_strings.qnt"
  local swift_unicode_module
  swift_unicode_module="$(swift_module_name swift_unicode_strings)"
  local swift_unicode_gen1="$TMP_DIR/swift-unicode1"
  local swift_unicode_gen2="$TMP_DIR/swift-unicode2"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_unicode_spec" \
    --main swift_unicode_strings --target swift \
    --out "$swift_unicode_gen1/Sources/$swift_unicode_module" \
    --test-out "$swift_unicode_gen1/Tests/${swift_unicode_module}Tests" \
    --swift-module "$swift_unicode_module"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_unicode_spec" \
    --main swift_unicode_strings --target swift \
    --out "$swift_unicode_gen2/Sources/$swift_unicode_module" \
    --test-out "$swift_unicode_gen2/Tests/${swift_unicode_module}Tests" \
    --swift-module "$swift_unicode_module"
  diff -ru "$swift_unicode_gen1" "$swift_unicode_gen2"
  collect_swift_package "$swift_unicode_gen1" "$swift_unicode_module"

  local swift_unicode_traces="$TMP_DIR/traces-swift-unicode-strings"
  mkdir -p "$swift_unicode_traces"
  run_quint run "$swift_unicode_spec" --main swift_unicode_strings --mbt \
    --seed=0x42 --max-steps=10 --n-traces=5 --max-samples=100 \
    --out-itf="$swift_unicode_traces/{seq}.itf.json"

  echo "==> Swift backend: fields named hasher do not shadow the hash parameter"
  local swift_hasher_spec="tests/fixtures/swift/hasher_field.qnt"
  local swift_hasher_module
  swift_hasher_module="$(swift_module_name swift_hasher_field)"
  local swift_hasher_gen1="$TMP_DIR/swift-hasher1"
  local swift_hasher_gen2="$TMP_DIR/swift-hasher2"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_hasher_spec" \
    --main swift_hasher_field --target swift \
    --out "$swift_hasher_gen1/Sources/$swift_hasher_module" \
    --test-out "$swift_hasher_gen1/Tests/${swift_hasher_module}Tests" \
    --swift-module "$swift_hasher_module"
  node "$REPO_ROOT/packages/qntgen/dist/cli/index.js" generate "$swift_hasher_spec" \
    --main swift_hasher_field --target swift \
    --out "$swift_hasher_gen2/Sources/$swift_hasher_module" \
    --test-out "$swift_hasher_gen2/Tests/${swift_hasher_module}Tests" \
    --swift-module "$swift_hasher_module"
  diff -ru "$swift_hasher_gen1" "$swift_hasher_gen2"
  collect_swift_package "$swift_hasher_gen1" "$swift_hasher_module"

  echo "==> SwiftPM build plugin: generated code stays in build output and models coexist"
  local swift_plugin_app="$TMP_DIR/swift-plugin-app"
  local swift_plugin_package_id="${REPO_ROOT##*/}"
  mkdir -p "$swift_plugin_app/Specs" "$swift_plugin_app/Sources/PluginSmokeApp" "$swift_plugin_app/Tests/PluginSmokeAppTests"
  cp "$REPO_ROOT/examples/ledger/specs/ledger.qnt" "$swift_plugin_app/Specs/ledger.qnt"
  sed 's/^module ledger {/module ledger_copy {/' "$REPO_ROOT/examples/ledger/specs/ledger.qnt" \
    > "$swift_plugin_app/Specs/ledger_copy.qnt"
  cat > "$swift_plugin_app/qntgen.json" <<'QNTGEN_CONFIG'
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
  cat > "$swift_plugin_app/Package.swift" <<SWIFT_PLUGIN_PACKAGE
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
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "$swift_plugin_package_id")],
    ),
    .testTarget(
      name: "PluginSmokeAppTests",
      dependencies: ["PluginSmokeApp", .product(name: "BigInt", package: "BigInt")],
      plugins: [.plugin(name: "QntgenBuildPlugin", package: "$swift_plugin_package_id")],
    ),
  ],
)
SWIFT_PLUGIN_PACKAGE
  cat > "$swift_plugin_app/Sources/PluginSmokeApp/placeholder.swift" <<'SWIFT_APP_SOURCE'
public enum PluginSmokeAppMarker {}
SWIFT_APP_SOURCE
  cat > "$swift_plugin_app/Tests/PluginSmokeAppTests/GeneratedModelsTest.swift" <<'SWIFT_APP_TEST'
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
    swift test --package-path "$swift_plugin_app" --jobs 2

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

  cat "$REPO_ROOT/tests/fixtures/swift/trace_validation.swift" >> "$SWIFT_ROOT/Tests/CounterTests/counter_mbt_tests.swift"
  mkdir "$TMP_DIR/traces-counter/subdirectory.json"
  QUINT_MBT_TRACE_DIR_COUNTER="$TMP_DIR/traces-counter" \
  QUINT_MBT_TRACE_DIR_TURNSTILE="$TMP_DIR/traces-turnstile" \
  QUINT_MBT_TRACE_DIR_SWAP="$TMP_DIR/traces-swap" \
  QUINT_MBT_TRACE_DIR_PARAMETERIZED_COUNTER="$TMP_DIR/traces-parameterized_counter" \
  QUINT_MBT_TRACE_DIR_ASYNC_REQUEST="$TMP_DIR/traces-async_request" \
  QUINT_MBT_TRACE_DIR_LEDGER="$TMP_DIR/traces-ledger" \
  QUINT_MBT_TRACE_DIR_SWIFT_ARITHMETIC="$swift_arithmetic_traces" \
  QUINT_MBT_TRACE_DIR_SWIFT_UNICODE_STRINGS="$swift_unicode_traces" \
    swift test --package-path "$SWIFT_ROOT" --quiet

  local counter_partial_traces="$TMP_DIR/traces-counter-partial"
  mkdir -p "$counter_partial_traces"
  run_quint run "$REPO_ROOT/examples/counter/specs/counter.qnt" --main counter --mbt \
    --seed=0x42 --max-steps=1 --n-traces=1 --max-samples=100 \
    --out-itf="$counter_partial_traces/{seq}.itf.json"
  if QUINT_MBT_TRACE_DIR_COUNTER="$counter_partial_traces" \
    swift test --package-path "$SWIFT_ROOT" --filter CounterMBTTests \
    >"$TMP_DIR/swift-partial-require.log" 2>&1; then
    echo "Swift MBT conformance unexpectedly passed without all actions covered" >&2
    exit 1
  fi
  grep -q "Quint traces did not cover all actions" "$TMP_DIR/swift-partial-require.log"
  QUINT_MBT_ALLOW_UNCOVERED=true \
  QUINT_MBT_TRACE_DIR_COUNTER="$counter_partial_traces" \
    swift test --package-path "$SWIFT_ROOT" --filter CounterMBTTests --quiet
}

run_mutation_suite() {
  ensure_qntgen_built
  ensure_quint_evaluator

  if [ -f "$REPO_ROOT/tests/mutation/pubspec.yaml" ]; then
    echo "==> 7. Generated-code mutation negative control tests"
    (
      cd "$REPO_ROOT/tests/mutation"
      run_dart_pub_get
      run_dart analyze
      run_dart format --output=none --set-exit-if-changed .
      run_dart_test
    )
  fi

  echo "==> 8. Source-level mutation testing (qntgen, qntgen_dart, qntgen_mbt)"
  node "$REPO_ROOT/scripts/mutation_test.mjs"
}

case "$SUITE" in
  all)
    check_swift_prereqs
    run_frontend_suite
    run_dart_packages_suite
    run_formal_specs_suite
    run_examples_dart_suite
    run_swift_suite
    run_mutation_suite
    echo "==> All E2E conformance, formal verification, PBT, and mutation checks passed!"
    ;;
  frontend)
    run_frontend_suite
    echo "==> Frontend suite passed!"
    ;;
  dart-packages)
    run_dart_packages_suite
    echo "==> Dart packages & conformance suite passed!"
    ;;
  formal-specs)
    run_formal_specs_suite
    echo "==> Formal specs & self-hosting suite passed!"
    ;;
  examples-dart)
    run_examples_dart_suite
    echo "==> Examples (Apalache + IR + Dart) suite passed!"
    ;;
  swift)
    check_swift_prereqs
    run_swift_suite
    echo "==> Swift backend & build plugin suite passed!"
    ;;
  mutation)
    run_mutation_suite
    echo "==> Mutation testing suite passed!"
    ;;
esac
