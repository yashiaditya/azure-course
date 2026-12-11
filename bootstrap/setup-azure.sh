#!/usr/bin/env bash
# One-time setup:
#   1. Storage account for Terraform remote state (Entra ID auth only, no shared keys)
#   2. Entra ID app registration that GitHub Actions logs in as via OIDC (no secrets)
#   3. RBAC for the pipeline identity: Contributor, Role Based Access Control Administrator,
#      Key Vault Secrets Officer, a custom "Terraform Governance Writer" role, and
#      Storage Blob Data Contributor on the state account
#   4. Federated credentials for PRs, main branch and each GitHub environment
#   5. (Optional) GitHub repo variables and environments via the GitHub CLI
#
# Prereqs: Azure CLI logged in (`az login`), Owner or User Access Administrator on the
#          subscription; optionally GitHub CLI (`gh auth login`).
# Usage:   ./bootstrap/setup-azure.sh <github-owner>/<repo-name> [location]

set -euo pipefail

GITHUB_REPO="${1:?Usage: $0 <owner>/<repo> [location]}"
LOCATION="${2:-canadacentral}"
ENVIRONMENTS=(dev qa uat prod)

SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
SUB_SCOPE="/subscriptions/${SUBSCRIPTION_ID}"

STATE_RG="rg-tfstate"
STATE_SA="sttfstate$(openssl rand -hex 3)"   # globally unique
STATE_CONTAINER="tfstate"
APP_NAME="gh-oidc-terraform-${GITHUB_REPO//\//-}"

echo "==> Subscription: ${SUBSCRIPTION_ID}"

echo "==> Registering resource providers used by the project"
for ns in Microsoft.Web Microsoft.Network Microsoft.Compute Microsoft.KeyVault \
          Microsoft.Storage Microsoft.OperationalInsights Microsoft.Insights \
          Microsoft.RecoveryServices Microsoft.ContainerService Microsoft.ContainerRegistry \
          Microsoft.CognitiveServices Microsoft.Logic Microsoft.PolicyInsights; do
  az provider register --namespace "$ns" -o none
done

echo "==> Creating Terraform state storage"
az group create -n "$STATE_RG" -l "$LOCATION" --tags purpose=terraform-state -o none
az storage account create -n "$STATE_SA" -g "$STATE_RG" -l "$LOCATION" \
  --sku Standard_ZRS --kind StorageV2 --min-tls-version TLS1_2 \
  --allow-blob-public-access false --allow-shared-key-access false -o none
az storage account blob-service-properties update -n "$STATE_SA" -g "$STATE_RG" \
  --enable-versioning true --enable-delete-retention true --delete-retention-days 30 -o none
STATE_SA_ID="$(az storage account show -n "$STATE_SA" -g "$STATE_RG" --query id -o tsv)"

ME="$(az ad signed-in-user show --query id -o tsv)"
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$STATE_SA_ID" -o none
echo "    waiting 60s for RBAC to propagate..."; sleep 60
az storage container create -n "$STATE_CONTAINER" --account-name "$STATE_SA" --auth-mode login -o none

echo "==> Creating app registration + service principal"
CLIENT_ID="$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)"
SP_ID="$(az ad sp create --id "$CLIENT_ID" --query id -o tsv)"
sleep 20

echo "==> Assigning roles to the pipeline identity"
assign () {
  az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
    --role "$1" --scope "$2" -o none
}
assign "Contributor"                              "$SUB_SCOPE"
assign "Role Based Access Control Administrator"  "$SUB_SCOPE"   # lets Terraform create role assignments
assign "Storage Blob Data Contributor"            "$STATE_SA_ID"
assign "Key Vault Secrets Officer"                "$SUB_SCOPE"   # write generated passwords to Key Vault

# Contributor can't write custom roles, policy assignments or locks. Rather than
# granting Owner, create a narrow custom role for exactly those three things.
GOV_ROLE="Terraform Governance Writer"
if ! az role definition list --name "$GOV_ROLE" --query "[0].id" -o tsv | grep -q .; then
  az role definition create --role-definition "{
    \"Name\": \"$GOV_ROLE\",
    \"Description\": \"Create custom roles, policy assignments and resource locks.\",
    \"Actions\": [
      \"Microsoft.Authorization/roleDefinitions/*\",
      \"Microsoft.Authorization/policyAssignments/*\",
      \"Microsoft.Authorization/locks/*\"
    ],
    \"AssignableScopes\": [\"$SUB_SCOPE\"]
  }" -o none
  echo "    waiting 30s for the custom role to replicate..."; sleep 30
fi
assign "$GOV_ROLE" "$SUB_SCOPE"

echo "==> Adding GitHub OIDC federated credentials"
add_cred () {
  az ad app federated-credential create --id "$CLIENT_ID" --parameters "{
    \"name\": \"$1\",
    \"issuer\": \"https://token.actions.githubusercontent.com\",
    \"subject\": \"$2\",
    \"audiences\": [\"api://AzureADTokenExchange\"]
  }" -o none
}
add_cred "pull-request" "repo:${GITHUB_REPO}:pull_request"
add_cred "main-branch"  "repo:${GITHUB_REPO}:ref:refs/heads/main"
for env in "${ENVIRONMENTS[@]}"; do
  add_cred "env-${env}" "repo:${GITHUB_REPO}:environment:${env}"
done

cat <<EOF

==> Done. GitHub repository variables (Settings > Secrets and variables > Actions > Variables):

AZURE_CLIENT_ID=${CLIENT_ID}
AZURE_TENANT_ID=${TENANT_ID}
AZURE_SUBSCRIPTION_ID=${SUBSCRIPTION_ID}
TFSTATE_RESOURCE_GROUP=${STATE_RG}
TFSTATE_STORAGE_ACCOUNT=${STATE_SA}

Your Entra ID object ID (put it in admin_object_ids in infra/env/*.tfvars): ${ME}
EOF

if command -v gh >/dev/null 2>&1; then
  read -r -p "Set variables and create GitHub environments now with gh? [y/N] " yn
  if [[ "$yn" =~ ^[Yy]$ ]]; then
    gh variable set AZURE_CLIENT_ID         -R "$GITHUB_REPO" -b "$CLIENT_ID"
    gh variable set AZURE_TENANT_ID         -R "$GITHUB_REPO" -b "$TENANT_ID"
    gh variable set AZURE_SUBSCRIPTION_ID   -R "$GITHUB_REPO" -b "$SUBSCRIPTION_ID"
    gh variable set TFSTATE_RESOURCE_GROUP  -R "$GITHUB_REPO" -b "$STATE_RG"
    gh variable set TFSTATE_STORAGE_ACCOUNT -R "$GITHUB_REPO" -b "$STATE_SA"
    for env in "${ENVIRONMENTS[@]}"; do
      gh api -X PUT "repos/${GITHUB_REPO}/environments/${env}" >/dev/null
    done
    echo "Variables set; environments ${ENVIRONMENTS[*]} created."
    echo "Now add Required reviewers to 'uat' and 'prod' in Settings > Environments."
  fi
fi
