# Azure + AI course notes

## Day 2: Foundry with the CLI
- Quota is per subscription, per region, per model and deployment type.
- Entra ID token instead of API keys; Owner manages resources, Foundry User calls models.

## Day 3: Terraform basics
- init → plan → apply → destroy. Always read the plan; watch for "destroy" or "replace".

## Day 4: Foundry with Terraform
- Variables and tfvars per environment; API keys off in code; RBAC in code.## Week 2 interview answers (Days 7–11)

### Q1. How do you deploy infrastructure with Terraform in a pipeline?
- S: Azure landing zone with dev, QA, UAT and prod.
- T: No one should run `terraform apply` from a laptop.
- A: GitHub Actions. On a PR, CI runs fmt, validate, tflint and a plan for every environment and posts it on the PR. On merge, CD applies dev automatically; QA, UAT and prod wait for a required reviewer. Login uses OIDC federated credentials, so there are no secrets. State is in Azure Storage, one file per environment, with blob-lease locking.
- R: Every change is reviewed, repeatable and auditable; nobody needs Owner rights on their laptop.

### Q2. When do you use count vs for_each?
- count for an on/off switch, e.g. `count = var.enable_app_platform ? 1 : 0`.
- for_each for a collection addressed by key, e.g. subnets and storage containers.
- Why: with count, removing an item in the middle shifts the indexes and Terraform recreates others. With for_each, each item has a stable key, e.g. `this["archive"]`.
- Example: I added an `archive` container through a PR, and the plan showed exactly 1 to add.

### Q3. How do you bring existing (hand-made) resources under Terraform?
- `import` blocks plus `terraform plan -generate-config-out=generated.tf`.
- Review the generated code; fix invalid values (I had to delete `change_feed_retention_in_days = 0`).
- Goal: plan shows "0 to add, 0 to change, 0 to destroy", which means code matches reality.
- Rename safely with a `moved` block (no destroy), and protect critical resources with `lifecycle { prevent_destroy = true }`.

### Q4. How do you separate environments?
- Same code, a different `.tfvars` per environment.
- Non-overlapping VNets: dev 10.10/16, QA 10.20/16, UAT 10.30/16, prod 10.40/16.
- Separate state file per environment, so a dev change cannot touch prod.
- Tags (environment, owner, cost_center) for cost reports and policy.
- Approvals: dev automatic, higher environments need a reviewer.
- At enterprise scale: separate subscriptions under management groups (CAF), hub-and-spoke networking.

### Q5. Explain your subnet and NSG design.
- `cidrsubnet()` carves /24s out of the /16 (appgw, app-integration, ops, web) and a /22 for AKS, because each pod needs an IP. Ranges are planned up front with gaps for growth.
- One NSG per subnet, created with for_each, rules with dynamic blocks.
- Rules are evaluated by priority, lowest first; anything unmatched hits DenyAllInBound (65500).
- Example: the ops subnet allows SSH only from VirtualNetwork and explicitly denies the Internet.
- NSG logs go to Log Analytics for KQL troubleshooting.

### Q6. Tell me about a pipeline failure you fixed.
1. Quota: App Service and B2s VMs had no quota on the subscription. I added an `enable_app_platform` switch with count so the rest of the landing zone still deploys.
2. Config error: a setting was defined twice in qa.tfvars. CI's fmt/validate step failed before anything reached Azure; I removed the duplicate.
3. Transient Azure error: a Data Collection Rule failed as "invalid" right after the Log Analytics workspace was recreated. The same code had worked before, so I re-ran the failed job once and it passed. Lesson: check whether it's code or timing before changing code.
4. OIDC: login failed (AADSTS700213) because GitHub changed the token subject format; I added federated credentials matching the new subject.