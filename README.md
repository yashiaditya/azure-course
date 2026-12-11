# Azure Landing Zone — Terraform + GitHub Actions

A multi-environment Azure platform (dev → QA → UAT → prod) built with Terraform and delivered entirely through GitHub Actions, with passwordless OIDC authentication, policy-style guardrails, monitoring, backup/DR and drift detection.

**👉 Start with [LABS.md](LABS.md)**: 14 hands-on labs, one per resume bullet (AKS upgrades, App Gateway break/fix, ASR failover, zero-downtime releases, RBAC, KQL, AI Foundry and more).

## Architecture

```mermaid
flowchart LR
  dev[VS Code + Git] -->|pull request| ci[Terraform CI<br/>fmt · validate · tflint · Checkov · plan x4]
  ci -->|merge to main| cd[Terraform CD]
  cd --> D[dev] --> Q[qa] --> U[uat<br/>approval] --> P[prod<br/>approval]
  drift[Drift detection<br/>weekday schedule] -.->|opens issue| gh[(GitHub Issues)]
  cd -. OIDC, no secrets .-> az[(Entra ID)]

  subgraph Each environment
    direction TB
    subgraph rg-network
      agw[App Gateway WAF_v2] --- vnet[VNet + NSGs<br/>appgw · app-integration · ops]
    end
    subgraph rg-app
      web[Linux Web App] & func[Function App] & st[Storage] & vm[Ops VM<br/>Entra SSH · AMA]
    end
    subgraph rg-shared
      kv[Key Vault RBAC] & law[Log Analytics + App Insights] & rsv[Recovery Services Vault] & alerts[Alerts → Action Group]
    end
  end
```

**Request path:** Internet → App Gateway (WAF, OWASP 3.2) → Web App (only accepts traffic from the gateway subnet) → VNet integration → Key Vault and Storage, using managed identities.

## What each environment gets

| | dev | qa | uat | prod |
|---|---|---|---|---|
| VNet | 10.10.0.0/16 | 10.20.0.0/16 | 10.30.0.0/16 | 10.40.0.0/16 |
| App Service plan | B1 | B1 | P0v3 | P1v3 |
| App Gateway WAF_v2 | – | – | Detection | Prevention, zones 1-3, 2-5 instances |
| Ops VM + backup | ✓ | – | ✓ | ✓ |
| Storage redundancy | LRS | LRS | ZRS | GZRS |
| Backup vault | LRS, 7 days | LRS | LRS, 14 days | GRS, 30 days + 12 weeks |
| Key Vault purge protection | – | – | – | ✓ |
| Approval gate | – | – | ✓ | ✓ |

Every environment has its own state file (`<env>.tfstate`) and its own GitHub environment, so they're fully separated.

## Pipelines

| Workflow | Trigger | What it does |
|---|---|---|
| `terraform-ci.yml` | Pull request | `fmt`, `validate`, **tflint**, **Checkov** security scan, then `plan` for all 4 environments in parallel; each plan is posted (and updated) as a PR comment |
| `terraform-cd.yml` | Merge to `main` | Promotes the same commit dev → qa → uat → prod using the reusable `_terraform-apply.yml`; UAT/prod wait for approval |
| `drift-detection.yml` | Weekdays 06:17 ET | `plan -detailed-exitcode` per environment; opens a `drift` issue if someone changed resources in the portal |
| `terraform-destroy.yml` | Manual | Tears down one environment (must type its name to confirm) to save cost |
| `apps-ci-cd.yml` | Changes under `apps/` or `k8s/` | Builds only the services that changed (path filter + matrix + Docker cache), rolling deploy to AKS, staging-slot deploy + swap for the web app, Function App deploy |
| `azure-pipelines/terraform-pipeline.yml` | Azure DevOps | The same Terraform delivery in Azure DevOps (templates, per-environment stages, approvals) |

## Repo layout

```
LABS.md                        hands-on labs mapped to the resume
apps/                          orders-api (Node), inventory-api (Python), web (App Service), notifications-func
k8s/                           Deployments with rolling updates, probes, PDBs
kql/queries.kql                20 ready-to-run Log Analytics queries
scripts/                       copy TF outputs to GitHub env vars; pipeline timing
azure-pipelines/               Azure DevOps pipeline + templates
.github/
  actions/terraform-init/      composite action: install Terraform + init backend
  workflows/                   ci, cd, reusable apply, drift, destroy, apps
.vscode/                       extensions, format-on-save, tasks (fmt/validate/plan)
bootstrap/setup-azure.sh       one-time Azure + GitHub setup
infra/
  main.tf variables.tf outputs.tf providers.tf backend.tf
  env/{dev,qa,uat,prod}.tfvars
  modules/
    network/       VNet, subnets, NSG per subnet, delegation, NSG logs
    app_platform/  App Service plan, Web App, Function App, VNet integration, IP restrictions
    app_gateway/   WAF_v2, WAF policy, probe, backend to App Service
    keyvault/      RBAC-mode vault, role assignments, audit logs
    storage/       StorageV2, versioning, soft delete, containers
    compute/       Private Ubuntu VM, Entra ID SSH, auto-patching, AMA + DCR
    backup/        Recovery Services Vault, daily/weekly VM policy
    monitoring/    Log Analytics, App Insights, action group, Linux/Windows DCRs
    aks/           AKS + ACR, upgrade channels, maintenance windows, Entra RBAC   (lab switch)
    ha_vms/        Standard LB + Linux (nginx) & Windows (IIS) VMs across zones    (lab switch)
    logic_app/     Scheduled health-check workflow                                 (lab switch)
    site_recovery/ ASR A2A replication of the ops VM to Canada East                (lab switch)
    ai_foundry/    AI Services resource + model deployment, keyless auth           (lab switch)
    governance/    Custom RBAC role, Azure Policy, resource locks
```

## Setup

### 1. Tools
VS Code (accept the recommended extensions when you open the folder), Git, Terraform ≥ 1.9, Azure CLI, GitHub CLI (optional).

### 2. Create the repo
```bash
git init -b main
git add .
git commit -m "Azure landing zone with Terraform and GitHub Actions"
gh repo create <owner>/<repo> --private --source=. --push
```

### 3. Bootstrap Azure (once)
```bash
az login
az account set --subscription "<subscription name or id>"
chmod +x bootstrap/setup-azure.sh
./bootstrap/setup-azure.sh <owner>/<repo> canadacentral
```
It creates the state storage and the OIDC identity, then prints five values to add as GitHub **repository variables** (none of them are secrets): `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`. If `gh` is installed it can set them and create the four GitHub environments for you.

### 4. Personalise
- In each `infra/env/*.tfvars`: set `alert_email`, and put your Entra ID object ID (printed by the script) in `admin_object_ids`.
- GitHub → Settings → Environments → **uat** and **prod** → add yourself as a Required reviewer.

### 5. Ship a change
```bash
git checkout -b feature/first-deploy
git commit -am "Configure environments"
git push -u origin feature/first-deploy
gh pr create --fill
```
Review the four plan comments, merge, then approve UAT and prod in the Actions tab.

### Connect to the ops VM
The VM has no public IP and no shared password. From a machine with network access to the VNet (VPN, Bastion or a peered network):
```bash
az ssh vm -g rg-yjdemo-dev-app -n vm-yjdemo-dev-ops
```

### Useful KQL (Log Analytics)
```kusto
// Web app 5xx by URL, last 24h
AppServiceHTTPLogs
| where TimeGenerated > ago(24h) and ScStatus >= 500
| summarize count() by CsUriStem, bin(TimeGenerated, 1h)

// Failed VM backup jobs
AddonAzureBackupJobs
| where JobOperation == "Backup" and JobStatus == "Failed"
| project TimeGenerated, BackupItemUniqueId, JobFailureCode

// WAF blocks
AGWFirewallLogs
| where Action == "Blocked"
| summarize count() by RuleId, ClientIp
```

## Cost note
dev and qa are cheap (B1 plan, B2s VM). **App Gateway WAF_v2 and P-series plans in uat/prod cost real money** (WAF_v2 alone is several hundred dollars a month). For a portfolio demo, deploy dev only, take screenshots, and use the **Terraform destroy** workflow when you're done. New subscriptions may also need a quota increase for P-series plans.

## Hardening ideas (next steps)
- HTTPS listener on App Gateway with a certificate from Key Vault
- Private endpoints for Key Vault and Storage, with public access disabled
- Separate OIDC identity per environment, scoped to that environment's resource groups
- Make Checkov blocking (`soft_fail: false`)

## Resume → project mapping

See the table at the top of [LABS.md](LABS.md). Each resume bullet links to a lab with build steps, a "prove it" check, and an interview story.
