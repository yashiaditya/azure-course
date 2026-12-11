# PROD — zone-redundant gateway, WAF Prevention, geo-redundant backups, purge protection.
project       = "yjdemo"
environment   = "prod"
location      = "canadacentral"
address_space = "10.40.0.0/16"

app_service_sku      = "P1v3"
enable_app_gateway   = true
app_gateway_waf_mode = "Prevention"
app_gateway_capacity = { min = 2, max = 5 }
availability_zones   = ["1", "2", "3"]
enable_ops_vm        = true
vm_size              = "Standard_D2s_v5"

storage_replication_type   = "GZRS"
backup_storage_mode        = "GeoRedundant"
backup_daily_retention     = 30
backup_weekly_retention    = 12
log_retention_days         = 90
key_vault_purge_protection = true

alert_email      = "ops@example.com"
admin_object_ids = []

tags = { cost_center = "portfolio", owner = "platform-team", criticality = "high" }

# Blue/green releases through a staging slot (P-series plan supports slots).
enable_staging_slot = true
