# Key Vault using Azure RBAC (not access policies), with audit logs to Log Analytics.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tenant_id" { type = string }
variable "purge_protection_enabled" { type = bool }
variable "log_analytics_workspace_id" { type = string }
variable "secret_reader_principal_ids" {
  description = "Managed identities that get 'Key Vault Secrets User'."
  type        = map(string)
  default     = {}
}
variable "admin_object_ids" {
  description = "Users/groups that get 'Key Vault Secrets Officer'."
  type        = list(string)
  default     = []
}
variable "tags" { type = map(string) }

resource "azurerm_key_vault" "this" {
  name                       = var.name
  location                   = var.location
  resource_group_name        = var.resource_group_name
  tenant_id                  = var.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true
  purge_protection_enabled   = var.purge_protection_enabled
  soft_delete_retention_days = 30
  tags                       = var.tags
}

resource "azurerm_role_assignment" "secret_readers" {
  for_each = var.secret_reader_principal_ids

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "admins" {
  for_each = toset(var.admin_object_ids)

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                           = "diag-to-law"
  target_resource_id             = azurerm_key_vault.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated" # resource-specific tables (AGW*, AZKV*, AKS*, LogicApp*)

  enabled_log {
    category_group = "audit"
  }
}

output "id" { value = azurerm_key_vault.this.id }
output "uri" { value = azurerm_key_vault.this.vault_uri }
