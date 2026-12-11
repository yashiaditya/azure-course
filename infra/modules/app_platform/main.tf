# App Service plan + Linux Web App + Linux Function App.
# Both use managed identities, VNet integration, TLS 1.2+, FTP disabled, and App Insights.
# When restrict_to_subnet is true, the web app only accepts traffic from the App Gateway subnet.

variable "name_prefix" { type = string }
variable "name_suffix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "sku_name" { type = string }
variable "integration_subnet_id" { type = string }
variable "restrict_to_subnet" { type = bool }
variable "allowed_subnet_id" {
  type    = string
  default = null
}
variable "app_insights_connection_string" {
  type      = string
  sensitive = true
}
variable "key_vault_uri" { type = string }
variable "storage_account_name" { type = string }
variable "storage_account_access_key" {
  type      = string
  sensitive = true
}
variable "log_analytics_workspace_id" { type = string }
variable "enable_staging_slot" {
  description = "Blue/green deployments via a staging slot (needs Standard or Premium SKU)."
  type        = bool
  default     = false
}
variable "extra_app_settings" {
  type    = map(string)
  default = {}
}
variable "tags" { type = map(string) }

resource "azurerm_service_plan" "this" {
  name                = "asp-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  os_type             = "Linux"
  sku_name            = var.sku_name
  tags                = var.tags
}

resource "azurerm_linux_web_app" "this" {
  name                      = "app-${var.name_prefix}-${var.name_suffix}"
  location                  = var.location
  resource_group_name       = var.resource_group_name
  service_plan_id           = azurerm_service_plan.this.id
  https_only                = true
  virtual_network_subnet_id = var.integration_subnet_id
  tags                      = var.tags

  identity {
    type = "SystemAssigned"
  }

  site_config {
    always_on                         = true
    minimum_tls_version               = "1.2"
    ftps_state                        = "Disabled"
    vnet_route_all_enabled            = true
    health_check_path                 = "/healthz"
    health_check_eviction_time_in_min = 5
    ip_restriction_default_action     = var.restrict_to_subnet ? "Deny" : "Allow"

    application_stack {
      node_version = "20-lts"
    }

    dynamic "ip_restriction" {
      for_each = var.restrict_to_subnet ? [1] : []
      content {
        name                      = "allow-app-gateway"
        priority                  = 100
        action                    = "Allow"
        virtual_network_subnet_id = var.allowed_subnet_id
      }
    }
  }

  app_settings = local.web_app_settings

  # Deployments change the running code, not Terraform.
  lifecycle {
    ignore_changes = [app_settings["WEBSITE_RUN_FROM_PACKAGE"]]
  }
}

locals {
  web_app_settings = merge({
    APPLICATIONINSIGHTS_CONNECTION_STRING = var.app_insights_connection_string
    KEY_VAULT_URI                         = var.key_vault_uri
    SCM_DO_BUILD_DURING_DEPLOYMENT        = "true"
  }, var.extra_app_settings)
}

# Staging slot: deploy here, smoke test, then swap into production with no downtime.
resource "azurerm_linux_web_app_slot" "staging" {
  count = var.enable_staging_slot ? 1 : 0

  name                      = "staging"
  app_service_id            = azurerm_linux_web_app.this.id
  https_only                = true
  virtual_network_subnet_id = var.integration_subnet_id
  tags                      = var.tags

  identity {
    type = "SystemAssigned"
  }

  site_config {
    always_on              = true
    minimum_tls_version    = "1.2"
    ftps_state             = "Disabled"
    vnet_route_all_enabled = true
    health_check_path      = "/healthz"

    health_check_eviction_time_in_min = 5

    application_stack {
      node_version = "20-lts"
    }
  }

  app_settings = merge(local.web_app_settings, { SLOT_NAME = "staging" })
}

resource "azurerm_linux_function_app" "this" {
  name                       = "func-${var.name_prefix}-${var.name_suffix}"
  location                   = var.location
  resource_group_name        = var.resource_group_name
  service_plan_id            = azurerm_service_plan.this.id
  storage_account_name       = var.storage_account_name
  storage_account_access_key = var.storage_account_access_key
  https_only                 = true
  virtual_network_subnet_id  = var.integration_subnet_id
  tags                       = var.tags

  identity {
    type = "SystemAssigned"
  }

  site_config {
    always_on                              = true
    minimum_tls_version                    = "1.2"
    ftps_state                             = "Disabled"
    vnet_route_all_enabled                 = true
    application_insights_connection_string = var.app_insights_connection_string

    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    KEY_VAULT_URI   = var.key_vault_uri
    STORAGE_ACCOUNT = var.storage_account_name
  }
}

resource "azurerm_monitor_diagnostic_setting" "web" {
  name                       = "diag-to-law"
  target_resource_id         = azurerm_linux_web_app.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "AppServiceHTTPLogs"
  }
  enabled_log {
    category = "AppServiceConsoleLogs"
  }
}

output "web_app_id" { value = azurerm_linux_web_app.this.id }
output "web_app_default_hostname" { value = azurerm_linux_web_app.this.default_hostname }
output "web_app_principal_id" { value = azurerm_linux_web_app.this.identity[0].principal_id }
output "function_app_principal_id" { value = azurerm_linux_function_app.this.identity[0].principal_id }
output "web_app_name" { value = azurerm_linux_web_app.this.name }
output "function_app_name" { value = azurerm_linux_function_app.this.name }
output "staging_slot_principal_id" {
  value = var.enable_staging_slot ? azurerm_linux_web_app_slot.staging[0].identity[0].principal_id : null
}
