# Azure Site Recovery, Azure-to-Azure (A2A): replicate a VM from the primary
# region to a DR region. Practise test failover, failover and failback with it.

variable "name_prefix" { type = string }
variable "primary_location" { type = string }
variable "dr_location" { type = string }
variable "dr_address_space" { type = string }
variable "subscription_id" { type = string }
variable "source_vm_id" { type = string }
variable "source_vm_resource_group_name" { type = string }
variable "source_os_disk_name" { type = string }
variable "source_nic_id" { type = string }
variable "source_vnet_id" { type = string }
variable "target_subnet_name" { type = string }
variable "recovery_point_retention_minutes" {
  type    = number
  default = 1440 # 24h of recovery points
}
variable "app_consistent_frequency_minutes" {
  type    = number
  default = 240
}
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

locals {
  os_disk_id = "/subscriptions/${var.subscription_id}/resourceGroups/${var.source_vm_resource_group_name}/providers/Microsoft.Compute/disks/${var.source_os_disk_name}"
}

resource "azurerm_resource_group" "dr" {
  name     = "rg-${var.name_prefix}-dr"
  location = var.dr_location
  tags     = var.tags
}

# The vault lives in the DR region so it survives a primary-region outage.
resource "azurerm_recovery_services_vault" "dr" {
  name                = "rsv-${var.name_prefix}-asr"
  location            = var.dr_location
  resource_group_name = azurerm_resource_group.dr.name
  sku                 = "Standard"
  soft_delete_enabled = false
  tags                = var.tags
}

resource "azurerm_site_recovery_fabric" "primary" {
  name                = "fabric-primary"
  resource_group_name = azurerm_resource_group.dr.name
  recovery_vault_name = azurerm_recovery_services_vault.dr.name
  location            = var.primary_location
}

resource "azurerm_site_recovery_fabric" "secondary" {
  name                = "fabric-secondary"
  resource_group_name = azurerm_resource_group.dr.name
  recovery_vault_name = azurerm_recovery_services_vault.dr.name
  location            = var.dr_location
}

resource "azurerm_site_recovery_protection_container" "primary" {
  name                 = "container-primary"
  resource_group_name  = azurerm_resource_group.dr.name
  recovery_vault_name  = azurerm_recovery_services_vault.dr.name
  recovery_fabric_name = azurerm_site_recovery_fabric.primary.name
}

resource "azurerm_site_recovery_protection_container" "secondary" {
  name                 = "container-secondary"
  resource_group_name  = azurerm_resource_group.dr.name
  recovery_vault_name  = azurerm_recovery_services_vault.dr.name
  recovery_fabric_name = azurerm_site_recovery_fabric.secondary.name
}

resource "azurerm_site_recovery_replication_policy" "this" {
  name                                                 = "policy-24h"
  resource_group_name                                  = azurerm_resource_group.dr.name
  recovery_vault_name                                  = azurerm_recovery_services_vault.dr.name
  recovery_point_retention_in_minutes                  = var.recovery_point_retention_minutes
  application_consistent_snapshot_frequency_in_minutes = var.app_consistent_frequency_minutes
}

resource "azurerm_site_recovery_protection_container_mapping" "this" {
  name                                      = "primary-to-secondary"
  resource_group_name                       = azurerm_resource_group.dr.name
  recovery_vault_name                       = azurerm_recovery_services_vault.dr.name
  recovery_fabric_name                      = azurerm_site_recovery_fabric.primary.name
  recovery_source_protection_container_name = azurerm_site_recovery_protection_container.primary.name
  recovery_target_protection_container_id   = azurerm_site_recovery_protection_container.secondary.id
  recovery_replication_policy_id            = azurerm_site_recovery_replication_policy.this.id
}

# DR network the VM fails over into.
resource "azurerm_virtual_network" "dr" {
  name                = "vnet-${var.name_prefix}-dr"
  location            = var.dr_location
  resource_group_name = azurerm_resource_group.dr.name
  address_space       = [var.dr_address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "dr" {
  name                 = var.target_subnet_name
  resource_group_name  = azurerm_resource_group.dr.name
  virtual_network_name = azurerm_virtual_network.dr.name
  address_prefixes     = [cidrsubnet(var.dr_address_space, 8, 3)]
}

resource "azurerm_site_recovery_network_mapping" "this" {
  name                        = "vnet-mapping"
  resource_group_name         = azurerm_resource_group.dr.name
  recovery_vault_name         = azurerm_recovery_services_vault.dr.name
  source_recovery_fabric_name = azurerm_site_recovery_fabric.primary.name
  target_recovery_fabric_name = azurerm_site_recovery_fabric.secondary.name
  source_network_id           = var.source_vnet_id
  target_network_id           = azurerm_virtual_network.dr.id
}

# Cache storage must be in the SOURCE region.
resource "random_string" "cache" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_storage_account" "cache" {
  name                            = "stasrcache${random_string.cache.result}"
  location                        = var.primary_location
  resource_group_name             = azurerm_resource_group.dr.name
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = var.tags
}

resource "azurerm_site_recovery_replicated_vm" "this" {
  name                                      = "replicated-ops-vm"
  resource_group_name                       = azurerm_resource_group.dr.name
  recovery_vault_name                       = azurerm_recovery_services_vault.dr.name
  source_recovery_fabric_name               = azurerm_site_recovery_fabric.primary.name
  source_vm_id                              = var.source_vm_id
  recovery_replication_policy_id            = azurerm_site_recovery_replication_policy.this.id
  source_recovery_protection_container_name = azurerm_site_recovery_protection_container.primary.name
  target_resource_group_id                  = azurerm_resource_group.dr.id
  target_recovery_fabric_id                 = azurerm_site_recovery_fabric.secondary.id
  target_recovery_protection_container_id   = azurerm_site_recovery_protection_container.secondary.id

  managed_disk {
    disk_id                    = local.os_disk_id
    staging_storage_account_id = azurerm_storage_account.cache.id
    target_resource_group_id   = azurerm_resource_group.dr.id
    target_disk_type           = "StandardSSD_LRS"
    target_replica_disk_type   = "StandardSSD_LRS"
  }

  network_interface {
    source_network_interface_id = var.source_nic_id
    target_subnet_name          = azurerm_subnet.dr.name
  }

  depends_on = [
    azurerm_site_recovery_protection_container_mapping.this,
    azurerm_site_recovery_network_mapping.this,
  ]
}

resource "azurerm_monitor_diagnostic_setting" "asr" {
  name                       = "diag-to-law"
  target_resource_id         = azurerm_recovery_services_vault.dr.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "AzureSiteRecoveryReplicatedItems"
  }
  enabled_log {
    category = "AzureSiteRecoveryJobs"
  }
  enabled_log {
    category = "AzureSiteRecoveryEvents"
  }
}

output "vault_name" { value = azurerm_recovery_services_vault.dr.name }
output "dr_resource_group" { value = azurerm_resource_group.dr.name }
