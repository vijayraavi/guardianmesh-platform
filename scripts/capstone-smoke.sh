#!/usr/bin/env bash
# Capstone end-to-end offline smoke verification (AB#949).
# Runs the contract suite in tests/test_capstone_contracts.py, the service unit
# tests and the offline Microsoft Foundry evaluation harness, then prints a
# summary. Offline only: starts local processes on 127.0.0.1, never calls Azure,
# never builds or pushes images. Cost impact: Rs 0.
#
# Usage: bash scripts/capstone-smoke.sh [repo-root]
# Environment:
#   PYTHON   Python interpreter with pytest, fastapi, uvicorn and httpx
#            (default: services/sustainability/.venv/bin/python if present, else python3)
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$root"

if [[ -n "${PYTHON:-}" ]]; then
  py="$PYTHON"
elif [[ -x services/sustainability/.venv/bin/python ]]; then
  py="services/sustainability/.venv/bin/python"
else
  py="python3"
fi

passed=0
failed=0
skipped=0

run_step() {
  local label="$1"; shift
  echo "==> $label"
  if "$@"; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label"; failed=$((failed + 1))
  fi
}

skip_step() {
  echo "SKIP: $1"; skipped=$((skipped + 1))
}

echo "GuardianMesh capstone smoke verification (offline)"
echo "Repository: $root"
echo "Python: $py ($("$py" --version 2>&1))"

if "$py" -c "import pytest, fastapi, uvicorn, httpx" >/dev/null 2>&1; then
  run_step "contract and smoke suite (tests/test_capstone_contracts.py)" \
    "$py" -m pytest -q -p no:cacheprovider tests/test_capstone_contracts.py
  run_step "Sustainability unit tests" \
    bash -c "cd services/sustainability && '$py' -m pytest -q -p no:cacheprovider"
  run_step "Microsoft Foundry orchestrator unit tests" \
    bash -c "cd services/foundry-orchestrator && '$py' -m pytest -q -p no:cacheprovider"
  run_step "Microsoft Foundry orchestrator offline evaluation harness" \
    bash -c "cd services/foundry-orchestrator && '$py' -m evals.run_evals"
else
  echo "FAIL: $py is missing pytest, fastapi, uvicorn or httpx (install services/sustainability/requirements-dev.txt)"
  failed=$((failed + 1))
fi

if command -v go >/dev/null 2>&1; then
  run_step "SafeRoute go vet" bash -c "cd services/saferoute && go vet ./..."
  run_step "SafeRoute go test" bash -c "cd services/saferoute && go test ./..."
else
  skip_step "SafeRoute Go checks (go toolchain not installed)"
fi

echo "==> non-root Dockerfile invariant"
nonroot_problems=0
while IFS= read -r df; do
  user=$(grep -iE '^[[:space:]]*USER[[:space:]]+' "$df" | tail -n 1 | awk '{print $2}' || true)
  name="${user%%:*}"
  if [[ -z "$user" || "$name" == "root" || "$name" == "0" ]]; then
    echo "  FAIL $df: final USER is '${user:-<none>}'"
    nonroot_problems=$((nonroot_problems + 1))
  else
    echo "  OK $df: final USER $user"
  fi
done < <(find . -name Dockerfile -not -path '*/node_modules/*' -not -path './.git/*' | sed 's|^\./||' | sort)
if (( nonroot_problems == 0 )); then
  echo "PASS: non-root Dockerfile invariant"; passed=$((passed + 1))
else
  echo "FAIL: non-root Dockerfile invariant"; failed=$((failed + 1))
fi

echo
echo "Summary: $passed passed, $failed failed, $skipped skipped. Azure spend: Rs 0."
if (( failed > 0 )); then
  exit 1
fi
