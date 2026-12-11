# High-availability web tier: public Standard Load Balancer in front of
# Linux (nginx) and Windows (IIS) VMs spread across availability zones.
# Scale with linux_count / windows_count. Windows admin password lives in Key Vault.

variable "name_prefix" { type = string }
variable "environment" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "subnet_id" { type = string }
variable "linux_count" { type = number }
variable "windows_count" { type = number }
variable "vm_size" { type = string }
variable "zones" {
  type    = list(string)
  default = ["1", "2", "3"]
}
variable "key_vault_id" { type = string }
variable "linux_dcr_id" { type = string }
variable "windows_dcr_id" { type = string }
variable "tags" { type = map(string) }

locals {
  linux_vms   = { for i in range(var.linux_count) : "lnx${i + 1}" => var.zones[i % length(var.zones)] }
  windows_vms = { for i in range(var.windows_count) : "win${i + 1}" => var.zones[i % length(var.zones)] }
  all_vms     = merge(local.linux_vms, local.windows_vms)
}

# ---------- Load Balancer ----------
resource "azurerm_public_ip" "lb" {
  name                = "pip-lb-${var.name_prefix}-web"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zones
  tags                = var.tags
}

resource "azurerm_lb" "this" {
  name                = "lb-${var.name_prefix}-web"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Standard"
  tags                = var.tags

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.lb.id
  }
}

resource "azurerm_lb_backend_address_pool" "web" {
  name            = "web-pool"
  loadbalancer_id = azurerm_lb.this.id
}

resource "azurerm_lb_probe" "http" {
  name                = "http-probe"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = "Http"
  port                = 80
  request_path        = "/"
  interval_in_seconds = 5
  number_of_probes    = 2
}

resource "azurerm_lb_rule" "http" {
  name                           = "http"
  loadbalancer_id                = azurerm_lb.this.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "public"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.web.id]
  probe_id                       = azurerm_lb_probe.http.id
  disable_outbound_snat          = true
}

# Explicit outbound rule so VMs can reach the internet for packages and updates.
resource "azurerm_lb_outbound_rule" "this" {
  name                    = "outbound"
  loadbalancer_id         = azurerm_lb.this.id
  protocol                = "All"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id

  frontend_ip_configuration {
    name = "public"
  }
}

# ---------- NICs (shared by Linux and Windows) ----------
resource "azurerm_network_interface" "this" {
  for_each = local.all_vms

  name                = "nic-vm-${var.name_prefix}-${each.key}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_network_interface_backend_address_pool_association" "this" {
  for_each = local.all_vms

  network_interface_id    = azurerm_network_interface.this[each.key].id
  ip_configuration_name   = "internal"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id
}

# ---------- Linux VMs (nginx via cloud-init) ----------
resource "azurerm_linux_virtual_machine" "this" {
  for_each = local.linux_vms

  name                            = "vm-${var.name_prefix}-${each.key}"
  location                        = var.location
  resource_group_name             = var.resource_group_name
  zone                            = each.value
  size                            = var.vm_size
  admin_username                  = "azureadmin"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.this[each.key].id]
  patch_mode                      = "AutomaticByPlatform"
  patch_assessment_mode           = "AutomaticByPlatform"
  tags                            = merge(var.tags, { role = "web", os = "linux" })

  custom_data = base64encode(<<-EOT
    #cloud-config
    package_update: true
    packages: [nginx]
    runcmd:
      - echo "<h1>$(hostname) - zone ${each.value} - ${var.environment}</h1>" > /var/www/html/index.html
      - systemctl enable --now nginx
  EOT
  )

  identity {
    type = "SystemAssigned"
  }

  admin_ssh_key {
    username   = "azureadmin"
    public_key = tls_private_key.linux.public_key_openssh
  }

  os_disk {
    name                 = "osdisk-${var.name_prefix}-${each.key}"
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

resource "tls_private_key" "linux" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# ---------- Windows VMs (IIS via Custom Script Extension) ----------
resource "random_password" "windows" {
  length           = 24
  special          = true
  override_special = "!@#%*-_"
}

resource "azurerm_key_vault_secret" "windows_admin" {
  count = var.windows_count > 0 ? 1 : 0

  name         = "windows-admin-password"
  value        = random_password.windows.result
  key_vault_id = var.key_vault_id
  content_type = "username: azureadmin"
}

resource "azurerm_windows_virtual_machine" "this" {
  for_each = local.windows_vms

  name                  = "vm-${var.name_prefix}-${each.key}"
  computer_name         = substr("${var.environment}${each.key}", 0, 15)
  location              = var.location
  resource_group_name   = var.resource_group_name
  zone                  = each.value
  size                  = var.vm_size
  admin_username        = "azureadmin"
  admin_password        = random_password.windows.result
  network_interface_ids = [azurerm_network_interface.this[each.key].id]
  patch_mode            = "AutomaticByPlatform"
  patch_assessment_mode = "AutomaticByPlatform"
  tags                  = merge(var.tags, { role = "web", os = "windows" })

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = "osdisk-${var.name_prefix}-${each.key}"
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-azure-edition"
    version   = "latest"
  }

  boot_diagnostics {}
}

resource "azurerm_virtual_machine_extension" "iis" {
  for_each = local.windows_vms

  name                 = "install-iis"
  virtual_machine_id   = azurerm_windows_virtual_machine.this[each.key].id
  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"

  settings = jsonencode({
    commandToExecute = "powershell -ExecutionPolicy Unrestricted -Command \"Install-WindowsFeature -Name Web-Server -IncludeManagementTools; Set-Content -Path C:\\inetpub\\wwwroot\\iisstart.htm -Value ('<h1>' + $env:COMPUTERNAME + ' - zone ${each.value} - IIS</h1>')\""
  })
}

# ---------- Monitoring agents ----------
resource "azurerm_virtual_machine_extension" "ama_linux" {
  for_each = local.linux_vms

  name                       = "AzureMonitorLinuxAgent"
  virtual_machine_id         = azurerm_linux_virtual_machine.this[each.key].id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorLinuxAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_virtual_machine_extension" "ama_windows" {
  for_each = local.windows_vms

  name                       = "AzureMonitorWindowsAgent"
  virtual_machine_id         = azurerm_windows_virtual_machine.this[each.key].id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorWindowsAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
}

resource "azurerm_monitor_data_collection_rule_association" "linux" {
  for_each = local.linux_vms

  name                    = "dcra-${each.key}"
  target_resource_id      = azurerm_linux_virtual_machine.this[each.key].id
  data_collection_rule_id = var.linux_dcr_id
  depends_on              = [azurerm_virtual_machine_extension.ama_linux]
}

resource "azurerm_monitor_data_collection_rule_association" "windows" {
  for_each = local.windows_vms

  name                    = "dcra-${each.key}"
  target_resource_id      = azurerm_windows_virtual_machine.this[each.key].id
  data_collection_rule_id = var.windows_dcr_id
  depends_on              = [azurerm_virtual_machine_extension.ama_windows]
}

output "lb_public_ip" { value = azurerm_public_ip.lb.ip_address }
output "lb_id" { value = azurerm_lb.this.id }
output "vm_ids" {
  value = merge(
    { for k, v in azurerm_linux_virtual_machine.this : k => v.id },
    { for k, v in azurerm_windows_virtual_machine.this : k => v.id },
  )
}
