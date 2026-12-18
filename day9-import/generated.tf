# __generated__ by Terraform
# Please review these resources and move them into your main configuration files.

# __generated__ by Terraform from "/subscriptions/d8b40062-3ff4-4644-a1ed-d7abd36f979c/resourceGroups/rg-day9-handmade"
resource "azurerm_resource_group" "main" {
  location   = "eastus2"
  managed_by = null
  name       = "rg-day9-handmade"
  tags = {
    owner = "legacy-team"
  }
}

# __generated__ by Terraform
resource "azurerm_storage_account" "legacy" {
  access_tier                       = "Hot"
  account_kind                      = "StorageV2"
  account_replication_type          = "LRS"
  account_tier                      = "Standard"
  allow_nested_items_to_be_public   = false
  allowed_copy_scope                = null
  cross_tenant_replication_enabled  = false
  default_to_oauth_authentication   = false
  dns_endpoint_type                 = "Standard"
  edge_zone                         = null
  https_traffic_only_enabled        = true
  infrastructure_encryption_enabled = false
  is_hns_enabled                    = false
  large_file_share_enabled          = false
  local_user_enabled                = true
  location                          = "eastus2"
  min_tls_version                   = "TLS1_2"
  name                              = "stday9legacy14374"
  nfsv3_enabled                     = false
  provisioned_billing_model_version = null
  public_network_access_enabled     = true
  queue_encryption_key_type         = "Service"
  resource_group_name               = "rg-day9-handmade"
  sftp_enabled                      = false
  shared_access_key_enabled         = true
  table_encryption_key_type         = "Service"
  tags                              = {}

  blob_properties {
    change_feed_enabled = false

    last_access_time_enabled = false
    versioning_enabled       = false

  }
  network_rules {
    bypass                     = ["None"]
    default_action             = "Allow"
    ip_rules                   = []
    virtual_network_subnet_ids = []
  }
  share_properties {
    retention_policy {
      days = 7
    }
  }
}
