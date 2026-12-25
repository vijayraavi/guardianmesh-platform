#!/usr/bin/env bash
# AB#911 - GitHub environments dev, stg, uat and prod for vijayraavi/guardianmesh-platform.
#
# The environment names match the environment federated credentials on id-guardianmesh-cicd
# (subjects ending in :environment:dev, :environment:stg, :environment:uat, :environment:prod).
#
# Actions:
#   status  (default) read-only: list the environments and the protection rules on prod
#   plan    read-only: print the changes that 'apply' would make
#   apply   create missing environments; with PROD_REVIEWER=yes also add the prod reviewer
#           Requires CONFIRM_APPLY=yes. Never deletes or removes anything.
#
# Optional for apply: DEPLOY_BRANCH=main restricts each environment to deployments from main.
# Needs gh logged in with admin rights on the repository.
#
# Usage: scripts/github-environments.sh [status|plan|apply]
set -euo pipefail

ACTION="${1:-status}"
REPO="${REPO:-vijayraavi/guardianmesh-platform}"
REVIEWER="${REVIEWER:-vijayraavi}"
PROD_REVIEWER="${PROD_REVIEWER:-no}"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-}"
ENVS=(dev stg uat prod)

command -v gh > /dev/null || { echo "gh CLI is required." >&2; exit 1; }

env_exists() {
  gh api "repos/${REPO}/environments/$1" > /dev/null 2>&1
}

prod_reviewers() {
  gh api "repos/${REPO}/environments/prod" \
    --jq '.protection_rules[]? | select(.type == "required_reviewers") | .reviewers[].reviewer.login' 2>/dev/null || true
}

status() {
  echo "Environments in ${REPO}:"
  local e
  for e in "${ENVS[@]}"; do
    if env_exists "$e"; then
      echo "  $e: exists"
    else
      echo "  $e: missing"
    fi
  done
  if env_exists prod; then
    local r
    r="$(prod_reviewers | paste -sd, -)"
    echo "prod required reviewers: ${r:-none}"
  fi
}

plan() {
  local e
  for e in "${ENVS[@]}"; do
    if env_exists "$e"; then echo "keep   $e (exists)"; else echo "create $e"; fi
  done
  if [[ "$PROD_REVIEWER" == "yes" ]]; then
    echo "set    prod required reviewer: ${REVIEWER}"
  else
    echo "skip   prod required reviewer (set PROD_REVIEWER=yes to include it)"
  fi
  if [[ -n "$DEPLOY_BRANCH" ]]; then
    echo "set    deployment branch policy on all four: only ${DEPLOY_BRANCH}"
  fi
  echo "No changes made (plan only)."
}

apply() {
  if [[ "${CONFIRM_APPLY:-}" != "yes" ]]; then
    echo "Refusing to apply: set CONFIRM_APPLY=yes after Vijay approves creating the environments." >&2
    exit 2
  fi
  local e body reviewer_id
  reviewer_id=""
  if [[ "$PROD_REVIEWER" == "yes" ]]; then
    reviewer_id="$(gh api "users/${REVIEWER}" --jq .id)"
  fi
  for e in "${ENVS[@]}"; do
    body='{}'
    if [[ -n "$DEPLOY_BRANCH" ]]; then
      body='{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}'
    fi
    if [[ "$e" == "prod" && "$PROD_REVIEWER" == "yes" ]]; then
      body="$(jq -c --argjson id "$reviewer_id" '. + {reviewers: [{type: "User", id: $id}]}' <<< "$body")"
    fi
    gh api --method PUT "repos/${REPO}/environments/${e}" --input - <<< "$body" --jq '"applied \(.name)"'
    if [[ -n "$DEPLOY_BRANCH" ]]; then
      if ! gh api "repos/${REPO}/environments/${e}/deployment-branch-policies" --jq '.branch_policies[].name' | grep -qx "$DEPLOY_BRANCH"; then
        gh api --method POST "repos/${REPO}/environments/${e}/deployment-branch-policies" \
          -f name="$DEPLOY_BRANCH" -f type=branch --jq '"  branch policy: \(.name)"'
      fi
    fi
  done
  status
}

case "$ACTION" in
  status) status ;;
  plan) plan ;;
  apply) apply ;;
  *) echo "Unknown action '$ACTION'. Use status, plan or apply." >&2; exit 1 ;;
esac
