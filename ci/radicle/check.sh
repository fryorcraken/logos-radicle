#!/usr/bin/env bash
# The checks a Radicle CI job runs: the Lint, QML and Rust jobs of ci.yml.
#
# The adapter runs this from the default branch, without a network, with the
# commit under test in /work/src and fetch.sh's downloads in place. Every check
# runs even when an earlier one failed, so one job reports everything.
set -uo pipefail

cd /work/src || exit 1
export CARGO_HOME=/cache/cargo CARGO_TARGET_DIR=/cache/target CARGO_NET_OFFLINE=true
export REQUIRE_QML_LINT=1 REQUIRE_QML_TESTS=1 OPENSPEC_TELEMETRY=0
manifest=radicle/rust-ffi/Cargo.toml
failed=()

check() {
  local name=$1
  shift
  echo "== $name"
  if "$@"; then echo "== $name: ok"; else echo "== $name: FAILED"; failed+=("$name"); fi
}

# A runner that exits 0 having run nothing has passed twice in this repository,
# so the test steps also count what was reported.
qml_tests() {
  local specs totals
  sh radicle-ui/tests/run-qml-tests.sh | tee /tmp/qml.log || return 1
  specs=$(find radicle-ui/tests -name 'tst_*.qml' | wc -l)
  totals=$(grep -cE '^Totals: [0-9]+ passed' /tmp/qml.log)
  echo "spec files: $specs, Totals lines: $totals"
  [ "$totals" -eq "$specs" ]
}

rust_tests() {
  local passed
  cargo test --locked --manifest-path "$manifest" | tee /tmp/cargo.log || return 1
  passed=$(awk '/^test result: ok\./ { n += $4 } END { print n + 0 }' /tmp/cargo.log)
  echo "tests passed: $passed"
  [ "$passed" -ge 28 ]
}

check "metadata" python3 .github/scripts/check-metadata.py
check "stack pins" python3 .github/scripts/check-stack-pins.py
check "QML conventions" sh .github/scripts/check-qml-conventions.sh
check "OpenSpec" /work/openspec/node_modules/.bin/openspec validate --specs --strict --no-interactive
check "QML syntax" sh radicle-ui/tests/check-qml-syntax.sh
check "qmllint" sh radicle-ui/tests/lint-qml.sh
check "QML tests" qml_tests
check "Rust format" cargo fmt --manifest-path "$manifest" --check
check "Clippy" cargo clippy --locked --manifest-path "$manifest" --all-targets -- -D warnings
check "Rust tests" rust_tests

if [ ${#failed[@]} -gt 0 ]; then
  printf 'failed: %s\n' "${failed[@]}"
  exit 1
fi
echo "all checks passed"
