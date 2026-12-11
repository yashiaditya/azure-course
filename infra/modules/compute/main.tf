# Private Linux ops VM (no public IP):
#  - Entra ID SSH login (az ssh vm) instead of shared keys
#  - Platform-managed patching
#  - Azure Monitor Agent, associated with the shared Linux Data Collection Rule

variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "subnet_id" { type = string }
variable "vm_size" { type = string }
variable "data_collection_rule_id" { type = string }
variable "admin_login_object_ids" {
  description = "Users/groups allowed to SSH in with Entra ID as admins."
  type        = list(string)
  default     = []
}
variable "tags" { type = map(string) }

# Azure requires an SSH key at creation. Day-to-day access is through Entra ID,
# so this key is only a break-glass credential kept in (encrypted) remote state.
resource "tls_private_key" "breakglass" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "azurerm_network_interface" "this" {
  name                = "nic-vm-${var.name_prefix}-ops"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "this" {
  name                            = "vm-${var.name_prefix}-ops"
  location                        = var.location
  resource_group_name             = var.resource_group_name
  size                            = var.vm_size
  admin_username                  = "azureadmin"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.this.id]
  patch_mode                      = "AutomaticByPlatform"
  patch_assessment_mode           = "AutomaticByPlatform"
  provision_vm_agent              = true
  tags                            = var.tags

  identity {
    type = "SystemAssigned"
  }

  admin_ssh_key {
    username   = "azureadmin"
    public_key = tls_private_key.breakglass.public_key_openssh
  }

  os_disk {
    name                 = "osdisk-${var.name_prefix}-ops"
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  boot_diagnostics {}
}

resource "azurerm_virtual_machine_extension" "aad_ssh" {
  name                       = "AADSSHLoginForLinux"
  virtual_machine_id         = azurerm_linux_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.ActiveDirectory"
  type                       = "AADSSHLoginForLinux"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
}

resource "azurerm_virtual_machine_extension" "ama" {
  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_monitor_data_collection_rule_association" "this" {
  name                    = "dcra-${var.name_prefix}-ops"
  target_resource_id      = azurerm_linux_virtual_machine.this.id
  data_collection_rule_id = var.data_collection_rule_id
  depends_on              = [azurerm_virtual_machine_extension.ama]
}

resource "azurerm_role_assignment" "vm_admin_login" {
  for_each = toset(var.admin_login_object_ids)

  scope                = azurerm_linux_virtual_machine.this.id
  role_definition_name = "Virtual Machine Administrator Login"
  principal_id         = each.value
}

output "vm_id" { value = azurerm_linux_virtual_machine.this.id }
output "vm_name" { value = azurerm_linux_virtual_machine.this.name }
output "private_ip" { value = azurerm_network_interface.this.private_ip_address }
output "nic_id" { value = azurerm_network_interface.this.id }
output "os_disk_name" { value = "osdisk-${var.name_prefix}-ops" }
