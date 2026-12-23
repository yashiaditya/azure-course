output "foundry_name" {
  value = azurerm_cognitive_account.foundry.name
}

output "endpoint" {
  description = "Base URL for calling the model"
  value       = "https://${azurerm_cognitive_account.foundry.custom_subdomain_name}.services.ai.azure.com"
}

output "deployment_name" {
  value = azurerm_cognitive_deployment.models["kimi-k26"].name
}