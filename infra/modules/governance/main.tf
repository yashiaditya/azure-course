# RBAC and guardrails for one environment:
#  - custom "VM Operator" role (start/stop/restart only) scoped to the app RG
#  - Reader / VM Operator assignments for Entra ID groups
#  - Azure Policy: allowed locations + allowed VM sizes (deny)
#  - optional CanNotDelete locks (prod)

variable "name_prefix" { type = string }
variable "resource_group_ids" {
  description = "Map of key => resource group ID to govern."
  type        = map(string)
}
variable "app_resource_group_id" { type = string }
variable "allowed_locations" { type = list(string) }
variable "allowed_vm_sizes" { type = list(string) }
variable "reader_object_ids" {
  type    = list(string)
  default = []
}
variable "vm_operator_object_ids" {
  type    = list(string)
  default = []
}
variable "enable_locks" {
  type    = bool
  default = false
}

resource "azurerm_role_definition" "vm_operator" {
  name        = "VM Operator (${var.name_prefix})"
  scope       = var.app_resource_group_id
  description = "Read, start, restart and deallocate VMs. Cannot create, delete or resize."

  permissions {
    actions = [
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/start/action",
      "Microsoft.Compute/virtualMachines/restart/action",
      "Microsoft.Compute/virtualMachines/deallocate/action",
      "Microsoft.Compute/virtualMachines/instanceView/read",
      "Microsoft.Network/networkInterfaces/read",
      "Microsoft.Resources/subscriptions/resourceGroups/read",
    ]
    not_actions = []
  }

  assignable_scopes = [var.app_resource_group_id]
}

locals {
  reader_pairs = {
    for pair in setproduct(keys(var.resource_group_ids), var.reader_object_ids) :
    "${pair[0]}-${pair[1]}" => { rg = var.resource_group_ids[pair[0]], principal = pair[1] }
  }
}

resource "azurerm_role_assignment" "readers" {
  for_each = local.reader_pairs

  scope                = each.value.rg
  role_definition_name = "Reader"
  principal_id         = each.value.principal
}

resource "azurerm_role_assignment" "vm_operators" {
  for_each = toset(var.vm_operator_object_ids)

  scope              = var.app_resource_group_id
  role_definition_id = azurerm_role_definition.vm_operator.role_definition_resource_id
  principal_id       = each.value
}

data "azurerm_policy_definition" "allowed_locations" {
  display_name = "Allowed locations"
}

data "azurerm_policy_definition" "allowed_vm_sizes" {
  display_name = "Allowed virtual machine size SKUs"
}

resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  for_each = var.resource_group_ids

  name                 = "allowed-locations"
  resource_group_id    = each.value
  policy_definition_id = data.azurerm_policy_definition.allowed_locations.id
  display_name         = "Allowed locations (${var.name_prefix})"

  parameters = jsonencode({
    listOfAllowedLocations = { value = var.allowed_locations }
  })
}

resource "azurerm_resource_group_policy_assignment" "allowed_vm_sizes" {
  name                 = "allowed-vm-sizes"
  resource_group_id    = var.app_resource_group_id
  policy_definition_id = data.azurerm_policy_definition.allowed_vm_sizes.id
  display_name         = "Allowed VM sizes (${var.name_prefix})"

  parameters = jsonencode({
    listOfAllowedSKUs = { value = var.allowed_vm_sizes }
  })
}

resource "azurerm_management_lock" "no_delete" {
  for_each = var.enable_locks ? var.resource_group_ids : {}

  name       = "no-delete"
  scope      = each.value
  lock_level = "CanNotDelete"
  notes      = "Protected by Terraform. Remove enable_locks before destroying."
}

output "vm_operator_role_id" { value = azurerm_role_definition.vm_operator.role_definition_resource_id }
