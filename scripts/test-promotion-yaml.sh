#!/usr/bin/env bash
# Offline tests for scripts/check-promotion-yaml.py (AB#919). Uses temporary copies only.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
src="$root/azure-pipelines-promote.yml"
check="$here/check-promotion-yaml.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0
fail=0

expect() { # name expected_exit file
  local name="$1" want="$2" file="$3" got=0
  python3 "$check" "$file" > "$tmp/out.txt" 2>&1 || got=$?
  if [[ "$got" == "$want" ]]; then
    echo "PASS $name (exit $got)"; pass=$((pass + 1))
  else
    echo "FAIL $name (expected $want, got $got)"; cat "$tmp/out.txt"; fail=$((fail + 1))
  fi
}

expect "current promotion YAML passes" 0 "$src"

sed 's/^trigger: none$/trigger:\n  - main/' "$src" > "$tmp/trigger.yml"
expect "automatic trigger fails" 1 "$tmp/trigger.yml"

sed 's/^pr: none$/pr:\n  - main/' "$src" > "$tmp/pr.yml"
expect "pull request trigger fails" 1 "$tmp/pr.yml"

sed 's/^    dependsOn: Promote_UAT$//' "$src" > "$tmp/nodeps.yml"
expect "prod without dependsOn uat fails" 1 "$tmp/nodeps.yml"

sed 's/^    condition: succeeded()$/    condition: always()/' "$src" > "$tmp/cond.yml"
expect "prod without succeeded() fails" 1 "$tmp/cond.yml"

sed 's/^        environment: prod$/        environment: production/' "$src" > "$tmp/env.yml"
expect "prod job on the wrong environment fails" 1 "$tmp/env.yml"

python3 - "$src" "$tmp/conn.yml" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
text = open(src).read().replace("azureServiceConnection: $(AZURE_SERVICE_CONNECTION)", "azureServiceConnection: literal-connection")
open(dst, "w").write(text)
PY
expect "literal service connection name fails" 1 "$tmp/conn.yml"

{ cat "$src"; printf '\nvariables2:\n  clientSecret: placeholder\n'; } > "$tmp/secret.yml"
expect "secret-like value fails" 1 "$tmp/secret.yml"

printf 'stages: [\n' > "$tmp/broken.yml"
expect "invalid YAML exits 2" 2 "$tmp/broken.yml"

expect "missing file exits 2" 2 "$tmp/does-not-exist.yml"

echo "Offline tests: $pass passed, $fail failed."
(( fail == 0 ))
