# Who am I? (reads your az login so Terraform knows your user ID)
data "azurerm_client_config" "current" {}

# Random letters: Foundry names must be unique worldwide
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# Names and tags worked out once, reused below
locals {
  foundry_name = "foundry-yashi-tf-${random_string.suffix.result}"
  tags         = merge(var.tags, { environment = var.environment })
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day4-foundry"
  location = var.location
  tags     = local.tags
}

# The Foundry resource (same as: az cognitiveservices account create)
resource "azurerm_cognitive_account" "foundry" {
  name                  = local.foundry_name
  location              = azurerm_resource_group.rg.location
  resource_group_name   = azurerm_resource_group.rg.name
  kind                  = "AIServices"
  sku_name              = "S0"
  custom_subdomain_name = local.foundry_name
  local_auth_enabled    = false # API keys OFF: Entra ID only
  tags                  = local.tags

  identity {
    type = "SystemAssigned" # the resource gets its own managed identity
  }
}

# The model deployment (same as: az cognitiveservices account deployment create)
resource "azurerm_cognitive_deployment" "model" {
  name                   = var.deployment_name
  cognitive_account_id   = azurerm_cognitive_account.foundry.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = var.model_format
    name    = var.model_name
    version = var.model_version
  }

  sku {
    name     = "GlobalStandard"
    capacity = var.capacity
  }
}

# RBAC in code: let ME call the model
resource "azurerm_role_assignment" "me" {
  scope                = azurerm_cognitive_account.foundry.id
  role_definition_name = "Cognitive Services User"
  principal_id         = data.azurerm_client_config.current.object_id
}
