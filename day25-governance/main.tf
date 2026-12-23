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
  location = "eastus2"
  lock_on  = false # STEP 3: change to true
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-day25-gov"
  location = local.location
  tags     = { owner = "yashasvi" }
}

# ---------- Look up built-in policy definitions by name ----------
data "azurerm_policy_definition_built_in" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition_built_in" "require_tag" {
  display_name = "Require a tag on resources"
}

# ---------- Policy 1: resources only in eastus2 ----------
resource "azurerm_resource_group_policy_assignment" "locations" {
  name                 = "only-eastus2"
  display_name         = "Day25: resources only in East US 2"
  resource_group_id    = azurerm_resource_group.rg.id
  policy_definition_id = data.azurerm_policy_definition_built_in.allowed_locations.id

  parameters = jsonencode({
    listOfAllowedLocations = { value = ["eastus2"] }
  })
}

# ---------- Policy 2: every resource must have an "owner" tag ----------
resource "azurerm_resource_group_policy_assignment" "owner_tag" {
  name                 = "require-owner-tag"
  display_name         = "Day25: require owner tag"
  resource_group_id    = azurerm_resource_group.rg.id
  policy_definition_id = data.azurerm_policy_definition_built_in.require_tag.id

  parameters = jsonencode({
    tagName = { value = "owner" }
  })
}

# ---------- Lock: nothing in this RG can be deleted (switched on in step 3) ----------
resource "azurerm_management_lock" "no_delete" {
  count      = local.lock_on ? 1 : 0
  name       = "lock-no-delete"
  scope      = azurerm_resource_group.rg.id
  lock_level = "CanNotDelete"
  notes      = "Day25 lab: protect against accidental deletion"
}
