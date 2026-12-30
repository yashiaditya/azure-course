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
## Week 5 interview answers (Days 22–26)

### Q7. How do you troubleshoot a 502 on Application Gateway?
- S: App Gateway v2 in front of a VM backend; users got 502 Bad Gateway.
- A: First Backend health (`az network application-gateway show-backend-health`).
  - "Cannot connect" -> app stopped, wrong port, or NSG/UDR blocking.
  - "Invalid status code 404 / status mismatch" -> probe path wrong.
  The same "cannot connect" message had two different causes (stopped service, port 8080),
  so I pair it with recent changes (Git, activity log) and compare code vs live config
  (`az network application-gateway probe show`). One 502 was a one-letter typo: /healthy vs /healthz.
- R: Fixed each in minutes; the gateway only routes to healthy backends, so a bad probe alone can take a site down.

### Q8. How do you design RBAC?
- Role assignment = WHO (principal) + WHAT (role) + WHERE (scope); scope inherits downwards.
- Least privilege, smallest scope, assign to GROUPS not people, PIM for admin rights.
- Custom role when built-in is too broad: "VM Operator" = read/start/stop/restart, no delete.
  Tested as a group member: restart succeeded, delete failed with AuthorizationFailed
  (the error names who, what action, and scope).
- Our pipeline has no Owner: Contributor + RBAC Administrator + Blob Data Contributor on the
  state account only + a narrow custom role for policies/locks.

### Q9. How do apps get secrets without passwords?
- Managed identity (system-assigned) = authentication; Azure manages the credential.
- RBAC on Key Vault = authorization (Key Vault Secrets User for apps, Officer for admins).
- Inside the VM: token from IMDS (169.254.169.254), then call Key Vault.
- Without the role: 403 ForbiddenByRbac, "assignment not found" (identity OK, role missing).
  After granting Secrets User in Terraform: secret read, nothing stored anywhere.
- Soft delete + purge protection in production.

### Q10. RBAC vs Azure Policy vs locks?
- RBAC: WHO may act. Policy: WHAT may exist, applies even to Owners. Locks: protect against accidental delete/change.
- Built-in policies assigned with Terraform: Allowed locations (eastus2) and Require "owner" tag.
  Wrong region / missing tag -> RequestDisallowedByPolicy with the assignment name; compliant -> allowed.
- CanNotDelete lock -> ScopeLocked, even for an Owner; removing the lock is a deliberate, logged step.
- Start policies in Audit, then Deny; assign at management-group level for governance at scale.
- Activity log shows who changed policies, roles and locks; alert on these in Log Analytics.

### Q11. "VM A can't reach VM B" — how do you troubleshoot?
1. Is the target up and listening?
2. NSG: IP flow verify (which rule allows/denies) + effective security rules on the NIC.
3. Routing: next hop (VirtualNetwork / Internet / VirtualAppliance via a UDR).
4. End to end: connection troubleshoot.
- Lessons: NSGs stop at the first match by priority (a deny at 200 does nothing below an allow at 150);
  a subnet with no NSG = NsgsNotAppliedOnNic = no filtering at all (enforce with Policy);
  when NSG says Allow but the connection fails, the service isn't listening.
- Terraform gotcha: never mix inline security_rule blocks with separate azurerm_network_security_rule
  on the same NSG; they delete each other. `terraform state rm` to forget a resource that is already gone.