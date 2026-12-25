#!/usr/bin/env bash
# Offline tests for scripts/check-action-pins.sh (AB#914). Uses temporary fixtures only.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gate="$here/check-action-pins.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0
fail=0

expect() { # name expected_exit dir
  local name="$1" want="$2" dir="$3" got=0
  bash "$gate" "$dir" > "$tmp/out.txt" 2>&1 || got=$?
  if [[ "$got" == "$want" ]]; then
    echo "PASS $name (exit $got)"; pass=$((pass + 1))
  else
    echo "FAIL $name (expected $want, got $got)"; cat "$tmp/out.txt"; fail=$((fail + 1))
  fi
}

mk() { mkdir -p "$tmp/$1"; }

mk pinned
cat > "$tmp/pinned/ci.yml" <<'EOF'
name: ci
on: [push]
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4
      - uses: ./.github/actions/local
      - uses: docker://alpine@sha256:0000000000000000000000000000000000000000000000000000000000000000
EOF
expect "pinned actions pass" 0 "$tmp/pinned"

mk tagged
cat > "$tmp/tagged/ci.yml" <<'EOF'
name: ci
on: [push]
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
EOF
expect "tag-pinned action fails" 1 "$tmp/tagged"

mk short
cat > "$tmp/short/ci.yaml" <<'EOF'
name: ci
on: [push]
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@11d5960 # short SHA
EOF
expect "short SHA fails" 1 "$tmp/short"

mk noperms
cat > "$tmp/noperms/ci.yml" <<'EOF'
name: ci
on: [push]
jobs:
  a:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4
EOF
expect "missing top-level permissions fails" 1 "$tmp/noperms"

mk docker
cat > "$tmp/docker/ci.yml" <<'EOF'
name: ci
on: [push]
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps:
      - uses: docker://alpine:3.20
EOF
expect "docker image without digest fails" 1 "$tmp/docker"

got=0
bash "$gate" "$tmp/does-not-exist" > /dev/null 2>&1 || got=$?
if [[ "$got" == 2 ]]; then echo "PASS missing directory exits 2"; pass=$((pass + 1)); else echo "FAIL missing directory (got $got)"; fail=$((fail + 1)); fi

echo "Offline tests: $pass passed, $fail failed."
(( fail == 0 ))
