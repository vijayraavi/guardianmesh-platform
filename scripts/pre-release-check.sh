#!/usr/bin/env bash
# Offline pre-release gate for GuardianMesh v1.0.0 (AB#950).
# Checks that the repository is ready to be tagged: required release files are
# present, CHANGELOG.md has an entry, every service Dockerfile ends with a
# non-root USER, GitHub Actions are pinned to 40-character commit SHAs, no
# merge-conflict markers or private key blocks are committed, Bicep parameter
# files keep the ephemeral TTL policy, and the service unit tests pass.
#
# Read-only and offline: never calls Azure or GitHub, never creates tags or
# releases. Cost impact: Rs 0.
#
# Usage: bash scripts/pre-release-check.sh [repo-root]
# Environment:
#   RELEASE_VERSION   version being prepared (default: v1.0.0)
#   SKIP_UNIT_TESTS   set to 1 to skip pytest and go test (default: 0)
#   PYTHON            Python interpreter used for pytest (default: python3)
#   STRICT_CHANGELOG  set to 1 to fail, instead of warn, when CHANGELOG.md has
#                     no section for RELEASE_VERSION (default: 0)
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$root"

release="${RELEASE_VERSION:-v1.0.0}"
skip_tests="${SKIP_UNIT_TESTS:-0}"
strict_changelog="${STRICT_CHANGELOG:-0}"
py="${PYTHON:-python3}"

if [[ ! "$release" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "RELEASE_VERSION must look like vMAJOR.MINOR.PATCH (got '$release')" >&2
  exit 2
fi

failures=0
warnings=0
passes=0

pass() { echo "PASS: $*"; passes=$((passes + 1)); }
fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
warn() { echo "WARN: $*"; warnings=$((warnings + 1)); }

echo "GuardianMesh pre-release gate for $release"
echo "Repository: $root"

# 1. Required release files.
for f in README.md CHANGELOG.md SECURITY.md AGENTS.md; do
  if [[ -s "$f" ]]; then pass "$f is present"; else fail "$f is missing or empty"; fi
done

# 2. CHANGELOG entry.
if [[ -f CHANGELOG.md ]]; then
  version_number="${release#v}"
  if grep -qE "^#+ .*v?${version_number//./\\.}([^0-9]|$)" CHANGELOG.md; then
    pass "CHANGELOG.md mentions $release"
  elif [[ "$strict_changelog" == "1" ]]; then
    fail "CHANGELOG.md has no section for $release"
  else
    warn "CHANGELOG.md has no section for $release yet (add one before tagging)"
  fi
fi

# 3. Non-root container images.
dockerfiles=$(find . -name Dockerfile -not -path '*/node_modules/*' -not -path './.git/*' | sed 's|^\./||' | sort)
if [[ -z "$dockerfiles" ]]; then
  fail "no Dockerfiles found"
else
  while IFS= read -r df; do
    user=$(grep -iE '^[[:space:]]*USER[[:space:]]+' "$df" | tail -n 1 | awk '{print $2}' || true)
    name="${user%%:*}"
    if [[ -z "$user" || "$name" == "root" || "$name" == "0" ]]; then
      fail "$df final USER is '${user:-<none>}' (must be non-root)"
    else
      pass "$df final USER $user"
    fi
  done <<< "$dockerfiles"
fi

# 4. GitHub Actions pinned to full commit SHAs, with least-privilege permissions.
if [[ -f scripts/check-action-pins.sh ]]; then
  if out=$(bash scripts/check-action-pins.sh 2>&1); then
    pass "GitHub Actions are pinned to 40-character commit SHAs"
  else
    fail "GitHub Actions pin check failed"
    printf '%s\n' "$out" | sed 's/^/    /'
  fi
else
  fail "scripts/check-action-pins.sh is missing"
fi

# 5. No unresolved merge-conflict markers in tracked text files.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if conflicts=$(git grep -nE '^(<<<<<<< |>>>>>>> |=======$)' -- . ':!*.png' ':!*.gif' 2>/dev/null) && [[ -n "$conflicts" ]]; then
    fail "merge-conflict markers found"
    printf '%s\n' "$conflicts" | sed 's/^/    /'
  else
    pass "no merge-conflict markers"
  fi
else
  warn "not a git checkout; merge-conflict marker check skipped"
fi

# 6. No private key blocks committed.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if keys=$(git grep -lE -- '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----' -- . 2>/dev/null) && [[ -n "$keys" ]]; then
    fail "private key block found in: $(printf '%s' "$keys" | tr '\n' ' ')"
  else
    pass "no private key blocks committed"
  fi
fi

# 7. Ephemeral TTL policy in Bicep parameter files.
ttl_problems=0
ttl_files=0
while IFS= read -r p; do
  ttl_files=$((ttl_files + 1))
  if grep -qE '^param ttlHours' "$p"; then
    ttl=$(grep -E '^param ttlHours' "$p" | head -n 1 | sed -E 's/^param ttlHours *= *([0-9]+).*/\1/')
    if [[ ! "$ttl" =~ ^[0-9]+$ ]] || (( ttl < 1 || ttl > 4 )); then
      fail "$p sets ttlHours=$ttl (policy: 1 to 4)"
      ttl_problems=$((ttl_problems + 1))
    fi
  fi
done < <(find infra -name '*.bicepparam' 2>/dev/null | sort)
if (( ttl_files == 0 )); then
  warn "no Bicep parameter files found under infra/"
elif (( ttl_problems == 0 )); then
  pass "ephemeral ttlHours is within 1 to 4 in $ttl_files Bicep parameter file(s)"
fi

# 8. Service unit tests.
if [[ "$skip_tests" == "1" ]]; then
  warn "unit tests skipped (SKIP_UNIT_TESTS=1)"
else
  for svc in sustainability foundry-orchestrator mcp-resource-finder; do
    if [[ -d "services/$svc/tests" ]]; then
      svc_py="$py"
      if [[ -z "${PYTHON:-}" && -x "services/$svc/.venv/bin/python" ]]; then
        svc_py=".venv/bin/python"
      fi
      if (cd "services/$svc" && "$svc_py" -m pytest -q -p no:cacheprovider >/dev/null 2>&1); then
        pass "$svc pytest"
      else
        fail "$svc pytest failed (or pytest is not installed for $svc_py)"
      fi
    fi
  done
  if [[ -f services/saferoute/go.mod ]]; then
    if command -v go >/dev/null 2>&1; then
      if (cd services/saferoute && go vet ./... >/dev/null 2>&1 && go test ./... >/dev/null 2>&1); then
        pass "SafeRoute go vet and go test"
      else
        fail "SafeRoute go vet or go test failed"
      fi
    else
      warn "go toolchain not installed; SafeRoute tests skipped"
    fi
  fi
fi

echo
echo "Summary: $passes passed, $failures failed, $warnings warning(s). Azure spend: Rs 0."
if (( failures > 0 )); then
  echo "Pre-release gate: NOT READY for $release"
  exit 1
fi
echo "Pre-release gate: READY for $release"
