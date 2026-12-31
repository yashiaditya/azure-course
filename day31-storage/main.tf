terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    time    = { source = "hashicorp/time", version = "~> 0.12" }
  }
}

provider "azurerm" {
  features {}
  subscription_id = "d8b40062-3ff4-4644-a1ed-d7abd36f979c"
}

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day31-storage"
  location = "eastus2"
}

resource "azurerm_storage_account" "sa" {
  name                            = "stday31${random_string.suffix.result}"
  location                        = azurerm_resource_group.rg.location
  resource_group_name             = azurerm_resource_group.rg.name
  account_kind                    = "StorageV2"
  account_tier                    = "Standard"
  account_replication_type        = "LRS" # 3 copies, one datacenter
  access_tier                     = "Hot"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false # Day 14's Checkov rule!

  blob_properties {
    versioning_enabled = true # keep every old version

    delete_retention_policy {
      days = 7 # soft delete for blobs
    }

    container_delete_retention_policy {
      days = 7 # soft delete for containers
    }
  }
}

resource "azurerm_storage_container" "docs" {
  name                  = "docs"
  storage_account_id    = azurerm_storage_account.sa.id
  container_access_type = "private"
}

resource "azurerm_storage_table" "orders" {
  name                 = "orders"
  storage_account_name = azurerm_storage_account.sa.name
}

# ---------- DATA-plane roles for me (control-plane Owner is not enough) ----------
resource "azurerm_role_assignment" "me_blob" {
  scope                = azurerm_storage_account.sa.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "me_table" {
  scope                = azurerm_storage_account.sa.id
  role_definition_name = "Storage Table Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "time_sleep" "rbac" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.me_blob, azurerm_role_assignment.me_table]
}

output "account" {
  value = azurerm_storage_account.sa.name
}
