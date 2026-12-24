#!/usr/bin/env bash
# AB#909 - Offline tests for scripts/assert-clean.sh. A fake `az` on PATH returns fixture
# data, so no Azure login is needed and nothing in Azure is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export AZ_LOG="$TMP/az.log" FAKE_DIR="$TMP/fake"
mkdir -p "$TMP/bin" "$FAKE_DIR"

cat > "$TMP/bin/az" <<'EOF'
#!/usr/bin/env bash
echo "az $*" >> "$AZ_LOG"
rg=""
prev=""
for a in "$@"; do [[ "$prev" == "--name" || "$prev" == "--resource-group" ]] && rg="$a"; prev="$a"; done
case "$1 $2" in
  "group exists")
    [[ -f "$FAKE_DIR/$rg.missing" ]] && echo false || echo true ;;
  "stack group")
    [[ "$3" == "list" ]] || { echo "unexpected write: $*" >&2; exit 3; }
    [[ -f "$FAKE_DIR/$rg.stacks" ]] && cat "$FAKE_DIR/$rg.stacks"
    exit 0 ;;
  "resource list")
    [[ -f "$FAKE_DIR/$rg.resources" ]] && cat "$FAKE_DIR/$rg.resources"
    exit 0 ;;
  *) echo "unexpected az call: $*" >&2; exit 3 ;;
esac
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
  if [[ "$rc" == "$expected_rc" ]] && grep -qE "$pattern" <<< "$out" && ! grep -q 'rg-guardianmesh-core' "$AZ_LOG"; then
    echo "PASS: $name"; pass=$((pass + 1))
  else
    echo "FAIL: $name (rc=$rc, expected $expected_rc)"; printf '%s\n' "$out" | sed 's/^/    /'; sed 's/^/    az> /' "$AZ_LOG"
    fail=$((fail + 1))
  fi
}
reset_fake() { rm -f "$FAKE_DIR"/*; }

S="$ROOT/scripts/assert-clean.sh"

reset_fake
check "all ephemeral groups empty: passes" 0 'Assert-clean passed' bash "$S"

reset_fake
printf 'stack-guardianmesh-dev\n' > "$FAKE_DIR/rg-guardianmesh-dev.stacks"
check "leftover stack: fails and lists it" 1 'leftover stack: stack-guardianmesh-dev' bash "$S"

reset_fake
printf 'aks-guardianmesh-stg|Microsoft.ContainerService/managedClusters\n' > "$FAKE_DIR/rg-guardianmesh-stg.resources"
check "leftover resource: fails and lists it" 1 'leftover resource: aks-guardianmesh-stg' bash "$S"

reset_fake
printf 'disk1|Microsoft.Compute/disks\npip1|Microsoft.Network/publicIPAddresses\n' > "$FAKE_DIR/rg-guardianmesh-prod.resources"
check "two leftovers counted" 1 'leftovers=2' bash "$S"

reset_fake
touch "$FAKE_DIR/rg-guardianmesh-uat.missing"
check "missing resource group counts as clean" 0 'clean \(resource group does not exist\)' bash "$S"

reset_fake
check "core is refused" 2 'protected resource group' env RESOURCE_GROUPS=rg-guardianmesh-core bash "$S"
check "core among others is refused" 2 'protected resource group' env RESOURCE_GROUPS='rg-guardianmesh-dev rg-guardianmesh-core' bash "$S"
check "unknown resource group is refused" 2 'not in the ephemeral allowlist' env RESOURCE_GROUPS=rg-other bash "$S"
check "subset of ephemeral groups is allowed" 0 'Assert-clean passed' env RESOURCE_GROUPS='rg-guardianmesh-dev rg-guardianmesh-stg' bash "$S"

echo "assert-clean tests: $pass passed, $fail failed"
(( fail == 0 ))
