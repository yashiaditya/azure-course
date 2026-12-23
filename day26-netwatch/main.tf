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
  # STEP 5 drill: 0 = no extra rule; 200 or 90 = add "deny web -> ops SSH" at that priority
  extra_deny_priority = 120

  vms = {
    web = { subnet = "10.90.1.0/24", ip = "10.90.1.10" }
    ops = { subnet = "10.90.2.0/24", ip = "10.90.2.10" }
  }
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day26-netwatch"
  location = local.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day26"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.90.0.0/16"]
}

resource "azurerm_subnet" "this" {
  for_each                        = local.vms
  name                            = "snet-${each.key}"
  resource_group_name             = azurerm_resource_group.rg.name
  virtual_network_name            = azurerm_virtual_network.vnet.name
  address_prefixes                = [each.value.subnet]
  default_outbound_access_enabled = true # the Network Watcher agent needs to download
}

# ---------- NSG on the ops subnet (same rules as your landing zone) ----------
resource "azurerm_network_security_group" "ops" {
  name                = "nsg-day26-ops"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-ssh-from-vnet"
    priority                   = 150
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "deny-internet-inbound"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "ops" {
  subnet_id                 = azurerm_subnet.this["ops"].id
  network_security_group_id = azurerm_network_security_group.ops.id
}

# STEP 5 drill rule (only exists when extra_deny_priority > 0)
resource "azurerm_network_security_rule" "deny_web_ssh" {
  count                       = local.extra_deny_priority > 0 ? 1 : 0
  name                        = "deny-ssh-from-web"
  priority                    = local.extra_deny_priority > 0 ? local.extra_deny_priority : 100
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "22"
  source_address_prefix       = local.vms.web.subnet
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.rg.name
  network_security_group_name = azurerm_network_security_group.ops.name
}

# ---------- Two small VMs ----------
resource "random_password" "vm" {
  length  = 20
  special = true
}

resource "azurerm_network_interface" "this" {
  for_each            = local.vms
  name                = "nic-day26-${each.key}"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.this[each.key].id
    private_ip_address_allocation = "Static"
    private_ip_address            = each.value.ip
  }
}

resource "azurerm_linux_virtual_machine" "this" {
  for_each                        = local.vms
  name                            = "vm-day26-${each.key}"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe"
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.this[each.key].id]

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

# Agent needed by "Connection troubleshoot" (runs the test FROM the web VM)
resource "azurerm_virtual_machine_extension" "nw_agent" {
  name                       = "NetworkWatcherAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.this["web"].id
  publisher                  = "Microsoft.Azure.NetworkWatcher"
  type                       = "NetworkWatcherAgentLinux"
  type_handler_version       = "1.4"
  auto_upgrade_minor_version = true
}
