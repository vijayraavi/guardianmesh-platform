#!/usr/bin/env bash
# FinOps and ephemeral TTL cost-governance audit (AB#942).
# Read-only and offline: it inspects repository files only and never calls Azure.
#
# Checks:
#   1. Budget guardrail: MONTHLY_BUDGET_INR (default 8000) is a positive number no
#      greater than the subscription limit of 8000 INR per month (GST inclusive).
#   2. Every ephemeral parameter file (infra/envs/*/*.bicepparam) sets ttlHours to a
#      whole number between 1 and MAX_TTL_HOURS (default 4), and does not turn on an
#      optional billable module (deployDataTier, deployObservability).
#   3. The shared ephemeral template tags resources with lifecycle=ephemeral,
#      ttlHours and expiresAtUtc, keeps ttlHours within 1..24, and defaults
#      deployDataTier to false.
#   4. Optional modules default to off: every "param deploy<Name> bool" defaults to false.
#   5. The persistent core is tagged lifecycle=persistent and carries no TTL tags.
#   6. No legacy billable services (classic Azure Cache for Redis, classic Azure CDN)
#      are declared in infra/.
#
# Usage: bash scripts/finops-audit.sh [repo-root]
# Environment: MONTHLY_BUDGET_INR (default 8000), MAX_TTL_HOURS (default 4)
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
budget="${MONTHLY_BUDGET_INR:-8000}"
max_ttl="${MAX_TTL_HOURS:-4}"
limit=8000

if [[ ! -d "$root/infra" ]]; then
  echo "infra directory not found under: $root" >&2
  exit 2
fi

problems=0
checks=0
pass() { checks=$((checks + 1)); echo "PASS: $1"; }
fail() { checks=$((checks + 1)); problems=$((problems + 1)); echo "FAIL: $1"; }

# 1. Budget guardrail
if [[ "$budget" =~ ^[0-9]+$ ]] && (( budget > 0 )) && (( budget <= limit )); then
  pass "monthly budget guardrail is INR ${budget} (limit INR ${limit}, GST inclusive)"
else
  fail "monthly budget guardrail '${budget}' must be a whole number from 1 to ${limit} INR"
fi

# 2. Ephemeral parameter files
shopt -s nullglob
params=("$root"/infra/envs/*/*.bicepparam)
if (( ${#params[@]} == 0 )); then
  fail "no ephemeral parameter files found in infra/envs"
fi
for f in "${params[@]}"; do
  rel="${f#"$root"/}"
  ttl="$(sed -nE 's/^[[:space:]]*param[[:space:]]+ttlHours[[:space:]]*=[[:space:]]*([0-9]+)[[:space:]]*$/\1/p' "$f" | head -n1)"
  if [[ -z "$ttl" ]]; then
    fail "$rel does not set ttlHours"
  elif (( ttl < 1 || ttl > max_ttl )); then
    fail "$rel sets ttlHours=${ttl}, outside 1..${max_ttl}"
  else
    pass "$rel sets ttlHours=${ttl}"
  fi
  for flag in deployDataTier deployObservability; do
    if grep -qE "^[[:space:]]*param[[:space:]]+${flag}[[:space:]]*=[[:space:]]*true" "$f"; then
      fail "$rel enables optional billable module ${flag}"
    fi
  done
done

# 3. Shared ephemeral template
tmpl="$root/infra/envs/dev/main.bicep"
if [[ ! -f "$tmpl" ]]; then
  fail "shared ephemeral template infra/envs/dev/main.bicep is missing"
else
  for tag in "lifecycle: 'ephemeral'" "ttlHours: string(ttlHours)" "expiresAtUtc: expiresAtUtc"; do
    if grep -qF "$tag" "$tmpl"; then
      pass "shared ephemeral template writes tag ${tag%%:*}"
    else
      fail "shared ephemeral template is missing tag ${tag}"
    fi
  done
  if grep -qE '^@maxValue\(24\)' "$tmpl" && grep -qE '^param ttlHours int = 4' "$tmpl"; then
    pass "shared ephemeral template defaults ttlHours to 4 with a maximum of 24"
  else
    fail "shared ephemeral template must default ttlHours to 4 and cap it at 24"
  fi
  if grep -qE '^param deployDataTier bool = false' "$tmpl"; then
    pass "shared ephemeral template keeps deployDataTier off by default"
  else
    fail "shared ephemeral template must default deployDataTier to false"
  fi
fi

# 4. Optional modules default to off
while IFS= read -r line; do
  file="${line%%:*}"
  decl="${line#*:}"
  decl="${decl#*:}"
  rel="${file#"$root"/}"
  if [[ "$decl" =~ =[[:space:]]*false[[:space:]]*$ ]]; then
    pass "$rel: ${decl#"${decl%%[![:space:]]*}"}"
  else
    fail "$rel: optional module flag is not off by default: ${decl#"${decl%%[![:space:]]*}"}"
  fi
done < <(grep -rnE '^[[:space:]]*param[[:space:]]+deploy[A-Za-z]*[[:space:]]+bool' "$root/infra" --include='*.bicep' || true)

# 5. Persistent core
core="$root/infra/core/main.bicep"
if [[ -f "$core" ]] && grep -qF "lifecycle: 'persistent'" "$core"; then
  pass "persistent core is tagged lifecycle=persistent"
else
  fail "persistent core must be tagged lifecycle=persistent"
fi
if [[ -f "$core" ]] && grep -qE 'expiresAtUtc|ttlHours' "$core"; then
  fail "persistent core must not carry TTL tags"
elif [[ -f "$core" ]]; then
  pass "persistent core carries no TTL tags"
fi

# 6. Legacy services
if grep -rqiE "Microsoft\.Cache/Redis@|Microsoft\.Cdn/profiles@" "$root/infra" --include='*.bicep'; then
  fail "legacy service declared in infra (classic Azure Cache for Redis or classic Azure CDN)"
else
  pass "no legacy billable services declared in infra"
fi

echo "FinOps audit: $checks checks, $problems failures."
if (( problems > 0 )); then
  exit 1
fi
