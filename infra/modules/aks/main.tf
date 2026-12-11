# AKS cluster + Azure Container Registry.
# Built for practising upgrades and patching:
#  - control plane version (kubernetes_version) and node pool versions are separate
#  - upgrade channel + node OS channel + maintenance windows
#  - max_surge on every pool so upgrades roll node by node
#  - Entra ID + Azure RBAC for Kubernetes, Container Insights, workload identity

variable "name_prefix" { type = string }
variable "name_suffix" { type = string }
variable "project" { type = string }
variable "environment" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tenant_id" { type = string }
variable "subnet_id" { type = string }
variable "kubernetes_version" {
  description = "Control plane version, e.g. \"1.32\". null = AKS default."
  type        = string
  default     = null
}
variable "node_pool_version" {
  description = "Node pool version. Upgrade control plane first, then this."
  type        = string
  default     = null
}
variable "upgrade_channel" {
  description = "none | patch | stable | rapid | node-image"
  type        = string
  default     = "none"
}
variable "node_vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}
variable "zones" {
  type    = list(string)
  default = null
}
variable "log_analytics_workspace_id" { type = string }
variable "admin_object_ids" {
  type    = list(string)
  default = []
}
variable "deployer_object_id" {
  description = "Pipeline identity that runs kubectl."
  type        = string
}
variable "tags" { type = map(string) }

resource "azurerm_container_registry" "this" {
  name                = "acr${var.project}${var.environment}${var.name_suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}

resource "azurerm_kubernetes_cluster" "this" {
  name                      = "aks-${var.name_prefix}"
  location                  = var.location
  resource_group_name       = var.resource_group_name
  dns_prefix                = "aks-${var.name_prefix}"
  kubernetes_version        = var.kubernetes_version
  automatic_upgrade_channel = var.upgrade_channel == "none" ? null : var.upgrade_channel
  node_os_upgrade_channel   = "NodeImage"
  sku_tier                  = "Free"
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  tags                      = var.tags

  default_node_pool {
    name                         = "system"
    vm_size                      = var.node_vm_size
    orchestrator_version         = var.node_pool_version
    vnet_subnet_id               = var.subnet_id
    zones                        = var.zones
    auto_scaling_enabled         = true
    min_count                    = 1
    max_count                    = 3
    only_critical_addons_enabled = false
    temporary_name_for_rotation  = "systemtmp"

    upgrade_settings {
      max_surge = "33%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = var.tenant_id
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "azure"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    load_balancer_sku   = "standard"
  }

  oms_agent {
    log_analytics_workspace_id      = var.log_analytics_workspace_id
    msi_auth_for_monitoring_enabled = true
  }

  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    duration    = 4
    day_of_week = "Sunday"
    start_time  = "02:00"
    utc_offset  = "-05:00"
  }

  maintenance_window_node_os {
    frequency   = "Weekly"
    interval    = 1
    duration    = 4
    day_of_week = "Saturday"
    start_time  = "02:00"
    utc_offset  = "-05:00"
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  name                  = "user"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  vm_size               = var.node_vm_size
  orchestrator_version  = var.node_pool_version
  mode                  = "User"
  vnet_subnet_id        = var.subnet_id
  zones                 = var.zones
  auto_scaling_enabled  = true
  min_count             = 1
  max_count             = 3
  tags                  = var.tags

  upgrade_settings {
    max_surge = "33%"
  }
}

# Nodes pull images from ACR with the kubelet managed identity (no secrets).
resource "azurerm_role_assignment" "acr_pull" {
  scope                            = azurerm_container_registry.this.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "cluster_admins" {
  for_each = toset(concat(var.admin_object_ids, [var.deployer_object_id]))

  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  name                           = "diag-to-law"
  target_resource_id             = azurerm_kubernetes_cluster.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated" # resource-specific tables (AGW*, AZKV*, AKS*, LogicApp*)

  enabled_log {
    category = "kube-audit-admin"
  }
  enabled_log {
    category = "cluster-autoscaler"
  }
}

output "cluster_name" { value = azurerm_kubernetes_cluster.this.name }
output "cluster_id" { value = azurerm_kubernetes_cluster.this.id }
output "acr_name" { value = azurerm_container_registry.this.name }
output "acr_login_server" { value = azurerm_container_registry.this.login_server }
