# Recovery Services Vault + daily VM backup policy (RPO 24h).

variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "storage_mode_type" { type = string } # LocallyRedundant | GeoRedundant
variable "daily_retention_count" { type = number }
variable "weekly_retention_count" { type = number }
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

resource "azurerm_recovery_services_vault" "this" {
  name                = "rsv-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Standard"
  storage_mode_type   = var.storage_mode_type
  soft_delete_enabled = true
  tags                = var.tags
}

resource "azurerm_backup_policy_vm" "daily" {
  name                = "bkpol-${var.name_prefix}-daily"
  resource_group_name = var.resource_group_name
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  timezone            = "Eastern Standard Time"

  backup {
    frequency = "Daily"
    time      = "23:00"
  }

  retention_daily {
    count = var.daily_retention_count
  }

  retention_weekly {
    count    = var.weekly_retention_count
    weekdays = ["Sunday"]
  }
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                           = "diag-to-law"
  target_resource_id             = azurerm_recovery_services_vault.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "CoreAzureBackup"
  }
  enabled_log {
    category = "AddonAzureBackupJobs"
  }
}

output "vault_name" { value = azurerm_recovery_services_vault.this.name }
output "vm_policy_id" { value = azurerm_backup_policy_vm.daily.id }
