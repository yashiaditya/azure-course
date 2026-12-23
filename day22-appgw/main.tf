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

# ---- Drill knobs: we change these to cause (and fix) 502s ----
locals {
  location     = "eastus2"
  backend_ip   = "10.60.2.10"
  backend_port = 80         # drill 2: change to 8080
  probe_path   = "/healthz" # drill 3: change to /wrong
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day22-appgw"
  location = local.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day22"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.60.0.0/16"]
}

# App Gateway must have its own dedicated subnet
resource "azurerm_subnet" "appgw" {
  name                 = "snet-appgw"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.60.1.0/24"]
}

resource "azurerm_subnet" "backend" {
  name                 = "snet-backend"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.60.2.0/24"]
}

# ---------- Backend: one small Linux VM with a simple web server ----------
resource "random_password" "vm" {
  length  = 20
  special = true
}

resource "azurerm_network_interface" "web" {
  name                = "nic-day22-web"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.backend.id
    private_ip_address_allocation = "Static"
    private_ip_address            = local.backend_ip
  }
}

resource "azurerm_linux_virtual_machine" "web" {
  name                            = "vm-day22-web"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = "Standard_D2als_v7"
  disk_controller_type            = "NVMe" # v7 sizes use NVMe disks
  admin_username                  = "azureuser"
  admin_password                  = random_password.vm.result
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.web.id]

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

  # cloud-init: a tiny web server on port 80 (Python is built into Ubuntu,
  # so nothing is downloaded from the internet)
  custom_data = base64encode(<<-EOF
    #cloud-config
    write_files:
      - path: /var/www/html/index.html
        content: "Hello from the day22 backend VM\n"
      - path: /var/www/html/healthz
        content: "OK\n"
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
      - systemctl daemon-reload
      - systemctl enable --now web
  EOF
  )
}

# ---------- Application Gateway ----------
resource "azurerm_public_ip" "appgw" {
  name                = "pip-day22-appgw"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_application_gateway" "agw" {
  name                = "agw-day22"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 1
  }

  gateway_ip_configuration {
    name      = "gw-ipconfig"
    subnet_id = azurerm_subnet.appgw.id
  }

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  frontend_port {
    name = "port-80"
    port = 80
  }

  http_listener {
    name                           = "listener-80"
    frontend_ip_configuration_name = "public"
    frontend_port_name             = "port-80"
    protocol                       = "Http"
  }

  backend_address_pool {
    name         = "pool-web"
    ip_addresses = [local.backend_ip]
  }

  probe {
    name                = "probe-healthz"
    protocol            = "Http"
    host                = local.backend_ip
    path                = local.probe_path
    interval            = 15
    timeout             = 10
    unhealthy_threshold = 2
    match {
      status_code = ["200-399"]
    }
  }

  backend_http_settings {
    name                  = "settings-web"
    protocol              = "Http"
    port                  = local.backend_port
    cookie_based_affinity = "Disabled"
    request_timeout       = 20
    probe_name            = "probe-healthz"
  }

  request_routing_rule {
    name                       = "rule-web"
    rule_type                  = "Basic"
    priority                   = 100
    http_listener_name         = "listener-80"
    backend_address_pool_name  = "pool-web"
    backend_http_settings_name = "settings-web"
  }
}

output "gateway_url" {
  value = "http://${azurerm_public_ip.appgw.ip_address}"
}
