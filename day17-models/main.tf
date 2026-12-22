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
  rai_policy_name        = azurerm_cognitive_account_rai_policy.strict.name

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
# ---------- Responsible AI: strict content filter ----------
locals {
  harm_categories = ["Hate", "Sexual", "Violence", "SelfHarm"]
  filter_sources  = ["Prompt", "Completion"]
}

resource "azurerm_cognitive_account_rai_policy" "strict" {
  name                 = "strict-filter"
  cognitive_account_id = azurerm_cognitive_account.foundry.id
  base_policy_name     = "Microsoft.DefaultV2"

  # 4 categories x 2 directions = 8 filters, all at the strictest level
  dynamic "content_filter" {
    for_each = setproduct(local.harm_categories, local.filter_sources)
    content {
      name               = content_filter.value[0]
      source             = content_filter.value[1]
      filter_enabled     = true
      block_enabled      = true
      severity_threshold = "Low"
    }
  }

  # Prompt shield: block jailbreak attempts
  content_filter {
    name               = "Jailbreak"
    source             = "Prompt"
    filter_enabled     = true
    block_enabled      = true
    severity_threshold = "High"
  }
}
# ---------- Second model for evaluation ----------
resource "azurerm_cognitive_deployment" "k25" {
  name                   = "kimi-k25"
  cognitive_account_id   = azurerm_cognitive_account.foundry.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "MoonshotAI"
    name    = "Kimi-K2.5"
    version = "1"
  }

  sku {
    name     = "GlobalStandard"
    capacity = 5
  }

  # Azure allows one deployment change at a time per resource
  depends_on = [azurerm_cognitive_deployment.model]
}
