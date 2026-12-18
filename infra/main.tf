# Landing-zone style layout: each environment gets its own isolated VNet and
# three resource groups (network / app / shared ops), all driven by env/<env>.tfvars.

data "azurerm_client_config" "current" {}

locals {
  name_prefix = "${var.project}-${var.environment}"

  tags = merge({
    project     = var.project
    environment = var.environment
    managed_by  = "terraform"
    repo        = "azure-terraform-pipeline"
  }, var.tags)

  # Carve /24 subnets out of the environment's address space.
  subnets = {
    appgw = {
      address_prefix    = cidrsubnet(var.address_space, 8, 1)
      service_endpoints = ["Microsoft.Web"]
      nsg_rules = [
        { name = "allow-gateway-manager", priority = 100, direction = "Inbound", access = "Allow", protocol = "Tcp", source_address_prefix = "GatewayManager", destination_port_range = "65200-65535" },
        { name = "allow-http-https", priority = 110, direction = "Inbound", access = "Allow", protocol = "Tcp", source_address_prefix = "Internet", destination_port_range = "80-443" },
        { name = "allow-azure-lb", priority = 120, direction = "Inbound", access = "Allow", protocol = "*", source_address_prefix = "AzureLoadBalancer", destination_port_range = "*" },
      ]
    }
    app-integration = {
      address_prefix = cidrsubnet(var.address_space, 8, 2)
      delegation     = "Microsoft.Web/serverFarms"
    }
    ops = {
      address_prefix = cidrsubnet(var.address_space, 8, 3)
      nsg_rules = [
        { name = "allow-ssh-from-vnet", priority = 100, direction = "Inbound", access = "Allow", protocol = "Tcp", source_address_prefix = "VirtualNetwork", destination_port_range = "22" },
        { name = "deny-internet-inbound", priority = 4000, direction = "Inbound", access = "Deny", protocol = "*", source_address_prefix = "Internet", destination_port_range = "*" },
      ]
    }
    web = {
      address_prefix = cidrsubnet(var.address_space, 8, 4)
      nsg_rules = [
        { name = "allow-http-from-internet", priority = 100, direction = "Inbound", access = "Allow", protocol = "Tcp", source_address_prefix = "Internet", destination_port_range = "80" },
        { name = "allow-azure-lb", priority = 110, direction = "Inbound", access = "Allow", protocol = "*", source_address_prefix = "AzureLoadBalancer", destination_port_range = "*" },
      ]
    }
    aks = {
      address_prefix = cidrsubnet(var.address_space, 6, 2) # /22 for nodes
      nsg_rules = [
        { name = "allow-http-to-services", priority = 100, direction = "Inbound", access = "Allow", protocol = "Tcp", source_address_prefix = "Internet", destination_port_range = "80" },
      ]
    }
  }

  # Optional identities (staging slot) only exist when their feature is on.
  # Web app + Function App can be switched off (e.g. a subscription with no App Service quota).
  app_enabled   = var.enable_app_platform
  appgw_enabled = var.enable_app_gateway && var.enable_app_platform
  slot_identity = local.app_enabled && var.enable_staging_slot ? { staging_slot = module.app_platform[0].staging_slot_principal_id } : {}
  app_identities = local.app_enabled ? tomap({
    web_app      = module.app_platform[0].web_app_principal_id
    function_app = module.app_platform[0].function_app_principal_id
  }) : tomap({})
  web_hostname = local.app_enabled ? module.app_platform[0].web_app_default_hostname : null
  health_url   = local.appgw_enabled ? "http://${module.app_gateway[0].public_ip}/healthz" : (local.app_enabled ? "https://${local.web_hostname}/healthz" : null)
}

# Globally unique names (storage, key vault, apps) need a short random suffix.
resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

# ---------- Resource groups ----------
resource "azurerm_resource_group" "network" {
  name     = "rg-${local.name_prefix}-network"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "app" {
  name     = "rg-${local.name_prefix}-app"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "shared" {
  name     = "rg-${local.name_prefix}-shared"
  location = var.location
  tags     = local.tags
}

# ---------- Monitoring ----------
module "monitoring" {
  source = "./modules/monitoring"

  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.shared.name
  retention_in_days   = var.log_retention_days
  alert_email         = var.alert_email
  tags                = local.tags
}

# ---------- Network ----------
module "network" {
  source = "./modules/network"

  name_prefix                = local.name_prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.network.name
  address_space              = [var.address_space]
  subnets                    = local.subnets
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags
}

# ---------- Storage ----------
module "storage" {
  source = "./modules/storage"

  name                = "st${var.project}${var.environment}${random_string.suffix.result}"
  location            = var.location
  resource_group_name = azurerm_resource_group.app.name
  replication_type    = var.storage_replication_type
  containers          = ["data", "reports", "archive"]
  tables              = ["orders", "auditlog"]
  file_shares         = { "shared" = 100 }
  tags                = local.tags
}

# ---------- Key Vault ----------
module "keyvault" {
  source = "./modules/keyvault"

  name                       = "kv-${local.name_prefix}-${random_string.suffix.result}"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.shared.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  purge_protection_enabled   = var.key_vault_purge_protection
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  admin_object_ids           = var.admin_object_ids
  tags                       = local.tags

  secret_reader_principal_ids = merge(local.app_identities, local.slot_identity)
}

# ---------- App Service + Functions ----------
module "app_platform" {
  source = "./modules/app_platform"
  count  = local.app_enabled ? 1 : 0

  name_prefix                    = local.name_prefix
  name_suffix                    = random_string.suffix.result
  location                       = var.location
  resource_group_name            = azurerm_resource_group.app.name
  sku_name                       = var.app_service_sku
  integration_subnet_id          = module.network.subnet_ids["app-integration"]
  restrict_to_subnet             = local.appgw_enabled
  allowed_subnet_id              = module.network.subnet_ids["appgw"]
  app_insights_connection_string = module.monitoring.app_insights_connection_string
  key_vault_uri                  = "https://kv-${local.name_prefix}-${random_string.suffix.result}.vault.azure.net/"
  storage_account_name           = module.storage.name
  storage_account_access_key     = module.storage.primary_access_key
  log_analytics_workspace_id     = module.monitoring.log_analytics_workspace_id
  enable_staging_slot            = var.enable_staging_slot
  tags                           = local.tags

  extra_app_settings = var.enable_ai ? {
    AZURE_OPENAI_ENDPOINT   = "https://ais-${local.name_prefix}-${random_string.suffix.result}.cognitiveservices.azure.com/"
    AZURE_OPENAI_DEPLOYMENT = var.ai_model_name
  } : {}
}

# ---------- Application Gateway (WAF) ----------
module "app_gateway" {
  source = "./modules/app_gateway"
  count  = local.appgw_enabled ? 1 : 0

  name_prefix                = local.name_prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.network.name
  subnet_id                  = module.network.subnet_ids["appgw"]
  backend_fqdn               = local.web_hostname
  waf_mode                   = var.app_gateway_waf_mode
  min_capacity               = var.app_gateway_capacity.min
  max_capacity               = var.app_gateway_capacity.max
  zones                      = var.availability_zones
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags
}

# ---------- Backup / DR ----------
module "backup" {
  source = "./modules/backup"

  name_prefix                = local.name_prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.shared.name
  storage_mode_type          = var.backup_storage_mode
  daily_retention_count      = var.backup_daily_retention
  weekly_retention_count     = var.backup_weekly_retention
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags
}

# ---------- Ops VM ----------
module "ops_vm" {
  source = "./modules/compute"
  count  = var.enable_ops_vm ? 1 : 0

  name_prefix             = local.name_prefix
  location                = var.location
  resource_group_name     = azurerm_resource_group.app.name
  subnet_id               = module.network.subnet_ids["ops"]
  vm_size                 = var.vm_size
  data_collection_rule_id = module.monitoring.linux_dcr_id
  admin_login_object_ids  = var.admin_object_ids
  tags                    = local.tags
}

resource "azurerm_backup_protected_vm" "ops" {
  count = var.enable_ops_vm ? 1 : 0

  resource_group_name = azurerm_resource_group.shared.name
  recovery_vault_name = module.backup.vault_name
  source_vm_id        = module.ops_vm[0].vm_id
  backup_policy_id    = module.backup.vm_policy_id
}

# ---------- Alerts ----------
resource "azurerm_monitor_metric_alert" "web_5xx" {
  count = local.app_enabled ? 1 : 0

  name                = "alert-${local.name_prefix}-web-5xx"
  resource_group_name = azurerm_resource_group.shared.name
  scopes              = [module.app_platform[0].web_app_id]
  description         = "Web app is returning HTTP 5xx errors."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Web/sites"
    metric_name      = "Http5xx"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 10
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

resource "azurerm_monitor_metric_alert" "vm_cpu" {
  count = var.enable_ops_vm ? 1 : 0

  name                = "alert-${local.name_prefix}-vm-cpu"
  resource_group_name = azurerm_resource_group.shared.name
  scopes              = [module.ops_vm[0].vm_id]
  description         = "Ops VM CPU above 85% for 15 minutes."
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

# ---------- Availability test (measures your SLA, e.g. 99.9%) ----------
resource "azurerm_application_insights_standard_web_test" "web" {
  count = local.app_enabled ? 1 : 0

  name                    = "webtest-${local.name_prefix}-home"
  location                = var.location
  resource_group_name     = azurerm_resource_group.shared.name
  application_insights_id = module.monitoring.app_insights_id
  frequency               = 300
  timeout                 = 30
  enabled                 = true
  retry_enabled           = true
  geo_locations           = ["us-va-ash-azr", "us-il-ch1-azr", "emea-nl-ams-azr"]
  tags                    = local.tags

  request {
    url = local.health_url
  }

  validation_rules {
    expected_status_code = 200
  }
}

resource "azurerm_monitor_metric_alert" "availability" {
  count = local.app_enabled ? 1 : 0

  name                = "alert-${local.name_prefix}-availability"
  resource_group_name = azurerm_resource_group.shared.name
  scopes              = [azurerm_application_insights_standard_web_test.web[0].id, module.monitoring.app_insights_id]
  description         = "Web app failed availability checks from 2+ locations."
  severity            = 1
  tags                = local.tags

  application_insights_web_test_location_availability_criteria {
    web_test_id           = azurerm_application_insights_standard_web_test.web[0].id
    component_id          = module.monitoring.app_insights_id
    failed_location_count = 2
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

# ---------- HA web tier: Load Balancer + Linux & Windows VMs ----------
module "ha_vms" {
  source = "./modules/ha_vms"
  count  = var.enable_ha_vms ? 1 : 0

  name_prefix         = local.name_prefix
  environment         = var.environment
  location            = var.location
  resource_group_name = azurerm_resource_group.app.name
  subnet_id           = module.network.subnet_ids["web"]
  linux_count         = var.ha_linux_vm_count
  windows_count       = var.ha_windows_vm_count
  vm_size             = var.vm_size
  key_vault_id        = module.keyvault.id
  linux_dcr_id        = module.monitoring.linux_dcr_id
  windows_dcr_id      = module.monitoring.windows_dcr_id
  tags                = local.tags
}

resource "azurerm_backup_protected_vm" "ha" {
  for_each = var.enable_ha_vms ? toset(concat(
    [for i in range(var.ha_linux_vm_count) : "lnx${i + 1}"],
    [for i in range(var.ha_windows_vm_count) : "win${i + 1}"],
  )) : toset([])

  resource_group_name = azurerm_resource_group.shared.name
  recovery_vault_name = module.backup.vault_name
  source_vm_id        = module.ha_vms[0].vm_ids[each.key]
  backup_policy_id    = module.backup.vm_policy_id
}

# ---------- AKS + ACR ----------
module "aks" {
  source = "./modules/aks"
  count  = var.enable_aks ? 1 : 0

  name_prefix                = local.name_prefix
  name_suffix                = random_string.suffix.result
  project                    = var.project
  environment                = var.environment
  location                   = var.location
  resource_group_name        = azurerm_resource_group.app.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  subnet_id                  = module.network.subnet_ids["aks"]
  kubernetes_version         = var.aks_kubernetes_version
  node_pool_version          = var.aks_node_pool_version
  upgrade_channel            = var.aks_upgrade_channel
  node_vm_size               = var.aks_node_vm_size
  zones                      = var.availability_zones
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  admin_object_ids           = var.admin_object_ids
  deployer_object_id         = data.azurerm_client_config.current.object_id
  tags                       = local.tags
}

# ---------- Logic App ----------
module "logic_app" {
  source = "./modules/logic_app"
  count  = var.enable_logic_app && local.app_enabled ? 1 : 0

  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.app.name
  # When App Gateway is on, the web app only accepts traffic through it.
  health_url                 = local.health_url
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags
}

# ---------- Azure Site Recovery (A2A) for the ops VM ----------
module "site_recovery" {
  source = "./modules/site_recovery"
  count  = var.enable_site_recovery && var.enable_ops_vm ? 1 : 0

  name_prefix                   = local.name_prefix
  primary_location              = var.location
  dr_location                   = var.dr_location
  dr_address_space              = var.dr_address_space
  subscription_id               = data.azurerm_client_config.current.subscription_id
  source_vm_id                  = module.ops_vm[0].vm_id
  source_vm_resource_group_name = azurerm_resource_group.app.name
  source_os_disk_name           = module.ops_vm[0].os_disk_name
  source_nic_id                 = module.ops_vm[0].nic_id
  source_vnet_id                = module.network.vnet_id
  target_subnet_name            = "snet-ops"
  log_analytics_workspace_id    = module.monitoring.log_analytics_workspace_id
  tags                          = local.tags
}

# ---------- Azure AI Foundry ----------
module "ai_foundry" {
  source = "./modules/ai_foundry"
  count  = var.enable_ai ? 1 : 0

  name_prefix                = local.name_prefix
  name_suffix                = random_string.suffix.result
  location                   = var.ai_location
  resource_group_name        = azurerm_resource_group.shared.name
  model_name                 = var.ai_model_name
  model_version              = var.ai_model_version
  log_analytics_workspace_id = module.monitoring.log_analytics_workspace_id
  tags                       = local.tags

  user_principal_ids = merge(
    local.app_enabled ? { web_app = module.app_platform[0].web_app_principal_id } : {},
    local.slot_identity,
    { for i, id in var.admin_object_ids : "admin${i}" => id },
  )
}

# ---------- Governance: custom RBAC role, policy, locks ----------
module "governance" {
  source = "./modules/governance"

  name_prefix = local.name_prefix
  resource_group_ids = {
    network = azurerm_resource_group.network.id
    app     = azurerm_resource_group.app.id
    shared  = azurerm_resource_group.shared.id
  }
  app_resource_group_id  = azurerm_resource_group.app.id
  allowed_locations      = distinct([var.location, var.ai_location])
  allowed_vm_sizes       = var.allowed_vm_sizes
  reader_object_ids      = var.reader_object_ids
  vm_operator_object_ids = var.vm_operator_object_ids
  enable_locks           = var.enable_resource_locks
}
