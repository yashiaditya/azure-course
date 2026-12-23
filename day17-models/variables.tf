variable "location" {
  description = "Azure region (must have quota for the model)"
  type        = string
  default     = "eastus2"
}

variable "environment" {
  description = "Environment name, used in tags"
  type        = string
  default     = "lab"
}

variable "models" {
  description = "Model deployments keyed by deployment name"
  type = map(object({
    model_name    = string
    model_version = string
    model_format  = string
    capacity      = number
  }))
}

variable "tags" {
  type    = map(string)
  default = { course = "azurelab" }
}
