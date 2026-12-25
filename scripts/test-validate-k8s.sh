#!/usr/bin/env bash
# Offline tests for scripts/validate-k8s.sh (AB#932).
# Copies infra/k8s to a temporary folder, breaks one guardrail at a time and
# checks that the validator fails with the expected message. Never contacts a
# cluster or Azure.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
validate="$root/scripts/validate-k8s.sh"
pass=0
fail=0

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

expect_pass() {
  local name="$1" dir="$2"
  if bash "$validate" "$dir" >"$work/log" 2>&1; then
    echo "PASS $name"; pass=$((pass + 1))
  else
    echo "FAIL $name (expected success)"; cat "$work/log"; fail=$((fail + 1))
  fi
}

expect_fail() {
  local name="$1" dir="$2" pattern="$3"
  if bash "$validate" "$dir" >"$work/log" 2>&1; then
    echo "FAIL $name (expected failure)"; fail=$((fail + 1))
  elif grep -qF -- "$pattern" "$work/log"; then
    echo "PASS $name"; pass=$((pass + 1))
  else
    echo "FAIL $name (missing message: $pattern)"; cat "$work/log"; fail=$((fail + 1))
  fi
}

fresh() {
  local dir="$work/$1"
  rm -rf "$dir"
  mkdir -p "$dir"
  cp -R "$root/infra/k8s/base" "$root/infra/k8s/overlays" "$dir/"
  echo "$dir"
}

expect_pass "committed manifests pass" "$root/infra/k8s"

d="$(fresh latest)"
sed -i 's#image: guardianmesh/sustainability:0.1.0#image: guardianmesh/sustainability:latest#' "$d/base/sustainability-deployment.yaml"
expect_fail "latest tag is rejected" "$d" "immutable tag"

d="$(fresh root)"
sed -i 's/runAsUser: 10001/runAsUser: 0/' "$d/base/sustainability-deployment.yaml"
expect_fail "root uid is rejected" "$d" "non-root runAsUser"

d="$(fresh probe)"
sed -i 's#path: /readyz#path: /health#' "$d/base/saferoute-deployment.yaml"
expect_fail "wrong readiness path is rejected" "$d" "/readyz readiness probe"

d="$(fresh limits)"
python3 - "$d/base/saferoute-deployment.yaml" <<'PY'
import sys, yaml
p = sys.argv[1]
doc = yaml.safe_load(open(p))
del doc["spec"]["template"]["spec"]["containers"][0]["resources"]["limits"]
yaml.safe_dump(doc, open(p, "w"), sort_keys=False)
PY
expect_fail "missing limits are rejected" "$d" "missing limits.cpu"

d="$(fresh selector)"
python3 - "$d/base/sustainability-service.yaml" <<'PY'
import sys, yaml
p = sys.argv[1]
doc = yaml.safe_load(open(p))
del doc["spec"]["selector"]["guardianmesh.io/track"]
yaml.safe_dump(doc, open(p, "w"), sort_keys=False)
PY
expect_fail "stable Service without track selector is rejected" "$d" "must select track stable"

d="$(fresh weight)"
sed -i "s/canary-weight: .10./canary-weight: '90'/" "$d/overlays/canary/ingress-canary.yaml"
expect_fail "canary weight above 50 is rejected" "$d" "canary weight must be 1-50"

d="$(fresh privilege)"
sed -i 's/allowPrivilegeEscalation: false/allowPrivilegeEscalation: true/' "$d/base/sustainability-deployment.yaml"
expect_fail "privilege escalation is rejected" "$d" "allowPrivilegeEscalation: false"

echo "$pass passed, $fail failed."
exit "$((fail > 0 ? 1 : 0))"
