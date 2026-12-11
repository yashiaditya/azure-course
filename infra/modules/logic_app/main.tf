# Logic App (Consumption): every 15 minutes, call the web app's health endpoint.
# A small, real example of automating a backend workflow; extend it with
# email/Teams actions or a call to the Function App.

variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "health_url" { type = string }
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

resource "azurerm_logic_app_workflow" "this" {
  name                = "logic-${var.name_prefix}-healthcheck"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_logic_app_trigger_recurrence" "every_15m" {
  name         = "every-15-minutes"
  logic_app_id = azurerm_logic_app_workflow.this.id
  frequency    = "Minute"
  interval     = 15
}

resource "azurerm_logic_app_action_http" "health" {
  name         = "call-health-endpoint"
  logic_app_id = azurerm_logic_app_workflow.this.id
  method       = "GET"
  uri          = var.health_url
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                           = "diag-to-law"
  target_resource_id             = azurerm_logic_app_workflow.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated" # resource-specific tables (AGW*, AZKV*, AKS*, LogicApp*)

  enabled_log {
    category = "WorkflowRuntime"
  }
}

output "id" { value = azurerm_logic_app_workflow.this.id }
output "name" { value = azurerm_logic_app_workflow.this.name }
