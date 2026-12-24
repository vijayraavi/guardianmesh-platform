#!/usr/bin/env bash
# AB#908 - Offline tests for scripts/daily-loop.sh. A fake `az` on PATH records calls,
# so no Azure login is needed and nothing in Azure is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export AZ_LOG="$TMP/az.log"

mkdir -p "$TMP/bin"
cat > "$TMP/bin/az" <<'EOF'
#!/usr/bin/env bash
echo "az $*" >> "$AZ_LOG"
case "$*" in
  "account show"*) echo "00000000-0000-0000-0000-000000000000" ;;
  "aks show"*) echo "${FAKE_AKS_STATE:-Succeeded|Running}" ;;
  "stack group show"*) exit "${FAKE_STACK_MISSING:-0}" ;;
esac
exit 0
EOF
chmod +x "$TMP/bin/az"
export PATH="$TMP/bin:$PATH"

pass=0; fail=0
check() {
  local name="$1" expected_rc="$2" pattern="$3"; shift 3
  : > "$AZ_LOG"
  local out rc
  set +e
  out="$("$@" 2>&1)"
  rc=$?
  set -e
  if [[ "$rc" == "$expected_rc" ]] && grep -qE "$pattern" <<< "$out" && ! grep -qE '^az stack group (create|delete)' "$AZ_LOG"; then
    echo "PASS: $name"; pass=$((pass + 1))
  elif [[ "$rc" == "$expected_rc" && "$pattern" == "@deployed" ]] && grep -qE '^az stack group create' "$AZ_LOG"; then
    echo "PASS: $name"; pass=$((pass + 1))
  elif [[ "$rc" == "$expected_rc" && "$pattern" == "@torndown" ]] && grep -qE '^az stack group delete .*--action-on-unmanage deleteAll' "$AZ_LOG"; then
    echo "PASS: $name"; pass=$((pass + 1))
  else
    echo "FAIL: $name (rc=$rc)"; printf '%s\n' "$out" | sed 's/^/    /'; sed 's/^/    az> /' "$AZ_LOG"
    fail=$((fail + 1))
  fi
}

S="$ROOT/scripts/daily-loop.sh"

check "default phase is plan (what-if only)" 0 'read-only stack what-if' bash "$S"
check "deploy in dry-run changes nothing" 0 'DRY RUN: would deploy' bash "$S" deploy
check "teardown in dry-run changes nothing" 0 'DRY RUN: would tear down' bash "$S" teardown
check "smoke in dry-run is skipped" 0 'smoke check skipped' bash "$S" smoke
check "deploy with DRY_RUN=false but no approvals is refused" 2 'Refusing to deploy' env DRY_RUN=false bash "$S" deploy
check "deploy with ALLOW_DEPLOY=yes but no confirm is refused" 2 'Refusing to deploy' env DRY_RUN=false ALLOW_DEPLOY=yes bash "$S" deploy
check "teardown with DRY_RUN=false but no approvals is refused" 2 'Refusing to tear down' env DRY_RUN=false CONFIRM_LOOP=run-daily-loop bash "$S" teardown
check "core resource group is refused" 1 'only uses rg-guardianmesh-dev' env RESOURCE_GROUP=rg-guardianmesh-core bash "$S" plan
check "stg resource group is refused" 1 'only uses rg-guardianmesh-dev' env RESOURCE_GROUP=rg-guardianmesh-stg bash "$S" teardown
check "invalid DRY_RUN is rejected" 1 "DRY_RUN must be" env DRY_RUN=maybe bash "$S" plan
check "unknown phase is rejected" 1 'Unknown phase' bash "$S" dance
check "all gates open: deploy runs" 0 '@deployed' env DRY_RUN=false ALLOW_DEPLOY=yes CONFIRM_LOOP=run-daily-loop bash "$S" deploy
check "all gates open: teardown uses deleteAll" 0 '@torndown' env DRY_RUN=false ALLOW_DEPLOY=yes CONFIRM_LOOP=run-daily-loop bash "$S" teardown

# Smoke failure path when running for real.
: > "$AZ_LOG"
if FAKE_AKS_STATE='Failed|' DRY_RUN=false bash "$S" smoke > /dev/null 2>&1; then
  echo "FAIL: smoke fails when cluster is not Succeeded"; fail=$((fail + 1))
else
  echo "PASS: smoke fails when cluster is not Succeeded"; pass=$((pass + 1))
fi

# Evidence redacts GUIDs.
: > "$AZ_LOG"
EVIDENCE_DIR="$TMP/evidence" bash "$S" evidence > /dev/null
if grep -rqE '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' "$TMP/evidence"; then
  echo "FAIL: evidence contains a GUID"; fail=$((fail + 1))
else
  echo "PASS: evidence written without GUIDs"; pass=$((pass + 1))
fi

echo "daily-loop tests: $pass passed, $fail failed"
(( fail == 0 ))
