# DEV — cheapest footprint: no App Gateway, small SKUs, short retention.
project       = "yjdemo"
environment   = "dev"
location      = "canadacentral"
address_space = "10.10.0.0/16"

app_service_sku     = "B1"
enable_app_gateway  = false
enable_ops_vm       = false
enable_app_platform = false
vm_size             = "Standard_B2s"

storage_replication_type   = "LRS"
backup_storage_mode        = "LocallyRedundant"
backup_daily_retention     = 7
log_retention_days         = 30
key_vault_purge_protection = false

alert_email      = "yashasvi.jagdale18794@gmail.com"        # change me
admin_object_ids = ["afe80ed6-7407-4c1d-bef8-7e73c0ea9b3d"] # add your Entra ID user/group object IDs

tags = { cost_center = "portfolio", owner = "platform-team" }

# ---------------- Lab switches (see LABS.md) ----------------
# Turn ONE on at a time, open a PR, merge, practise, then turn it off to save money.
enable_staging_slot    = false # Lab 6  - needs app_service_sku = "S1" or "P0v3"
enable_ha_vms          = false # Lab 9  - Load Balancer + 2 Linux + 1 Windows VM
ha_linux_vm_count      = 2
ha_windows_vm_count    = 1
enable_aks             = false # Lab 7  - AKS + ACR
aks_upgrade_channel    = "none"
enable_logic_app       = false # Lab 9
enable_site_recovery   = false # Lab 11 - needs enable_ops_vm = true
enable_ai              = false # Lab 13 - AI Foundry model deployment
reader_object_ids      = []    # Lab 8  - Entra ID group object IDs
vm_operator_object_ids = []
enable_resource_locks  = false
