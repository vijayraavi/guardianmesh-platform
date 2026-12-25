#!/usr/bin/env bash
# Supply-chain gate for GitHub Actions workflows (AB#914).
# Checks, for every workflow in .github/workflows:
#   1. every "uses:" reference to an action or reusable workflow is pinned to a
#      full 40-character commit SHA (local "./" actions and "docker://" images
#      pinned by digest are also accepted);
#   2. the workflow declares a top-level "permissions:" block (least privilege).
# Read-only: it never changes files and never calls Azure or GitHub.
# Usage: bash scripts/check-action-pins.sh [workflow-dir]
set -euo pipefail

dir="${1:-.github/workflows}"
if [[ ! -d "$dir" ]]; then
  echo "Workflow directory not found: $dir" >&2
  exit 2
fi

shopt -s nullglob
files=("$dir"/*.yml "$dir"/*.yaml)
if (( ${#files[@]} == 0 )); then
  echo "No workflow files found in $dir."
  exit 0
fi

problems=0
uses_checked=0

for f in "${files[@]}"; do
  # Top-level permissions: a line starting at column 0.
  if ! grep -qE '^permissions:' "$f"; then
    echo "FAIL $f: no top-level 'permissions:' block (declare least-privilege permissions)"
    problems=$((problems + 1))
  fi

  while IFS= read -r line; do
    lineno="${line%%:*}"
    text="${line#*:}"
    # Extract the reference after "uses:".
    ref=$(sed -E 's/^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^["'"'"']//; s/["'"'"']$//' <<< "$text")
    uses_checked=$((uses_checked + 1))

    if [[ "$ref" == ./* ]]; then
      continue
    fi
    if [[ "$ref" == docker://* ]]; then
      if [[ "$ref" != *@sha256:* ]]; then
        echo "FAIL $f:$lineno: docker image is not pinned by digest: $ref"
        problems=$((problems + 1))
      fi
      continue
    fi
    if [[ ! "$ref" =~ @[0-9a-f]{40}$ ]]; then
      echo "FAIL $f:$lineno: action is not pinned to a full commit SHA: $ref"
      problems=$((problems + 1))
    fi
  done < <(grep -nE '^[[:space:]]*(-[[:space:]]+)?uses:' "$f" || true)
done

echo "Checked ${#files[@]} workflow file(s), $uses_checked 'uses:' reference(s), $problems problem(s)."
if (( problems > 0 )); then
  exit 1
fi
echo "Supply-chain gate passed: all actions are pinned and every workflow declares permissions."
