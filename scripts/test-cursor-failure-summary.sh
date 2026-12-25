#!/usr/bin/env bash
# Offline tests for scripts/cursor-failure-summary.sh (AB#921).
# Uses a fake gh and a fake Cursor CLI; never calls GitHub or Cursor.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="$here/cursor-failure-summary.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0
fail=0

mkdir -p "$tmp/bin"
cat > "$tmp/bin/fake-gh" <<'GH'
#!/usr/bin/env bash
# fake gh: run view <id> --repo <repo> (--json ... | --log-failed)
if [[ "${FAKE_GH_FAIL:-}" == "1" ]]; then echo "HTTP 404" >&2; exit 1; fi
if [[ " $* " == *" --log-failed "* ]]; then
  printf 'job\tstep\tError: build failed\n'
  printf 'job\tstep\tsubscription 12345678-1234-1234-1234-123456789abc\n'
  printf 'job\tstep\ttoken ghp_abcdefghijklmnopqrstuvwxyz0123\n'
  printf 'job\tstep\tclient secret=SuperSecretValue\n'
  printf 'job\tstep\tcontact someone@example.com\n'
  exit 0
fi
printf 'workflow: PR checks\nconclusion: %s\nbranch: main\nevent: pull_request\n' "${FAKE_CONCLUSION:-failure}"
GH
cat > "$tmp/bin/fake-cli" <<'CLI'
#!/usr/bin/env bash
# fake Cursor CLI: records its arguments (never the key) and prints an answer.
printf '%s\n' "$@" > "$FAKE_CLI_ARGS"
if [[ " $* " == *"12345678-1234-1234-1234-123456789abc"* || " $* " == *"SuperSecretValue"* || " $* " == *"ghp_abcdefghijklmnopqrstuvwxyz0123"* || " $* " == *"someone@example.com"* ]]; then
  echo "LEAK" > "$FAKE_CLI_ARGS.leak"
fi
[[ "${FAKE_CLI_FAIL:-}" == "1" ]] && { echo "cli error" >&2; exit 1; }
echo "### What failed"
echo "The build step failed."
CLI
chmod +x "$tmp/bin/fake-gh" "$tmp/bin/fake-cli"

check() { # name expected_exit expected_text -- command...
  local name="$1" want="$2" text="$3"; shift 3
  [[ "$1" == "--" ]] && shift
  local got=0
  "$@" > "$tmp/out.txt" 2>&1 || got=$?
  if [[ "$got" == "$want" ]] && grep -qF -- "$text" "$tmp/out.txt"; then
    echo "PASS $name"; pass=$((pass + 1))
  else
    echo "FAIL $name (exit $got, wanted $want)"; cat "$tmp/out.txt"; fail=$((fail + 1))
  fi
}

base=(env GH_BIN="$tmp/bin/fake-gh" CURSOR_CLI="$tmp/bin/fake-cli" FAKE_CLI_ARGS="$tmp/cli-args" GITHUB_STEP_SUMMARY="$tmp/summary.md")

check "non-numeric run id exits 2" 2 "Usage:" -- "${base[@]}" bash "$script" abc
check "missing run id exits 2" 2 "Usage:" -- "${base[@]}" bash "$script"

rm -f "$tmp/summary.md"
check "dry run prepares prompt without calling the model" 0 "Dry run: prompt prepared" -- "${base[@]}" DRY_RUN=true bash "$script" 123
if [[ ! -f "$tmp/cli-args" ]]; then echo "PASS dry run did not call the CLI"; pass=$((pass + 1)); else echo "FAIL dry run called the CLI"; fail=$((fail + 1)); fi

check "successful run is skipped" 0 "not a failure" -- "${base[@]}" FAKE_CONCLUSION=success DRY_RUN=true bash "$script" 124

check "missing CURSOR_API_KEY fails" 1 "CURSOR_API_KEY is not set" -- "${base[@]}" CURSOR_API_KEY= bash "$script" 123

rm -f "$tmp/summary.md" "$tmp/cli-args" "$tmp/cli-args.leak"
check "summary is written with the fake CLI" 0 "Summary written for run 123" -- "${base[@]}" CURSOR_API_KEY=test-key-not-real bash "$script" 123
if grep -q "The build step failed." "$tmp/summary.md"; then echo "PASS summary contains the CLI answer"; pass=$((pass + 1)); else echo "FAIL summary missing answer"; fail=$((fail + 1)); fi
if grep -qx -- "--model" "$tmp/cli-args" && grep -qx -- "grok-4.7" "$tmp/cli-args" && grep -qx -- "-p" "$tmp/cli-args"; then echo "PASS CLI called headless with model grok-4.7"; pass=$((pass + 1)); else echo "FAIL CLI arguments"; cat "$tmp/cli-args"; fail=$((fail + 1)); fi
if [[ ! -f "$tmp/cli-args.leak" ]]; then echo "PASS logs sent to the model are redacted"; pass=$((pass + 1)); else echo "FAIL unredacted values reached the model"; fail=$((fail + 1)); fi
if grep -q "test-key-not-real" "$tmp/summary.md" "$tmp/cli-args"; then echo "FAIL API key leaked"; fail=$((fail + 1)); else echo "PASS API key not written anywhere"; pass=$((pass + 1)); fi

check "gh failure exits 1" 1 "Could not read run" -- "${base[@]}" FAKE_GH_FAIL=1 DRY_RUN=true bash "$script" 123
check "CLI failure exits 1" 1 "Cursor CLI failed" -- "${base[@]}" CURSOR_API_KEY=test-key-not-real FAKE_CLI_FAIL=1 bash "$script" 123
check "missing CLI exits 1" 1 "Cursor CLI not found" -- env GH_BIN="$tmp/bin/fake-gh" CURSOR_CLI="$tmp/bin/does-not-exist" CURSOR_API_KEY=test-key-not-real bash "$script" 123

echo "Offline tests: $pass passed, $fail failed."
(( fail == 0 ))
