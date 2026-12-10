# Azure + AI course notes

## Day 2: Foundry with the CLI
- Quota is per subscription, per region, per model and deployment type.
- Entra ID token instead of API keys; Owner manages resources, Foundry User calls models.

## Day 3: Terraform basics
- init → plan → apply → destroy. Always read the plan; watch for "destroy" or "replace".

## Day 4: Foundry with Terraform
- Variables and tfvars per environment; API keys off in code; RBAC in code.