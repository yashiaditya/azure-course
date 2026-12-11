# Remote state in Azure Storage. Values are passed at `terraform init` time
# with -backend-config (see the workflows and README), so nothing secret lives here.
terraform {
  backend "azurerm" {
    use_azuread_auth = true # use Entra ID (no storage account keys)
  }
}
