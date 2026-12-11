#!/usr/bin/env bash
# After Terraform has deployed an environment, copy the resource names the app
# pipeline needs into that GitHub environment's variables.
# Usage: ./scripts/set-github-env-vars.sh <env> <owner/repo>
# Run from the repo root after: cd infra && terraform init ... -backend-config=key=<env>.tfstate
set -euo pipefail
ENV="${1:?env (dev|qa|uat|prod)}"
REPO="${2:?owner/repo}"

out() { terraform -chdir=infra output -raw "$1" 2>/dev/null || true; }

declare -A VARS=(
  [APP_RG]="$(out app_resource_group)"
  [WEBAPP_NAME]="$(out web_app_name)"
  [FUNC_NAME]="$(out function_app_name)"
  [AKS_NAME]="$(out aks_name)"
  [ACR_NAME]="$(out acr_name)"
  [ACR_LOGIN_SERVER]="$(out acr_login_server)"
)

gh api -X PUT "repos/${REPO}/environments/${ENV}" >/dev/null
for k in "${!VARS[@]}"; do
  v="${VARS[$k]}"
  if [ -n "$v" ]; then
    gh variable set "$k" --env "$ENV" -R "$REPO" -b "$v"
    echo "  $ENV: $k=$v"
  else
    echo "  $ENV: $k skipped (feature not enabled)"
  fi
done
