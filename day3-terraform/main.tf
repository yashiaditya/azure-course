terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "day3" {
  name     = "rg-day3-terraform"
  location = "eastus2"
  tags     = { course = "azurelab" }
}

resource "azurerm_storage_account" "day3" {
  name                     = "stday3${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.day3.name
  location                 = azurerm_resource_group.day3.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  min_tls_version          = "TLS1_2"
  tags                     = { course = "azurelab", environment = "dev"  }
}

output "storage_account_name" {
  value = azurerm_storage_account.day3.name
}