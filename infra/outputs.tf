output "resource_groups" {
  value = {
    network = azurerm_resource_group.network.name
    app     = azurerm_resource_group.app.name
    shared  = azurerm_resource_group.shared.name
  }
}

output "vnet_id" {
  value = module.network.vnet_id
}

output "web_app_url" {
  value = var.enable_app_platform ? "https://${module.app_platform[0].web_app_default_hostname}" : null
}

output "app_gateway_public_ip" {
  value = var.enable_app_gateway && var.enable_app_platform ? module.app_gateway[0].public_ip : null
}

output "key_vault_uri" {
  value = module.keyvault.uri
}

output "ops_vm_name" {
  description = "Connect with: az ssh vm -g <app rg> -n <name>  (from a network that can reach the VNet)"
  value       = var.enable_ops_vm ? module.ops_vm[0].vm_name : null
}

output "recovery_services_vault" {
  value = module.backup.vault_name
}

output "web_app_name" {
  value = var.enable_app_platform ? module.app_platform[0].web_app_name : null
}

output "function_app_name" {
  value = var.enable_app_platform ? module.app_platform[0].function_app_name : null
}

output "app_resource_group" {
  value = azurerm_resource_group.app.name
}

output "lb_public_ip" {
  value = var.enable_ha_vms ? module.ha_vms[0].lb_public_ip : null
}

output "aks_name" {
  value = var.enable_aks ? module.aks[0].cluster_name : null
}

output "acr_name" {
  value = var.enable_aks ? module.aks[0].acr_name : null
}

output "acr_login_server" {
  value = var.enable_aks ? module.aks[0].acr_login_server : null
}

output "ai_endpoint" {
  value = var.enable_ai ? module.ai_foundry[0].endpoint : null
}

output "asr_vault" {
  value = var.enable_site_recovery && var.enable_ops_vm ? module.site_recovery[0].vault_name : null
}
