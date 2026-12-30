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
  location        = "eastus2"
  target_url      = "https://github.com/yashiaditya/azure-course" # STEP 3: break it
  enable_function = true                                          # STEP 4: try true
}

resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day30-serverless"
  location = local.location
}

# ================= Logic App: scheduled health check =================
resource "azurerm_logic_app_workflow" "health" {
  name                = "la-day30-health"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
}

# TRIGGER: every 5 minutes
resource "azurerm_logic_app_trigger_recurrence" "every5" {
  name         = "every-5-min"
  logic_app_id = azurerm_logic_app_workflow.health.id
  frequency    = "Minute"
  interval     = 5
}

# ACTION: call the site (4xx/5xx = action fails = run fails)
resource "azurerm_logic_app_action_http" "check" {
  name         = "check-site"
  logic_app_id = azurerm_logic_app_workflow.health.id
  method       = "GET"
  uri          = local.target_url
}

# ================= Function App infrastructure (no code) =================
resource "azurerm_storage_account" "fn" {
  count                    = local.enable_function ? 1 : 0
  name                     = "stfnday30${random_string.suffix.result}"
  location                 = local.location
  resource_group_name      = azurerm_resource_group.rg.name
  account_tier             = "Standard"
  account_replication_type = "LRS"
  min_tls_version          = "TLS1_2"
}

resource "azurerm_service_plan" "fn" {
  count               = local.enable_function ? 1 : 0
  name                = "asp-day30-consumption"
  location            = local.location
  resource_group_name = azurerm_resource_group.rg.name
  os_type             = "Windows"
  sku_name            = "Y1" # Consumption: pay per execution
}

resource "azurerm_windows_function_app" "fn" {
  count                      = local.enable_function ? 1 : 0
  name                       = "func-day30-${random_string.suffix.result}"
  location                   = local.location
  resource_group_name        = azurerm_resource_group.rg.name
  service_plan_id            = azurerm_service_plan.fn[0].id
  storage_account_name       = azurerm_storage_account.fn[0].name
  storage_account_access_key = azurerm_storage_account.fn[0].primary_access_key
  https_only                 = true

  identity {
    type = "SystemAssigned"
  }

  site_config {}
}

output "logic_app_runs_url" {
  value = "https://management.azure.com${azurerm_logic_app_workflow.health.id}/runs?api-version=2016-06-01"
}

output "logic_app_trigger_url" {
  value = "https://management.azure.com${azurerm_logic_app_workflow.health.id}/triggers/every-5-min/run?api-version=2016-06-01"
}
