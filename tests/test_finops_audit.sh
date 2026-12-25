#!/usr/bin/env bash
# Offline tests for scripts/finops-audit.sh (AB#942).
# Copies infra/ into a temporary directory, changes one thing at a time, and
# checks that the audit passes or fails as expected. Never calls Azure.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
audit="$root/scripts/finops-audit.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

passed=0
failed=0

fresh() {
  rm -rf "$work/repo"
  mkdir -p "$work/repo"
  cp -R "$root/infra" "$work/repo/infra"
}

expect_pass() {
  local label="$1"; shift
  if env "$@" bash "$audit" "$work/repo" > "$work/out" 2>&1; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label"; cat "$work/out"; failed=$((failed + 1))
  fi
}

expect_fail() {
  local label="$1" needle="$2"; shift 2
  if env "$@" bash "$audit" "$work/repo" > "$work/out" 2>&1; then
    echo "FAIL: $label (audit passed)"; failed=$((failed + 1))
  elif grep -qF -- "$needle" "$work/out"; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label (message '$needle' not found)"; cat "$work/out"; failed=$((failed + 1))
  fi
}

fresh
expect_pass "repository as committed"

fresh
expect_pass "lower budget guardrail" MONTHLY_BUDGET_INR=5000

fresh
expect_fail "budget above INR 8000" "must be a whole number from 1 to 8000" MONTHLY_BUDGET_INR=9000

fresh
expect_fail "non-numeric budget" "must be a whole number" MONTHLY_BUDGET_INR=eight

fresh
sed -i 's/^param ttlHours = 4/param ttlHours = 12/' "$work/repo/infra/envs/stg/stg.bicepparam"
expect_fail "ttlHours above the 4-hour policy" "infra/envs/stg/stg.bicepparam sets ttlHours=12"

fresh
sed -i 's/^param ttlHours = 4/param ttlHours = 12/' "$work/repo/infra/envs/stg/stg.bicepparam"
expect_pass "longer ttl allowed when policy is relaxed" MAX_TTL_HOURS=12

fresh
sed -i '/^param ttlHours/d' "$work/repo/infra/envs/prod/prod.bicepparam"
expect_fail "missing ttlHours" "infra/envs/prod/prod.bicepparam does not set ttlHours"

fresh
echo "param deployDataTier = true" >> "$work/repo/infra/envs/dev/dev.bicepparam"
expect_fail "data tier enabled in a parameter file" "enables optional billable module deployDataTier"

fresh
sed -i "s/lifecycle: 'ephemeral'/lifecycle: 'temporary'/" "$work/repo/infra/envs/dev/main.bicep"
expect_fail "missing lifecycle=ephemeral tag" "missing tag lifecycle: 'ephemeral'"

fresh
sed -i "/expiresAtUtc: expiresAtUtc/d" "$work/repo/infra/envs/dev/main.bicep"
expect_fail "missing expiresAtUtc tag" "missing tag expiresAtUtc: expiresAtUtc"

fresh
sed -i 's/^param deployDataTier bool = false/param deployDataTier bool = true/' "$work/repo/infra/envs/dev/main.bicep"
expect_fail "data tier on by default" "must default deployDataTier to false"

fresh
sed -i 's/^param deployObservability bool = false/param deployObservability bool = true/' "$work/repo/infra/modules/observability/observability.bicep"
expect_fail "observability on by default" "optional module flag is not off by default"

fresh
sed -i "s/lifecycle: 'persistent'/lifecycle: 'ephemeral'/" "$work/repo/infra/core/main.bicep"
expect_fail "core not tagged persistent" "persistent core must be tagged lifecycle=persistent"

fresh
echo "resource legacy 'Microsoft.Cache/Redis@2024-01-01' = { name: 'legacy' }" >> "$work/repo/infra/core/main.bicep"
expect_fail "legacy cache declared" "legacy service declared"

fresh
rm -rf "$work/repo/infra/envs"
expect_fail "no parameter files" "no ephemeral parameter files"

if bash "$audit" "$work/missing" > "$work/out" 2>&1; then
  echo "FAIL: missing root accepted"; failed=$((failed + 1))
else
  echo "PASS: missing root"; passed=$((passed + 1))
fi

echo "FinOps audit tests: $passed passed, $failed failed."
(( failed == 0 ))
