terraform {
  required_version = "= 1.14.9"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "= 2.8.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "= 4.81.0"
    }
  }
}

provider "azapi" {
  skip_provider_registration = true
}

provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}

variable "location" {
  type    = string
  default = "southeastasia"
}

variable "name_suffix" {
  type        = string
  description = "Globally unique lowercase suffix for shared Azure resource names."

  validation {
    condition     = can(regex("^[a-z0-9]{6,12}$", var.name_suffix))
    error_message = "Use 6 to 12 lowercase letters or digits."
  }
}

variable "github_repository" {
  type        = string
  description = "Case-sensitive owner/repository used in GitHub OIDC subjects."

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "Use owner/repository format."
  }
}

variable "operator_object_id" {
  type        = string
  description = "Object ID of the personal Azure operator that will initialize the dev backend."
}

locals {
  tags = {
    project     = "secure-azure-cloud-platform"
    environment = "dev"
    managed-by  = "terraform"
  }
  github_environments = {
    pr      = "infra-pr-plan"
    cd-plan = "infra-cd-plan"
    infra   = "infra-dev"
    app     = "app-dev"
  }
  vault_reader_role               = "4633458b-17de-408a-b874-0445c86b69e6"
  container_apps_contributor_role = "358470bc-b998-42bd-ab17-a7e34c199c0f"
}

resource "azurerm_resource_group" "state" {
  name     = "rg-state-${var.name_suffix}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "dev" {
  name     = "rg-platform-dev-${var.name_suffix}"
  location = var.location
  tags     = local.tags
}

resource "azapi_resource" "state_account" {
  type      = "Microsoft.Storage/storageAccounts@2023-05-01"
  name      = "sttf${var.name_suffix}"
  parent_id = azurerm_resource_group.state.id
  location  = azurerm_resource_group.state.location
  tags      = local.tags

  body = {
    kind = "StorageV2"
    sku  = { name = "Standard_LRS" }
    properties = {
      minimumTlsVersion        = "TLS1_2"
      supportsHttpsTrafficOnly = true
      allowSharedKeyAccess     = false
      allowBlobPublicAccess    = false
    }
  }
}

resource "azapi_update_resource" "state_blob_service" {
  type        = "Microsoft.Storage/storageAccounts/blobServices@2023-05-01"
  resource_id = "${azapi_resource.state_account.id}/blobServices/default"

  body = {
    properties = {
      isVersioningEnabled            = true
      deleteRetentionPolicy          = { enabled = true, days = 7 }
      containerDeleteRetentionPolicy = { enabled = true, days = 7 }
    }
  }
}

resource "azapi_resource" "state_container" {
  type      = "Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01"
  name      = "terraform"
  parent_id = azapi_update_resource.state_blob_service.id

  body = { properties = { publicAccess = "None" } }
}

resource "azurerm_container_registry" "dev" {
  # checkov:skip=CKV_AZURE_139:Basic ACR uses an authenticated endpoint for GitHub-hosted deployments.
  # checkov:skip=CKV_AZURE_237:Dedicated data endpoints require Premium ACR.
  # checkov:skip=CKV_AZURE_167:Automatic untagged-manifest retention requires Premium ACR.
  # checkov:skip=CKV_AZURE_233:Zone redundancy is outside the Basic single-region MVP.
  # checkov:skip=CKV_AZURE_165:The MVP uses one Azure region and Basic ACR.
  # checkov:skip=CKV_AZURE_166:Trivy gates publish before the image reaches ACR; registry quarantine is outside the Basic MVP.
  # checkov:skip=CKV_AZURE_163:Trivy scans the built image before publish; paid registry scanning is outside scope.
  # checkov:skip=CKV_AZURE_164:The MVP deploys the scanned image by digest; signing is outside its scope.
  name                                         = "acrplat${var.name_suffix}"
  resource_group_name                          = azurerm_resource_group.dev.name
  location                                     = azurerm_resource_group.dev.location
  sku                                          = "Basic"
  admin_enabled                                = false
  azuread_authentication_as_arm_policy_enabled = true
  role_assignment_mode                         = "LegacyRegistryPermissions"
  tags                                         = local.tags
}

resource "azurerm_user_assigned_identity" "deployment" {
  for_each            = local.github_environments
  name                = "id-github-${each.key}-dev"
  resource_group_name = azurerm_resource_group.state.name
  location            = azurerm_resource_group.state.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "github" {
  for_each  = local.github_environments
  name      = "github-${each.key}-dev"
  parent_id = azurerm_user_assigned_identity.deployment[each.key].id
  audience  = ["api://AzureADTokenExchange"]
  issuer    = "https://token.actions.githubusercontent.com"
  subject   = "repo:${var.github_repository}:environment:${each.value}"
}

resource "azurerm_user_assigned_identity" "runtime" {
  name                = "id-catalog-dev"
  resource_group_name = azurerm_resource_group.dev.name
  location            = azurerm_resource_group.dev.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "state" {
  for_each = {
    operator = var.operator_object_id
    infra    = azurerm_user_assigned_identity.deployment["infra"].principal_id
  }

  scope                = azapi_resource.state_container.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
  principal_type       = each.key == "operator" ? "User" : "ServicePrincipal"
}

resource "azurerm_role_assignment" "infra" {
  scope                = azurerm_resource_group.dev.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.deployment["infra"].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "role_delegation" {
  scope                = azurerm_resource_group.dev.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.deployment["infra"].principal_id
  principal_type       = "ServicePrincipal"
  condition_version    = "2.0"
  condition            = <<-CONDITION
    (
      (!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'}))
      OR (
        @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.vault_reader_role}}
        AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {${azurerm_user_assigned_identity.runtime.principal_id}}
      )
      OR (
        @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.container_apps_contributor_role}}
        AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {${azurerm_user_assigned_identity.deployment["app"].principal_id}}
      )
    )
    AND
    (
      (!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'}))
      OR (
        @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.vault_reader_role}}
        AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {${azurerm_user_assigned_identity.runtime.principal_id}}
      )
      OR (
        @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.container_apps_contributor_role}}
        AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {${azurerm_user_assigned_identity.deployment["app"].principal_id}}
      )
    )
  CONDITION
}

resource "azurerm_role_assignment" "pull" {
  scope                = azurerm_container_registry.dev.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.runtime.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "push" {
  scope                = azurerm_container_registry.dev.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.deployment["app"].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azapi_resource" "plan_container" {
  type      = "Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01"
  name      = "terraform-plans"
  parent_id = azapi_update_resource.state_blob_service.id

  body = { properties = { publicAccess = "None" } }
}

resource "azurerm_storage_management_policy" "plans" {
  storage_account_id = azapi_resource.state_account.id

  rule {
    name    = "expire-cd-plans"
    enabled = true

    filters {
      prefix_match = ["${azapi_resource.plan_container.name}/dev/"]
      blob_types   = ["blockBlob"]
    }

    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = 1
      }

      version {
        delete_after_days_since_creation = 1
      }
    }
  }
}

resource "azurerm_role_assignment" "plan_resources" {
  for_each             = toset(["pr", "cd-plan"])
  scope                = azurerm_resource_group.dev.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.deployment[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_definition" "catalog_plan_refresh" {
  name        = "Catalog plan refresh ${var.name_suffix}"
  scope       = azurerm_resource_group.dev.id
  description = "Read Container App secret references for AzureRM refresh in this dedicated dev group."

  permissions {
    actions = ["Microsoft.App/containerApps/listSecrets/action"]
  }

  assignable_scopes = [azurerm_resource_group.dev.id]
}

resource "azurerm_role_assignment" "plan_catalog_refresh" {
  for_each           = toset(["pr", "cd-plan"])
  scope              = azurerm_resource_group.dev.id
  role_definition_id = azurerm_role_definition.catalog_plan_refresh.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.deployment[each.key].principal_id
  principal_type     = "ServicePrincipal"
}

resource "azurerm_role_assignment" "plan_state" {
  for_each             = toset(["pr", "cd-plan"])
  scope                = azapi_resource.state_container.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.deployment[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "plan_handoff" {
  for_each = {
    cd-plan = "Storage Blob Data Contributor"
    infra   = "Storage Blob Data Reader"
  }

  scope                = azapi_resource.plan_container.id
  role_definition_name = each.value
  principal_id         = azurerm_user_assigned_identity.deployment[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "app_registry_metadata" {
  scope                = azurerm_container_registry.dev.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.deployment["app"].principal_id
  principal_type       = "ServicePrincipal"
}

output "plan_container_name" {
  value = azapi_resource.plan_container.name
}

output "backend_config" {
  value = {
    storage_account_name = azapi_resource.state_account.name
    container_name       = azapi_resource.state_container.name
    key                  = "dev.terraform.tfstate"
  }
}

output "dev_inputs" {
  value = {
    resource_group_name         = azurerm_resource_group.dev.name
    registry_host               = azurerm_container_registry.dev.login_server
    runtime_identity_id         = azurerm_user_assigned_identity.runtime.id
    runtime_principal_id        = azurerm_user_assigned_identity.runtime.principal_id
    name_suffix                 = var.name_suffix
    app_deployment_principal_id = azurerm_user_assigned_identity.deployment["app"].principal_id
  }
}

output "github_client_ids" {
  value = { for name, identity in azurerm_user_assigned_identity.deployment : name => identity.client_id }
}
