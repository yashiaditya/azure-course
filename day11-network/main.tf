terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
  }
}

provider "azurerm" {
  features {}
  subscription_id = "d8b40062-3ff4-4644-a1ed-d7abd36f979c"
}

locals {
  vnet_range = "10.50.0.0/16"
  subnets = {
    web = cidrsubnet(local.vnet_range, 8, 1) # 10.50.1.0/24
    ops = cidrsubnet(local.vnet_range, 8, 2) # 10.50.2.0/24
  }
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day11-network"
  location = "canadacentral"
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-day11"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = [local.vnet_range]
}

resource "azurerm_subnet" "this" {
  for_each             = local.subnets
  name                 = "snet-${each.key}"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [each.value]
}

resource "azurerm_network_security_group" "web" {
  name                = "nsg-day11-web"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-https"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "web" {
  subnet_id                 = azurerm_subnet.this["web"].id
  network_security_group_id = azurerm_network_security_group.web.id
}

output "subnets" {
  value = { for k, s in azurerm_subnet.this : k => s.address_prefixes[0] }
}
