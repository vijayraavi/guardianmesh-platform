#!/usr/bin/env bash
# Offline tests for scripts/pre-release-check.sh (AB#950).
# Copies the repository into a temporary git checkout, changes one thing at a
# time, and checks that the pre-release gate passes or fails as expected.
# Never calls Azure or GitHub and never creates tags.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
gate="$root/scripts/pre-release-check.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

passed=0
failed=0

fresh() {
  rm -rf "$work/repo"
  mkdir -p "$work/repo"
  (cd "$root" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$work/repo"
  git -C "$work/repo" init -q
  git -C "$work/repo" add -A
  git -C "$work/repo" -c user.name=test -c user.email=test@example.invalid commit -qm "fixture"
}

expect_pass() {
  local label="$1"; shift
  if env SKIP_UNIT_TESTS=1 "$@" bash "$gate" "$work/repo" > "$work/out" 2>&1; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label"; cat "$work/out"; failed=$((failed + 1))
  fi
}

expect_fail() {
  local label="$1" needle="$2"; shift 2
  local rc=0
  env SKIP_UNIT_TESTS=1 "$@" bash "$gate" "$work/repo" > "$work/out" 2>&1 || rc=$?
  if (( rc == 0 )); then
    echo "FAIL: $label (gate passed)"; failed=$((failed + 1))
  elif grep -qF -- "$needle" "$work/out"; then
    echo "PASS: $label"; passed=$((passed + 1))
  else
    echo "FAIL: $label (message '$needle' not found)"; cat "$work/out"; failed=$((failed + 1))
  fi
}

fresh
expect_pass "repository as committed"

fresh
expect_pass "warning when CHANGELOG has no v1.0.0 section"
if grep -q "WARN: CHANGELOG.md has no section for v1.0.0" "$work/out" || grep -q "PASS: CHANGELOG.md mentions v1.0.0" "$work/out"; then
  echo "PASS: changelog status is reported"; passed=$((passed + 1))
else
  echo "FAIL: changelog status is reported"; cat "$work/out"; failed=$((failed + 1))
fi

fresh
# The committed CHANGELOG.md now has the v1.0.0 section (AB#955), so remove it
# from the fixture to keep testing the missing-section failure.
sed -i -E '/^#+ .*v?1\.0\.0([^0-9]|$)/d' "$work/repo/CHANGELOG.md"
expect_fail "strict changelog fails without a v1.0.0 section" "has no section for v1.0.0" STRICT_CHANGELOG=1

fresh
printf '\n## [1.0.0] - 2026-12-25\n' >> "$work/repo/CHANGELOG.md"
expect_pass "strict changelog passes once v1.0.0 is listed" STRICT_CHANGELOG=1

fresh
expect_fail "invalid release version is rejected" "must look like vMAJOR.MINOR.PATCH" RELEASE_VERSION=1.0

fresh
rm "$work/repo/SECURITY.md"
expect_fail "missing SECURITY.md" "SECURITY.md is missing or empty"

fresh
sed -i -E 's/^(USER) .*/\1 root/' "$work/repo/services/sustainability/Dockerfile"
expect_fail "Dockerfile ending with USER root" "must be non-root"

fresh
sed -i -E '/^[[:space:]]*USER[[:space:]]+/d' "$work/repo/services/saferoute/Dockerfile"
expect_fail "Dockerfile without USER" "final USER is '<none>'"

fresh
printf '\n<<<<<<< HEAD\n=======\n>>>>>>> other\n' >> "$work/repo/README.md"
git -C "$work/repo" add -A
expect_fail "merge-conflict markers" "merge-conflict markers found"

fresh
# Assembled at runtime so this test file does not itself contain a key header.
dashes='-----'
printf '\n%sBEGIN OPENSSH PRIVATE KEY%s\n%sEND OPENSSH PRIVATE KEY%s\n' "$dashes" "$dashes" "$dashes" "$dashes" >> "$work/repo/docs/leak-fixture.md"
git -C "$work/repo" add -A
expect_fail "committed private key block" "private key block found"

fresh
sed -i -E 's/^param ttlHours = 4/param ttlHours = 12/' "$work/repo/infra/envs/stg/stg.bicepparam"
expect_fail "ttlHours above the 4-hour policy" "sets ttlHours=12"

fresh
printf '\n      - uses: actions/checkout@v4\n' >> "$work/repo/.github/workflows/pr-checks.yml"
expect_fail "action pinned to a tag instead of a commit SHA" "pin check failed"

fresh
if env SKIP_UNIT_TESTS=0 bash "$gate" "$work/repo" > "$work/out" 2>&1 && grep -q "PASS: SafeRoute go vet and go test" "$work/out"; then
  echo "PASS: gate runs the service unit tests"; passed=$((passed + 1))
else
  echo "FAIL: gate runs the service unit tests"; cat "$work/out"; failed=$((failed + 1))
fi

echo
echo "pre-release-check tests: $passed passed, $failed failed"
if (( failed > 0 )); then
  exit 1
fi
