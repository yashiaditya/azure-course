# Azure AI Foundry resource (kind = AIServices) with a model deployment.
# Key-based auth is disabled: apps call it with their managed identity.
# The resource and deployment appear in the Azure AI Foundry portal (ai.azure.com).

variable "name_prefix" { type = string }
variable "name_suffix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "model_name" { type = string }
variable "model_version" { type = string }
variable "deployment_sku" {
  type    = string
  default = "GlobalStandard"
}
variable "capacity" {
  description = "Thousands of tokens per minute."
  type        = number
  default     = 10
}
variable "user_principal_ids" {
  description = "Identities that may call the model (Cognitive Services OpenAI User)."
  type        = map(string)
  default     = {}
}
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

resource "azurerm_cognitive_account" "this" {
  name                  = "ais-${var.name_prefix}-${var.name_suffix}"
  location              = var.location
  resource_group_name   = var.resource_group_name
  kind                  = "AIServices"
  sku_name              = "S0"
  custom_subdomain_name = "ais-${var.name_prefix}-${var.name_suffix}"
  local_auth_enabled    = false
  tags                  = var.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_cognitive_deployment" "chat" {
  name                 = var.model_name
  cognitive_account_id = azurerm_cognitive_account.this.id

  model {
    format  = "OpenAI"
    name    = var.model_name
    version = var.model_version
  }

  sku {
    name     = var.deployment_sku
    capacity = var.capacity
  }
}

resource "azurerm_role_assignment" "users" {
  for_each = var.user_principal_ids

  scope                = azurerm_cognitive_account.this.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = each.value
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                       = "diag-to-law"
  target_resource_id         = azurerm_cognitive_account.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}

output "endpoint" { value = azurerm_cognitive_account.this.endpoint }
output "deployment_name" { value = azurerm_cognitive_deployment.chat.name }
output "id" { value = azurerm_cognitive_account.this.id }
