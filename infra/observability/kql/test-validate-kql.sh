#!/usr/bin/env bash
# Offline tests for validate-kql.sh (AB#940). Copies the query pack to a temporary
# directory, breaks one thing at a time, and checks that the validator rejects it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
validator="$here/validate-kql.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

passed=0
failed=0

fresh() {
  rm -rf "$work/pack"
  mkdir -p "$work/pack"
  cp "$here"/*.kql "$work/pack/"
}

expect_pass() {
  local label="$1"
  if bash "$validator" "$work/pack" > "$work/out" 2>&1; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label"; cat "$work/out"; failed=$((failed + 1))
  fi
}

expect_fail() {
  local label="$1" needle="$2"
  if bash "$validator" "$work/pack" > "$work/out" 2>&1; then
    echo "FAIL: $label (validator accepted it)"; failed=$((failed + 1))
  elif grep -qF -- "$needle" "$work/out"; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label (message '$needle' not found)"; cat "$work/out"; failed=$((failed + 1))
  fi
}

fresh
expect_pass "query pack as committed"

fresh
sed -i '/^\/\/ description:/d' "$work/pack/aks-pod-restarts.kql"
expect_fail "missing description header" "missing header '// description:'"

fresh
sed -i 's#^// category: aks#// category: misc#' "$work/pack/aks-pod-restarts.kql"
expect_fail "unknown category" "unknown category 'misc'"

fresh
sed -i 's#^// tables: KubePodInventory#// tables: KubeNodeInventory#' "$work/pack/aks-pod-restarts.kql"
expect_fail "declared table not used" "declared table 'KubeNodeInventory' is not referenced"

fresh
echo "| extend broken = (1" >> "$work/pack/distributed-traces.kql"
expect_fail "unclosed parenthesis" "unclosed ("

fresh
echo '| where name == "unterminated' >> "$work/pack/distributed-traces.kql"
expect_fail "unterminated string" "unterminated string"

fresh
echo ".drop table requests" >> "$work/pack/distributed-traces.kql"
expect_fail "management command" "management command"

fresh
echo '// password = "example"' >> "$work/pack/distributed-traces.kql"
expect_fail "possible secret" "possible secret assignment"

fresh
echo "// 12345678-1234-1234-1234-123456789abc" >> "$work/pack/distributed-traces.kql"
expect_fail "GUID" "GUID found"

fresh
rm -f "$work/pack"/*.kql
expect_fail "empty directory" "No .kql files found"

if bash "$validator" "$work/does-not-exist" > "$work/out" 2>&1; then
  echo "FAIL: missing directory accepted"; failed=$((failed + 1))
else
  echo "PASS: missing directory"; passed=$((passed + 1))
fi

echo "KQL validator tests: $passed passed, $failed failed."
(( failed == 0 ))
