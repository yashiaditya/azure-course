terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

provider "azurerm" {
  features {}
  subscription_id = "d8b40062-3ff4-4644-a1ed-d7abd36f979c"
}

provider "azuread" {} # Entra ID: groups, apps, service principals

locals {
  location = "eastus2"
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day23-rbac"
  location = local.location
}

# ---------- A small VM to operate on ----------
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day23"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.70.0.0/16"]
}

resource "azurerm_subnet" "vm" {
  name                 = "snet-vm"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.70.1.0/24"]
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-day23"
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
  name                            = "vm-day23"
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

# ---------- WHAT: custom role (operate VMs, never create or delete) ----------
resource "azurerm_role_definition" "vm_operator" {
  name        = "VM Operator (day23)"
  scope       = azurerm_resource_group.rg.id
  description = "Read, start, stop and restart VMs. No create, change or delete."

  permissions {
    actions = [
      "Microsoft.Resources/subscriptions/resourceGroups/read",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/instanceView/read",
      "Microsoft.Compute/virtualMachines/start/action",
      "Microsoft.Compute/virtualMachines/restart/action",
      "Microsoft.Compute/virtualMachines/powerOff/action",
      "Microsoft.Compute/virtualMachines/deallocate/action",
    ]
  }

  assignable_scopes = [azurerm_resource_group.rg.id]
}

# ---------- WHO: a group, with a test identity inside it ----------
resource "azuread_group" "vm_operators" {
  display_name     = "grp-day23-vm-operators"
  security_enabled = true
}

# Test identity = an app (service principal) we can log in as without MFA
resource "azuread_application" "tester" {
  display_name = "app-day23-test-operator"
}

resource "azuread_service_principal" "tester" {
  client_id = azuread_application.tester.client_id
}

resource "azuread_application_password" "tester" {
  application_id = azuread_application.tester.id
}

resource "azuread_group_member" "tester" {
  group_object_id  = azuread_group.vm_operators.object_id
  member_object_id = azuread_service_principal.tester.object_id
}

# ---------- WHERE: assign the role to the GROUP, on this RG only ----------
resource "azurerm_role_assignment" "operators" {
  scope              = azurerm_resource_group.rg.id
  role_definition_id = azurerm_role_definition.vm_operator.role_definition_resource_id
  principal_id       = azuread_group.vm_operators.object_id
  principal_type     = "Group"
}

output "tester_client_id" {
  value = azuread_application.tester.client_id
}

output "tester_secret" {
  value     = azuread_application_password.tester.value
  sensitive = true
}
