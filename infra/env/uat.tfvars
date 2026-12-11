# UAT — production-like: App Gateway WAF in Detection mode, premium plan.
project       = "yjdemo"
environment   = "uat"
location      = "canadacentral"
address_space = "10.30.0.0/16"

app_service_sku      = "P0v3"
enable_app_gateway   = true
app_gateway_waf_mode = "Detection"
app_gateway_capacity = { min = 1, max = 2 }
enable_ops_vm        = true
vm_size              = "Standard_B2s"

storage_replication_type   = "ZRS"
backup_storage_mode        = "LocallyRedundant"
backup_daily_retention     = 14
log_retention_days         = 30
key_vault_purge_protection = false

alert_email      = "ops@example.com"
admin_object_ids = []

tags = { cost_center = "portfolio", owner = "platform-team" }

# Blue/green releases through a staging slot (P-series plan supports slots).
enable_staging_slot = true
