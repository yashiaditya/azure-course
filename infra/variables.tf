variable "project" {
  description = "Short project name used in resource names (lowercase letters and digits)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.project))
    error_message = "project must be 2-10 lowercase letters or digits."
  }
}

variable "environment" {
  description = "Environment name."
  type        = string

  validation {
    condition     = contains(["dev", "qa", "uat", "prod"], var.environment)
    error_message = "environment must be one of dev, qa, uat, prod."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "canadacentral"
}

variable "address_space" {
  description = "VNet address space for this environment (non-overlapping across environments)."
  type        = string
}

variable "app_service_sku" {
  description = "App Service plan SKU, e.g. B1, P0v3, P1v3."
  type        = string
}

variable "enable_app_platform" {
  description = "Deploy the App Service plan, web app and Function App (needs App Service quota)."
  type        = bool
  default     = true
}

variable "enable_app_gateway" {
  description = "Deploy Application Gateway WAF_v2 in front of the web app."
  type        = bool
  default     = false
}

variable "app_gateway_waf_mode" {
  description = "Detection or Prevention."
  type        = string
  default     = "Detection"
}

variable "app_gateway_capacity" {
  description = "Autoscale min/max instances."
  type        = object({ min = number, max = number })
  default     = { min = 1, max = 2 }
}

variable "availability_zones" {
  description = "Zones for zone-redundant resources (null = no zones)."
  type        = list(string)
  default     = null
}

variable "enable_ops_vm" {
  description = "Deploy the private Linux ops VM (with backup and monitoring)."
  type        = bool
  default     = false
}

variable "vm_size" {
  type    = string
  default = "Standard_B2s"
}

variable "storage_replication_type" {
  type    = string
  default = "LRS"
}

variable "backup_storage_mode" {
  description = "Recovery Services Vault redundancy: LocallyRedundant or GeoRedundant."
  type        = string
  default     = "LocallyRedundant"
}

variable "backup_daily_retention" {
  type    = number
  default = 7
}

variable "backup_weekly_retention" {
  type    = number
  default = 4
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "key_vault_purge_protection" {
  type    = bool
  default = false
}

variable "alert_email" {
  description = "Where Azure Monitor alerts are sent."
  type        = string
}

variable "admin_object_ids" {
  description = "Entra ID users/groups that get Key Vault Secrets Officer and VM admin login."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Extra tags applied to every resource."
  type        = map(string)
  default     = {}
}

# ---------------- Feature switches for the labs ----------------

variable "enable_staging_slot" {
  description = "Staging slot for zero-downtime swaps (App Service SKU must be S1/P*)."
  type        = bool
  default     = false
}

variable "enable_ha_vms" {
  description = "Load Balancer + Linux and Windows VMs across zones."
  type        = bool
  default     = false
}

variable "ha_linux_vm_count" {
  type    = number
  default = 2
}

variable "ha_windows_vm_count" {
  type    = number
  default = 1
}

variable "enable_aks" {
  type    = bool
  default = false
}

variable "aks_kubernetes_version" {
  description = "Control plane version, e.g. \"1.32\". null = AKS default."
  type        = string
  default     = null
}

variable "aks_node_pool_version" {
  description = "Node pool version. Upgrade the control plane first, then this."
  type        = string
  default     = null
}

variable "aks_upgrade_channel" {
  description = "none (manual upgrades) | patch | stable | rapid | node-image"
  type        = string
  default     = "none"
}

variable "aks_node_vm_size" {
  type    = string
  default = "Standard_D2s_v5"
}

variable "enable_logic_app" {
  type    = bool
  default = false
}

variable "enable_site_recovery" {
  description = "Replicate the ops VM to dr_location with Azure Site Recovery (needs enable_ops_vm)."
  type        = bool
  default     = false
}

variable "dr_location" {
  type    = string
  default = "canadaeast"
}

variable "dr_address_space" {
  type    = string
  default = "10.110.0.0/16"
}

variable "enable_ai" {
  description = "Azure AI Foundry resource with a model deployment."
  type        = bool
  default     = false
}

variable "ai_location" {
  description = "Region for the AI resource (must offer the model you pick)."
  type        = string
  default     = "eastus2"
}

variable "ai_model_name" {
  description = "Check what's available: az cognitiveservices model list -l <region>"
  type        = string
  default     = "gpt-4.1-mini"
}

variable "ai_model_version" {
  type    = string
  default = "2025-04-14"
}

variable "allowed_vm_sizes" {
  description = "Azure Policy: VM sizes allowed in the app resource group."
  type        = list(string)
  default     = ["Standard_B2s", "Standard_B2ms", "Standard_D2s_v5", "Standard_D4s_v5"]
}

variable "reader_object_ids" {
  description = "Entra ID groups/users that get Reader on this environment."
  type        = list(string)
  default     = []
}

variable "vm_operator_object_ids" {
  description = "Entra ID groups/users that get the custom VM Operator role."
  type        = list(string)
  default     = []
}

variable "enable_resource_locks" {
  description = "CanNotDelete locks on the environment's resource groups."
  type        = bool
  default     = false
}
