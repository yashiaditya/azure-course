# General-purpose v2 storage with versioning and soft delete for data protection.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "replication_type" { type = string }
variable "containers" {
  type    = list(string)
  default = []
}
variable "tags" { type = map(string) }

resource "azurerm_storage_account" "this" {
  name                            = var.name
  location                        = var.location
  resource_group_name             = var.resource_group_name
  account_tier                    = "Standard"
  account_replication_type        = var.replication_type
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  tags                            = var.tags

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 14
    }
    container_delete_retention_policy {
      days = 14
    }
  }
}

resource "azurerm_storage_container" "this" {
  for_each = toset(var.containers)

  name                  = each.value
  storage_account_id    = azurerm_storage_account.this.id
  container_access_type = "private"
}

variable "tables" {
  type    = list(string)
  default = []
}

variable "file_shares" {
  description = "Map of share name => quota in GB."
  type        = map(number)
  default     = {}
}

resource "azurerm_storage_table" "this" {
  for_each = toset(var.tables)

  name                 = each.value
  storage_account_name = azurerm_storage_account.this.name
}

resource "azurerm_storage_share" "this" {
  for_each = var.file_shares

  name               = each.key
  storage_account_id = azurerm_storage_account.this.id
  quota              = each.value
}

# Lifecycle: the cost lever for large data estates. Blobs under data/ move to
# Cool after 30 days and are deleted after a year; old versions are cleaned up.
resource "azurerm_storage_management_policy" "this" {
  storage_account_id = azurerm_storage_account.this.id

  rule {
    name    = "data-tiering"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["data/"]
    }
    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than = 30
        delete_after_days_since_modification_greater_than       = 365
      }
      version {
        delete_after_days_since_creation = 30
      }
    }
  }
}

output "id" { value = azurerm_storage_account.this.id }
output "name" { value = azurerm_storage_account.this.name }
output "primary_access_key" {
  value     = azurerm_storage_account.this.primary_access_key
  sensitive = true
}
