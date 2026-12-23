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

data "azurerm_client_config" "current" {} # who am I (to give myself vault access)

locals {
  location        = "eastus2"
  grant_vm_access = true # STEP 3: change to true
}

resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day24-kv"
  location = local.location
}

# ---------- Key Vault (RBAC mode) ----------
resource "azurerm_key_vault" "kv" {
  name                       = "kv-day24-${random_string.suffix.result}"
  location                   = local.location
  resource_group_name        = azurerm_resource_group.rg.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true # access via RBAC roles, not old access policies
  soft_delete_retention_days = 7
  purge_protection_enabled   = false # lab only; true in production
}

# Me: allowed to create secrets
resource "azurerm_role_assignment" "me_officer" {
  scope                = azurerm_key_vault.kv.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# RBAC can take a minute to apply; wait before writing the secret
resource "time_sleep" "rbac" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.me_officer]
}

resource "azurerm_key_vault_secret" "db" {
  name         = "db-password"
  value        = "S3cret-from-KeyVault!"
  key_vault_id = azurerm_key_vault.kv.id
  depends_on   = [time_sleep.rbac]
}

# ---------- VM with a system-assigned managed identity ----------
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day24"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.80.0.0/16"]
}

resource "azurerm_subnet" "vm" {
  name                            = "snet-vm"
  resource_group_name             = azurerm_resource_group.rg.name
  virtual_network_name            = azurerm_virtual_network.vnet.name
  address_prefixes                = ["10.80.1.0/24"]
  default_outbound_access_enabled = true # VM must reach the Key Vault endpoint
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-day24"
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
  name                            = "vm-day24"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe"
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.vm.id]

  identity {
    type = "SystemAssigned" # Azure creates and manages this identity
  }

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

# ---------- Grant the VM read access (switched on in step 3) ----------
resource "azurerm_role_assignment" "vm_reader" {
  count                = local.grant_vm_access ? 1 : 0
  scope                = azurerm_key_vault.kv.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_virtual_machine.vm.identity[0].principal_id
}

# A ready-made test script, run INSIDE the VM
output "test_script" {
  value = <<-EOT
    TOKEN=$(curl -s -H Metadata:true "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net" | grep -o '"access_token":"[^"]*"' | cut -d'"' -f4)
    echo "Got token: $${TOKEN:0:20}..."
    curl -s -H "Authorization: Bearer $TOKEN" "${azurerm_key_vault.kv.vault_uri}secrets/db-password?api-version=7.4"
  EOT
}

output "vm_identity" {
  value = azurerm_linux_virtual_machine.vm.identity[0].principal_id
}
