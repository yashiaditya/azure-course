terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

provider "azurerm" {
  features {}
  subscription_id = "d8b40062-3ff4-4644-a1ed-d7abd36f979c"
}

locals {
  location = "eastus2"
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day29-patch"
  location = local.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day29"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.96.0.0/16"]
}

resource "azurerm_subnet" "vm" {
  name                            = "snet-vm"
  resource_group_name             = azurerm_resource_group.rg.name
  virtual_network_name            = azurerm_virtual_network.vnet.name
  address_prefixes                = ["10.96.1.0/24"]
  default_outbound_access_enabled = true # the VM must download patches
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-day29"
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
  name                            = "vm-day29"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe"
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.vm.id]

  # ---- Update Manager settings ----
  patch_mode                                             = "AutomaticByPlatform" # Azure manages patching
  patch_assessment_mode                                  = "AutomaticByPlatform" # assess every 24h
  bypass_platform_safety_checks_on_user_schedule_enabled = true                  # use OUR schedule below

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

# ---------- Weekly patch window: Sundays 02:00 Eastern, 2 hours ----------
resource "azurerm_maintenance_configuration" "weekly" {
  name                     = "mc-day29-weekly"
  location                 = local.location
  resource_group_name      = azurerm_resource_group.rg.name
  scope                    = "InGuestPatch"
  in_guest_user_patch_mode = "User"

  window {
    start_date_time = "2027-01-03 02:00"
    duration        = "02:00"
    time_zone       = "Eastern Standard Time"
    recur_every     = "1Week Sunday"
  }

  install_patches {
    reboot = "IfRequired"
    linux {
      classifications_to_include = ["Critical", "Security"]
    }
  }
}

resource "azurerm_maintenance_assignment_virtual_machine" "vm" {
  location                     = local.location
  maintenance_configuration_id = azurerm_maintenance_configuration.weekly.id
  virtual_machine_id           = azurerm_linux_virtual_machine.vm.id
}
