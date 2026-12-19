#!/usr/bin/env bash
# Offline tests for ttl_state in scripts/ttl-reaper.sh (no Azure calls).
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)/scripts/ttl-reaper.sh"
NOW_EPOCH="$(date -u +%s)"
export DEFAULT_TTL_HOURS=4
eval "$(sed -n '/^ttl_state() {/,/^}/p' "$SRC")"
fails=0
check() {
  local desc="$1" expect="$2"; shift 2
  local got; got="$(ttl_state "$@")"
  if [[ "$got" == "$expect"* ]]; then echo "PASS: $desc -> $got"; else echo "FAIL: $desc -> $got (expected $expect)"; fails=$((fails+1)); fi
}
past="$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ)"
future="$(date -u -d '+3 hours' +%Y-%m-%dT%H:%M:%SZ)"
old="$((NOW_EPOCH - 5*3600))"
young="$((NOW_EPOCH - 1*3600))"
check "expired expiresAtUtc" expired ephemeral "$past" 4 ""
check "future expiresAtUtc" keep ephemeral "$future" 4 ""
check "persistent never" keep persistent "$past" 4 ""
check "untagged never" keep "" "$past" 4 ""
check "rg-style lifecycle ephemeral-4h" expired ephemeral-4h "$past" 4 ""
check "no expiry, older than ttl" expired ephemeral "" 4 "$old"
check "no expiry, younger than ttl" keep ephemeral "" 4 "$young"
check "no expiry, no created" keep ephemeral "" 4 ""
check "bad expiry" keep ephemeral "not-a-date" 4 ""
exit $fails
