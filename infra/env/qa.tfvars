# QA — mirrors dev, no VM.
project       = "yjdemo"
environment   = "qa"
location      = "canadacentral"
address_space = "10.20.0.0/16"

app_service_sku    = "B1"
enable_app_gateway = false
enable_ops_vm      = false

storage_replication_type   = "LRS"
backup_storage_mode        = "LocallyRedundant"
log_retention_days         = 30
key_vault_purge_protection = false

alert_email      = "ops@example.com"
admin_object_ids = []

tags = { cost_center = "portfolio", owner = "platform-team" }
enable_app_platform = false
enable_ops_vm       = false