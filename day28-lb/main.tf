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
  # VM name => availability zone. STEP 5: add  vm3 = "4"
  vms = {
    vm1 = "1"
  vm2 = "2" }
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day28-lb"
  location = local.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day28"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.95.0.0/16"]
}

resource "azurerm_subnet" "web" {
  name                 = "snet-web"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.95.1.0/24"]
}

# Standard LB is secure by default: allow HTTP explicitly
resource "azurerm_network_security_group" "web" {
  name                = "nsg-day28-web"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-http"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "web" {
  subnet_id                 = azurerm_subnet.web.id
  network_security_group_id = azurerm_network_security_group.web.id
}

# ---------- Load Balancer ----------
resource "azurerm_public_ip" "lb" {
  name                = "pip-day28-lb"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "4"] # zone-redundant frontend
}

resource "azurerm_lb" "web" {
  name                = "lb-day28"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.lb.id
  }
}

resource "azurerm_lb_backend_address_pool" "web" {
  name            = "pool-web"
  loadbalancer_id = azurerm_lb.web.id
}

resource "azurerm_lb_probe" "http" {
  name                = "probe-healthz"
  loadbalancer_id     = azurerm_lb.web.id
  protocol            = "Http"
  port                = 80
  request_path        = "/healthz"
  interval_in_seconds = 5
  number_of_probes    = 2 # 2 failures = out of rotation
}

resource "azurerm_lb_rule" "http" {
  name                           = "rule-http"
  loadbalancer_id                = azurerm_lb.web.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "public"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.web.id]
  probe_id                       = azurerm_lb_probe.http.id
  disable_outbound_snat          = true
}

# ---------- VMs, one per zone ----------
resource "random_password" "vm" {
  length  = 20
  special = true
}

resource "azurerm_network_interface" "vm" {
  for_each            = local.vms
  name                = "nic-day28-${each.key}"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.web.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_network_interface_backend_address_pool_association" "vm" {
  for_each                = local.vms
  network_interface_id    = azurerm_network_interface.vm[each.key].id
  ip_configuration_name   = "ipconfig"
  backend_address_pool_id = azurerm_lb_backend_address_pool.web.id
}

resource "azurerm_linux_virtual_machine" "vm" {
  for_each                        = local.vms
  name                            = "vm-day28-${each.key}"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  zone                            = each.value
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe"
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.vm[each.key].id]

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

  # Web server that says WHICH VM answered
  custom_data = base64encode(<<-EOF
    #cloud-config
    write_files:
      - path: /etc/systemd/system/web.service
        content: |
          [Unit]
          Description=Simple web server
          After=network.target
          [Service]
          ExecStart=/usr/bin/python3 -m http.server 80 --directory /var/www/html
          Restart=always
          [Install]
          WantedBy=multi-user.target
    runcmd:
      - mkdir -p /var/www/html
      - echo "Hello from $(hostname) in zone ${each.value}" > /var/www/html/index.html
      - echo OK > /var/www/html/healthz
      - systemctl daemon-reload
      - systemctl enable --now web
  EOF
  )
}

output "lb_url" {
  value = "http://${azurerm_public_ip.lb.ip_address}"
}
