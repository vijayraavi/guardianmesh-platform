#!/usr/bin/env bash
# AB#897 - Create or update the "main-protection" ruleset from .github/rulesets/main.json.
# Requires a GitHub credential with repository Administration: write.
set -euo pipefail

REPO="${REPO:-vijayraavi/guardianmesh-platform}"
FILE="$(dirname "$0")/../.github/rulesets/main.json"

id=$(gh api "repos/${REPO}/rulesets" --jq '.[] | select(.name == "main-protection") | .id' || true)
if [[ -n "$id" ]]; then
  gh api --method PUT "repos/${REPO}/rulesets/${id}" --input "$FILE" --jq '{id, name, enforcement}'
else
  gh api --method POST "repos/${REPO}/rulesets" --input "$FILE" --jq '{id, name, enforcement}'
fi
