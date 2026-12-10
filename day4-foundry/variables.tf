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

variable "deployment_name" {
  description = "The name apps use to call the model"
  type        = string
}

variable "model_name" {
  type = string
}

variable "model_version" {
  type = string
}

variable "model_format" {
  description = "Model publisher, e.g. OpenAI or MoonshotAI"
  type        = string
}

variable "capacity" {
  description = "Thousands of tokens per minute"
  type        = number
  default     = 5
}

variable "tags" {
  type    = map(string)
  default = { course = "azurelab" }
}