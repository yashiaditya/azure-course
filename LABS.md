# Hands-on labs: practise every line of the resume

There's one lab for each resume bullet. Every lab has the same five parts:

- **Build:** what to switch on in `infra/env/dev.tfvars`. You change it in a PR, and the pipeline deploys it.
- **Do:** the tasks an engineer in that role actually performs.
- **Prove it:** a command or query that shows the result. Take a screenshot for your portfolio.
- **Interview story:** what to say when asked about it.
- **Clean up:** switch it back off.

> **Budget rule:** do one lab at a time in **dev**, then switch it off the same day. App Gateway, AKS, Windows VMs and Site Recovery cost a few dollars to tens of dollars a day each (check the Azure pricing calculator). When you finish for the week, run **Terraform destroy** on dev.
>
> The scale numbers on your resume (100+ resources, 20+ clusters, 200+ VMs, 500+ TB) come from your real job. These labs won't reproduce that scale. They give you hands-on, current practice with the same tasks, so you can answer any follow-up question with confidence.

## Resume → lab map

| # | Resume line | Lab |
|---|---|---|
| 1 | Terraform IaC; 100+ resources provisioned; 15+ application resources deployed | Lab 1 |
| 2 | Migration to an Azure Landing Zone with environment segregation (40+ workloads) | Lab 2 |
| 3 | CI/CD efficiency up 35–40% with GitHub Actions for 15+ microservices | Lab 3 |
| 4 | CI/CD: Azure DevOps | Lab 4 |
| 5 | Delivery across dev, QA, UAT and prod; go-live with zero critical issues | Lab 5 |
| 6 | Zero-downtime cutovers; 99.9% availability | Lab 6 |
| 7 | Kubernetes upgrades and patching across 20+ clusters | Lab 7 |
| 8 | IAM and Azure RBAC across 100+ resources | Lab 8 |
| 9 | Application Gateway configuration; fixing network issues | Lab 9 |
| 10 | 200+ Linux and Windows VMs; Load Balancer; Function Apps and Logic Apps | Lab 10 |
| 11 | Storage accounts (Blob, Table, File), 500+ TB | Lab 11 |
| 12 | Recovery Services Vault, ASR, RPO/RTO | Lab 12 |
| 13 | Azure Monitor, Log Analytics, KQL across 500+ resources | Lab 13 |
| 14 | Azure AI Foundry, AI models, model deployment | Lab 14 |

---

## Lab 0: Setup (once)

1. Follow **README → Setup** (tools, create repo, run `bootstrap/setup-azure.sh`, set the GitHub variables).
2. In `infra/env/dev.tfvars`, set `alert_email` and put your object ID (the script prints it) in `admin_object_ids`.
3. Open a PR, check the plan comments, then merge. The **Terraform CD** workflow deploys dev, then QA. Stop there: reject UAT and prod in the Actions tab for now.
4. Connect your terminal to dev's state:
   ```bash
   cd infra
   terraform init -reconfigure \
     -backend-config="resource_group_name=rg-tfstate" \
     -backend-config="storage_account_name=<TFSTATE_STORAGE_ACCOUNT>" \
     -backend-config="container_name=tfstate" -backend-config="key=dev.tfstate"
   cd ..
   ./scripts/set-github-env-vars.sh dev <owner>/<repo>
   ```
   Run `set-github-env-vars.sh` again whenever you switch on AKS, so the app pipeline knows the cluster and registry names.

---

## Lab 1: Terraform, modules and provisioning resources

**Resume:** *Provisioned and configured 100+ Azure resources (App Services, Storage, Function Apps, VMs, NSGs, Application Gateway) through Terraform. Deployed 15+ application resources.*

**Do**
1. Read `infra/main.tf` from top to bottom. Notice how 14 modules are combined and switched on with `count`.
2. Count what you manage: `terraform -chdir=infra state list | wc -l`. Count again after each lab.
3. **Add a resource yourself:** add a third storage container `"archive"` in `main.tf`, then open a PR and read the plan (`1 to add`).
4. **Import exercise:** create a resource group by hand (`az group create -n rg-import-test -l canadacentral`). Write an `azurerm_resource_group` block plus an `import {}` block, run `terraform plan`, and see that it imports instead of creating. Delete both afterwards.
5. **`moved` exercise:** rename `azurerm_resource_group.shared` to `.ops` and add a `moved {}` block. The plan should show 0 to destroy.
6. **Break `fmt`:** mess up the indentation in a `.tf` file and push. CI fails at `terraform fmt`.

**Prove it:** a screenshot of a PR plan comment, plus `terraform state list | wc -l`.

**Interview story:** "I split the platform into reusable modules (network, App Service, App Gateway, VMs, Key Vault and so on), with one tfvars file per environment. Each environment's state is stored remotely in Azure Storage with Entra ID auth, and nothing is changed by hand. Every change is a PR with a plan review, and I've used `import` and `moved` blocks to bring existing resources under Terraform without recreating them."

---

## Lab 2: Landing zone and environment segregation

**Resume:** *Led the migration of a business-critical application to an Azure Landing Zone with complete environment segregation across 40+ workloads.*

**Do**
1. Compare the four tfvars files. Each environment has its own VNet range (10.10/10.20/10.30/10.40), resource groups, state file, GitHub environment and approval rules.
2. Explain the three resource groups: **network** is owned by the network team, **app** by the app team, **shared** holds ops tooling (Key Vault, monitoring, backup).
3. **Migration drill:** pretend the web app was built by hand. Create a Storage account by hand in the dev app RG, then bring it into Terraform with an `import {}` block. That is a "lift into the landing zone" in miniature.
4. Show that the environments are segregated: `az network vnet list -o table`. The address spaces don't overlap and there's no peering, so dev can't reach prod.
5. Deploy QA as well and show that the same code produces two separate stacks.

**Prove it:** `az group list --query "[?tags.managed_by=='terraform'].{name:name, env:tags.environment}" -o table`

**Interview story:** "Each environment is a separate stack: its own network, resource groups, state file and approval gate, all created from one codebase. To migrate, I imported the existing resources, compared the plans until they showed no changes, and then cut traffic over."

---

## Lab 3: GitHub Actions optimization (measure your own 35–40%)

**Resume:** *Improved CI/CD deployment efficiency by 35–40% by optimizing pipelines with GitHub Actions, cutting release time for 15+ microservices.*

**Build:** `enable_aks = true` (the containers need AKS and ACR), then run `./scripts/set-github-env-vars.sh dev <owner>/<repo>`.

**Do**
1. Read `.github/workflows/apps-ci-cd.yml`. Its four optimizations: **path filtering**, a **parallel matrix**, **Docker layer caching** (`type=gha`) and **remote builds** for the web app and Function App.
2. **Baseline:** Actions → Apps CI/CD → Run workflow → `optimized = false`. This builds all four services with no cache. Run it twice.
3. **Optimized:** change one line in `apps/orders-api/server.js`, then push to main. Only orders-api builds, and it uses cached layers. Repeat with 2–3 small commits.
4. Measure: `./scripts/pipeline-timing.sh apps-ci-cd.yml`
5. Calculate: `(baseline − optimized) / baseline × 100`.
6. Stretch goal: commit a `package-lock.json` and add `cache: npm` to a setup-node step.

**Prove it:** the output of `pipeline-timing.sh`, plus the Actions run list showing only the changed service building.

**Interview story:** "Every commit was rebuilding and redeploying every service. I added change detection so only the services that changed get built, ran those builds in parallel, cached Docker layers between runs, and moved dependency installs to the server. I measured before and after with the GitHub API, and release time dropped by about a third or more."

---

## Lab 4: Azure DevOps

**Resume (skills):** *CI/CD: GitHub Actions, Azure DevOps.*

**Do**
1. Create a free Azure DevOps organization and project, then import this GitHub repo (or connect it).
2. Follow the setup comments at the top of `azure-pipelines/terraform-pipeline.yml`: a workload identity federation service connection, the `terraform-state` variable group, and environments with approvals.
3. Create the pipeline from that YAML file. Look at the **template** usage and the `each` loop that generates one stage per environment.
4. Compare it with GitHub Actions. Concepts that map across: service connection ↔ OIDC federated credential, environment approvals ↔ environment reviewers, templates ↔ reusable workflows and composite actions.

**Prove it:** a screenshot of a pipeline run with the stages Validate → dev → qa → uat → prod.

**Interview story:** "I've built the same Terraform delivery in both tools. Both use OIDC with no stored secrets, and both have per-environment approvals. In Azure DevOps I used YAML templates and parameter loops; in GitHub Actions, reusable workflows and composite actions."

---

## Lab 5: Promoting through dev → QA → UAT → prod

**Resume:** *End-to-end infrastructure deployment for 15+ projects across development, QA, UAT and production, with zero critical issues at go-live.*

**Do**
1. Make a small change, for example the `alert_email` tag, in **all** tfvars files. Open a PR and read all **four** plan comments. That's your pre-go-live review.
2. Merge, then watch Terraform CD run dev → QA → UAT (it waits for approval) → prod (waits for approval).
3. **Drift drill:** in the portal, add a tag to the dev web app by hand. Run **Drift detection** manually. It opens a GitHub issue. Fix it by re-running CD, which puts the code's state back.
4. **Bad change drill:** set `app_service_sku = "X9"` in dev and push a PR. `terraform validate` passes, but the plan or apply fails in dev, and the change never reaches prod.
5. Write a go-live checklist: plan reviewed, apply succeeded in UAT, smoke tests passed, alerts quiet, rollback plan ready.

**Prove it:** a screenshot of the CD run graph with the approval gates, and the drift issue.

**Interview story:** "Every change goes through the same promotion path, with a plan reviewed per environment, so by the time it reaches prod it has already run three times. Drift detection catches manual changes before they cause surprises. That's how go-lives stay uneventful."

---

## Lab 6: Zero-downtime releases and 99.9% availability

**Resume:** *Zero-downtime production cutovers and releases, maintaining 99.9% availability.*

**Build:** in dev, set `app_service_sku = "S1"` and `enable_staging_slot = true`. Keep AKS from Lab 3 if you're doing part B.

**Do: (A) App Service blue/green**
1. In a second terminal, start a traffic loop:
   ```bash
   URL=https://<web app hostname>/healthz
   while true; do curl -s -o /dev/null -w "%{http_code}\n" $URL; sleep 0.5; done | tee swap-test.txt
   ```
2. Change the text in `apps/web/server.js` and push. The pipeline deploys to **staging**, smoke-tests it, then **swaps** it into production.
3. Stop the loop: `sort swap-test.txt | uniq -c`. It should show only `200`s.
4. Rollback drill: `az webapp deployment slot swap -g <app rg> -n <web app> --slot staging --target-slot production`.

**Do: (B) AKS rolling update**
1. Get the service IP with `kubectl get svc orders-api`. Run the same curl loop against `http://<IP>/`.
2. Push a change to orders-api. The pods are replaced one at a time (`maxUnavailable: 0`, readiness probes).
3. Count the status codes again. Then delete `readinessProbe` from the manifest, deploy again, and see whether errors appear. That shows why the probe matters.

**Availability:** an App Insights **availability test** checks `/healthz` from 3 locations every 5 minutes, with an alert if 2 or more locations fail. Calculate your SLA with query #1 in `kql/queries.kql`. For reference, 99.9% over a month allows 43 minutes of downtime.

**Prove it:** the `uniq -c` output (all 200s) and the SLA query result.

**Interview story:** "On App Service I deploy to a staging slot, warm it up, smoke-test it, then swap, and rolling back is another swap. On AKS, rolling updates with surge capacity, readiness probes and PodDisruptionBudgets mean there's always healthy capacity. I measure availability with synthetic tests rather than guessing."

---

## Lab 7: Kubernetes upgrades and patching

**Resume:** *Orchestrated Kubernetes cluster upgrades and patching across 20+ clusters with minimal disruption.*

**Build:** `enable_aks = true`, `aks_upgrade_channel = "none"`. Pin a version **one minor below the latest**:
```bash
az aks get-versions -l canadacentral -o table
# in dev.tfvars, for example:
aks_kubernetes_version = "1.31"
aks_node_pool_version  = "1.31"
```

**Do**
1. Deploy the APIs (Lab 3) and start the curl loop from Lab 6.
2. Check what's available: `az aks get-upgrades -g <app rg> -n <aks> -o table`
3. **Control plane first:** PR with `aks_kubernetes_version = "1.32"`, then merge. In another terminal, run `kubectl version` and `kubectl get nodes -o wide`. The nodes are still on the old version.
4. **Then the node pools:** PR with `aks_node_pool_version = "1.32"`. Watch `kubectl get nodes -w`: a surge node joins, an old node is cordoned and drained, and the pods move. Your PDB keeps 1 pod of each API running the whole time.
5. **Node OS patching:** `az aks nodepool upgrade -g <rg> --cluster-name <aks> -n user --node-image-only`
6. **Automate it:** set `aks_upgrade_channel = "patch"` and look at the maintenance windows in `modules/aks/main.tf` (Sunday 02:00 for Kubernetes, Saturday 02:00 for the node OS).
7. Write a runbook: check deprecated APIs → back up manifests → upgrade the control plane → upgrade node pools one at a time → verify → roll back by redeploying the previous manifests.

**Prove it:** `kubectl get nodes -o wide` before and after, the curl loop counts, and KQL query #15 showing the kubelet versions changing.

**Interview story:** "I always upgrade the control plane first and node pools second, one pool at a time, with surge capacity and PDBs so workloads keep running. Version pins live in Terraform, so an upgrade is a reviewed PR. I run patch-level auto-upgrades and node OS updates inside maintenance windows. With many clusters, I roll out in waves: dev clusters first, then QA, then prod."

---

## Lab 8: IAM, Azure RBAC and guardrails

**Resume:** *Strengthened IAM policies and access controls using Azure RBAC across 100+ resources.*

**Do**
1. **Pipeline identity:** list what it's allowed to do: `az role assignment list --assignee <AZURE_CLIENT_ID> --all -o table`. Explain why it has a narrow custom role ("Terraform Governance Writer") instead of Owner.
2. **Groups, not users:** in Entra ID, create the groups `grp-dev-readers` and `grp-dev-vm-operators`. Put their object IDs in `reader_object_ids` and `vm_operator_object_ids`, then open a PR.
3. **Custom role:** read `modules/governance/main.tf`. **VM Operator** can start, restart and deallocate VMs, but can't delete or resize them. Add a test user to the operator group and try both. The delete should fail.
4. **Managed identities:** the web app reads Key Vault with **Key Vault Secrets User**. There are no keys in app settings. Confirm with `az role assignment list --scope <key vault id> -o table`.
5. **Policy:** try to create a VM that breaks the rules:
   ```bash
   az vm create -g rg-<prefix>-dev-app -n policytest --image Ubuntu2204 --size Standard_D16s_v5
   ```
   It fails with `RequestDisallowedByPolicy`. Try a different region too.
6. **Locks:** set `enable_resource_locks = true`, then try deleting a resource in the portal. Turn locks off before you destroy.
7. **Audit:** KQL query #14 shows who changed role assignments.

**Prove it:** a screenshot of the policy denial, and the role assignment list.

**Interview story:** "Access goes to groups, never directly to people. I use built-in roles where they fit and custom roles when least privilege needs it. Apps use managed identities, pipelines use OIDC, and nobody has stored secrets. Azure Policy blocks the wrong regions and SKUs, and I audit role changes with KQL."

---

## Lab 9: Application Gateway configuration and troubleshooting

**Resume:** *Managed Application Gateway configuration and resolved network-related issues.*

**Build:** `enable_app_gateway = true` (WAF_v2 is one of the pricier resources, so do this lab in a single sitting).

**Do**
1. Browse to `http://<app_gateway_public_ip>/`. Then browse to the web app's own URL and get a **403**: the app only accepts traffic from the gateway subnet.
2. Check backend health:
   ```bash
   az network application-gateway show-backend-health -g rg-<prefix>-dev-network -n agw-<prefix>-dev \
     --query "backendAddressPools[].backendHttpSettingsCollection[].servers[].{server:address,health:health}" -o table
   ```
3. **Break/fix 1, 502 Bad Gateway:** in the portal, change the health probe path to `/broken`. The site returns 502, and backend health shows Unhealthy. Find the cause in AGWAccessLogs (KQL #12), then fix it by running Drift detection followed by CD.
4. **Break/fix 2, host header:** turn off "Pick host name from backend address" in the backend settings. App Service rejects requests with the wrong Host header. Explain why App Service needs this setting.
5. **Break/fix 3, NSG:** delete the `allow-gateway-manager` rule from the appgw subnet NSG. Changes to the gateway fail, because v2 gateways need ports 65200–65535 open to GatewayManager. Restore it with Terraform.
6. **WAF:** `curl "http://<ip>/?q=<script>alert(1)</script>"`. In Detection mode (dev/UAT) the request is logged; in Prevention mode (prod) it's blocked with a 403. Check KQL #11.
7. **Network tools:** use `az network watcher test-ip-flow` and `az network nic list-effective-nsg` on a VM NIC.

**Prove it:** screenshots of backend health Unhealthy → Healthy, and a WAF log entry.

**Interview story:** "A 502 from App Gateway is almost always the backend: a failing probe, a host-name mismatch or an NSG. My order of checks is backend health, then access logs, then probe config, then effective NSG rules. For App Service backends, the usual fix is host-name override plus probes that use the backend's host name."

---

## Lab 10: Linux and Windows VMs, Load Balancer, Functions, Logic Apps

**Resume:** *Deployed, configured and managed 200+ Linux and Windows VMs for high availability; Load Balancer for high-traffic workloads; Function Apps and Logic Apps.*

**Build:** `enable_ha_vms = true`, `enable_logic_app = true` (and `enable_ops_vm = true`, which is already on).

**Do**
1. Run `curl http://<lb_public_ip>/` several times. Responses rotate between the Linux nginx VMs and the Windows IIS VM, in different zones.
2. **HA test:** run the curl loop, then stop one VM: `az vm deallocate -g <app rg> -n vm-<prefix>-dev-lnx1`. The probe marks it down within about 10 seconds, and traffic keeps flowing.
3. **Scale:** set `ha_linux_vm_count = 4` and open a PR. Read the plan: NICs, VMs, pool associations, backup items and monitoring links are all added automatically. That's how you manage hundreds of VMs: change a number, not a portal form.
4. **Run commands on private VMs** (there's no public IP):
   ```bash
   az vm run-command invoke -g <app rg> -n vm-<prefix>-dev-lnx1 --command-id RunShellScript --scripts "systemctl status nginx"
   az vm run-command invoke -g <app rg> -n vm-<prefix>-dev-win1 --command-id RunPowerShellScript --scripts "Get-Service W3SVC"
   ```
5. **Patching:** the VMs use `AutomaticByPlatform`. In the portal, go to **Azure Update Manager**, check updates, then run a one-time update. Check compliance with KQL #8. The Windows admin password is in Key Vault (`windows-admin-password`).
6. **Functions:** push a change to `apps/notifications-func`, then test it:
   ```bash
   KEY=$(az functionapp function keys list -g <app rg> -n <func> --function-name notify --query default -o tsv)
   curl -X POST "https://<func>.azurewebsites.net/api/notify?code=$KEY" -d '{"to":"ops","message":"hi"}'
   ```
7. **Logic Apps:** open the workflow's run history (it runs every 15 minutes). Extend it with a condition: if the status isn't 200, call the Function's `/notify`.

**Prove it:** the curl output alternating between hosts, and the deallocate test with no errors.

**Interview story:** "VMs sit in availability zones behind a Standard Load Balancer with health probes, so losing a VM or a zone doesn't cause an outage. They have no public IPs; admins use Entra ID login or run-command. Patching is platform-managed and tracked in Update Manager. Scaling is a variable change in Terraform, which brings backup and monitoring along automatically."

---

## Lab 11: Storage: Blob, Table, File and lifecycle

**Resume:** *Configured and managed Azure Storage Accounts (Blob, Table and File), supporting 500+ TB of data with integrity and accessibility.*

**Do**
1. Give yourself data access (as a habit, use RBAC rather than keys):
   ```bash
   SA=<storage account>; SA_ID=$(az storage account show -n $SA --query id -o tsv)
   az role assignment create --assignee <your object id> --role "Storage Blob Data Contributor" --scope $SA_ID
   az role assignment create --assignee <your object id> --role "Storage Table Data Contributor" --scope $SA_ID
   ```
2. **Blob:** `az storage blob upload --account-name $SA -c data -n test.txt -f ./README.md --auth-mode login`
3. **Integrity:** upload it again (versioning keeps both copies), then delete it and restore it from soft delete in the portal.
4. **Table:** `az storage entity insert --account-name $SA -t orders --entity PartitionKey=2026 RowKey=1 item=widget --auth-mode login`
5. **File share:** portal → shared → **Connect** → copy the Linux script, then run it on the ops VM with `run-command`. Now the files are visible to VMs over SMB.
6. **Lifecycle (the 500 TB cost lever):** read the rule in `modules/storage`: Cool after 30 days, delete after 365. Explain hot, cool, cold and archive, and why archive isn't allowed on ZRS/GZRS accounts.
7. **Bulk copy:** use `azcopy copy` between two containers, and talk about throughput for very large datasets.

**Prove it:** a screenshot of the versions or soft-delete restore, and the lifecycle rule.

**Interview story:** "For data integrity I use versioning, soft delete and redundancy chosen per environment (LRS in dev, GZRS in prod). Access goes through Entra ID RBAC, not account keys. At large scale the main cost lever is lifecycle tiering, and for bulk moves I use AzCopy."

---

## Lab 12: Backup and disaster recovery (RSV + ASR, RPO/RTO)

**Resume:** *Set up Recovery Services Vaults for backup and site recovery to meet RPO/RTO targets; planned, configured and tested ASR failover and failback.*

**Build:** `enable_site_recovery = true` (the ops VM must be on). Replication to Canada East takes 30–60 minutes to finish its first sync.

**Do: Backup**
1. Trigger a backup now: portal → Recovery Services Vault `rsv-<prefix>-dev` → Backup items → ops VM → **Backup now**.
2. **File-level restore:** Restore → File Recovery → mount the recovery point and copy a file back.
3. Check RPO compliance with KQL #10 (no VM should be more than 24 hours since its last backup).

**Do: Site Recovery (A2A)**
1. Vault `rsv-<prefix>-dev-asr` (Canada East) → Replicated items. Wait for **Protected**.
2. **Test failover:** choose the latest recovery point and the DR VNet, then confirm the VM boots in Canada East. **Time it**: that's your measured RTO. Then **Cleanup test failover**.
3. Full drill (optional, dev only): **Failover** → **Commit** → **Re-protect** (reverse replication) → **Failback**.
4. Monitor replication health and RPO in seconds with KQL #20.
5. Write a DR runbook: trigger criteria, who approves, the steps, DNS/traffic switch-over, validation, failback.

**Prove it:** a screenshot of the test failover job with its duration, and the RPO query.

**Interview story:** "Backup and DR are different tools. Backup (Recovery Services Vault) protects against data loss, with daily or weekly policies and GRS in prod. Site Recovery protects against a regional outage by continuously replicating to the paired region. I test-failover regularly, because an RTO you haven't measured is a guess."

**Clean up:** set `enable_site_recovery = false` and apply. If Terraform reports that items are still protected, disable replication in the portal first.

---

## Lab 13: Azure Monitor, Log Analytics and KQL

**Resume:** *Used Azure Monitor and Log Analytics to collect and analyze telemetry from 500+ Azure resources.*

**Do**
1. See what's being collected: every module sends diagnostics to one Log Analytics workspace (NSG, Key Vault, App Gateway, App Service, AKS, Logic App, backup, ASR), plus VM guest data through Azure Monitor Agent and the Data Collection Rules.
2. Run all 20 queries in `kql/queries.kql`. Change one, for example adding `| render timechart`.
3. **Fire an alert:** stress the ops VM until CPU passes 85%:
   ```bash
   az vm run-command invoke -g <app rg> -n vm-<prefix>-dev-ops --command-id RunShellScript \
     --scripts "sudo apt-get install -y stress-ng && nohup stress-ng --cpu 0 --timeout 1500s >/dev/null 2>&1 &"
   ```
   Within about 15 minutes you get an email from the action group.
4. **Write your own alert:** a log search alert on KQL #6 (SSH failures). Add it to Terraform with `azurerm_monitor_scheduled_query_rules_alert_v2`.
5. **Workbook:** combine the queries for SLA, VM CPU, backup status and WAF blocks into one Azure Workbook.

**Prove it:** the alert email, and a workbook screenshot.

**Interview story:** "I send everything to one workspace through diagnostic settings and Data Collection Rules, defined in Terraform so new resources are monitored from day one. I alert on symptoms users feel (availability, 5xx) as well as causes (CPU, backup failures), and I use KQL for root-cause analysis."

---

## Lab 14: Azure AI Foundry and model deployment

**Resume:** *Azure AI Foundry, AI models, model deployment.*

**Build:** `enable_ai = true`. First check that the model is available in that region:
```bash
az cognitiveservices model list -l eastus2 --query "[?model.name=='gpt-4.1-mini'].model.version" -o tsv
```
If the model has been retired or moved, update `ai_model_name` and `ai_model_version` in `variables.tf`.

**Do**
1. Apply, then open **ai.azure.com**. Your `ais-<prefix>-dev-…` resource and its deployment are listed there. Try it in the **playground**.
2. Browse to `https://<web app>/` and use the **Ask** box. The web app calls the model with its **managed identity**; key auth is disabled (`local_auth_enabled = false`).
3. Change `capacity` (thousands of tokens per minute) in the module and see it as an in-place update in the plan.
4. Deploy a **second model** by adding another `azurerm_cognitive_deployment`. Compare the models in the playground.
5. Look at usage and throttling in the resource's **Metrics** (tokens, requests, 429s).

**Prove it:** a screenshot of the deployment in the Foundry portal and of the web app's answer.

**Interview story:** "I deploy AI models with Terraform like any other infrastructure: the model, version and capacity are reviewed in a PR. Apps authenticate with managed identity and API keys are disabled. Diagnostics go to Log Analytics, and I watch token usage and 429s to size capacity."

---

## Suggested 4-week plan

| Week | Labs | Approximate running cost |
|---|---|---|
| 1 | 0, 1, 2, 5, 8 | Low (dev + QA basics) |
| 2 | 3, 4, 6, 7 | Medium (AKS) – destroy daily |
| 3 | 9, 10, 11, 13 | Medium (App Gateway, VMs) – destroy daily |
| 4 | 12, 14 + write up the portfolio | Medium (ASR) |

**Portfolio:** keep the repo public (it has no secrets) and add a `docs/screenshots/` folder with the "Prove it" images. Link it from your resume and LinkedIn as *"Azure landing zone: Terraform + GitHub Actions (hands-on lab)"*.
