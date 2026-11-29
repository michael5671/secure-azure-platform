variable "resource_group_name" {
  type = string
}

variable "name_suffix" {
  type = string

  validation {
    condition     = can(regex("^[a-z0-9]{6,12}$", var.name_suffix))
    error_message = "Use the same 6 to 12 lowercase letters or digits as bootstrap."
  }
}

variable "registry_host" {
  type = string

  validation {
    condition     = can(regex("^[a-z0-9]+\\.azurecr\\.io$", var.registry_host))
    error_message = "Use the bootstrap registry host without a URL scheme."
  }
}

variable "runtime_identity_id" {
  type = string
}

variable "runtime_principal_id" {
  type = string
}

variable "initial_image_digest" {
  type        = string
  description = "Digest of the approved product-catalog image already published to ACR."

  validation {
    condition     = can(regex("^sha256:[0-9a-f]{64}$", var.initial_image_digest))
    error_message = "Use a SHA-256 image digest in sha256:<64 hex digits> form."
  }
}

variable "demo_secret_name" {
  type        = string
  description = "Optional name of an existing synthetic secret in the dev vault."
  default     = null

  validation {
    condition     = var.demo_secret_name == null || can(regex("^[a-zA-Z0-9-]{1,127}$", var.demo_secret_name))
    error_message = "Use an Azure Key Vault secret name containing 1 to 127 letters, digits, or hyphens."
  }
}

variable "app_deployment_principal_id" {
  type = string
}
