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

locals {
  location = "eastus2"
}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day32-files"
  location = local.location
}

# ---------- Storage: file share + logs container + lifecycle ----------
resource "azurerm_storage_account" "sa" {
  name                            = "stday32${random_string.suffix.result}"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
}

resource "azurerm_storage_share" "share" {
  name               = "share"
  storage_account_id = azurerm_storage_account.sa.id
  quota              = 5 # GB
}

resource "azurerm_storage_container" "logs" {
  name                  = "logs"
  storage_account_id    = azurerm_storage_account.sa.id
  container_access_type = "private"
}

# Automatic cost control for everything under logs/
resource "azurerm_storage_management_policy" "lifecycle" {
  storage_account_id = azurerm_storage_account.sa.id

  rule {
    name    = "logs-lifecycle"
    enabled = true

    filters {
      prefix_match = ["logs/"]
      blob_types   = ["blockBlob"]
    }

    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than    = 30
        tier_to_archive_after_days_since_modification_greater_than = 90
        delete_after_days_since_modification_greater_than          = 365
      }
    }
  }
}

# Data role for me (needed to create a USER DELEGATION SAS)
resource "azurerm_role_assignment" "me_blob" {
  scope                = azurerm_storage_account.sa.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "time_sleep" "rbac" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.me_blob]
}

# ---------- A VM to mount the share ----------
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day32"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.97.0.0/16"]
}

resource "azurerm_subnet" "vm" {
  name                            = "snet-vm"
  resource_group_name             = azurerm_resource_group.rg.name
  virtual_network_name            = azurerm_virtual_network.vnet.name
  address_prefixes                = ["10.97.1.0/24"]
  default_outbound_access_enabled = true # to install cifs-utils
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-day32"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.vm.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "random_password" "vm" {
  length  = 20
  special = true
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                            = "vm-day32"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe"
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.vm.id]

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

output "account" {
  value = azurerm_storage_account.sa.name
}

# Script to run INSIDE the VM: mount the share over SMB 3.1.1
output "mount_script" {
  sensitive = true # contains the storage key
  value     = <<-EOT
    set -e
    apt-get update -qq && apt-get install -y -qq cifs-utils
    mkdir -p /mnt/share
    mount -t cifs //${azurerm_storage_account.sa.name}.file.core.windows.net/share /mnt/share -o username=${azurerm_storage_account.sa.name},password=${azurerm_storage_account.sa.primary_access_key},serverino,vers=3.1.1,dir_mode=0777,file_mode=0777
    echo "hello from $(hostname) at $(date)" > /mnt/share/from-vm.txt
    df -h /mnt/share | tail -1
    ls -l /mnt/share
  EOT
}
