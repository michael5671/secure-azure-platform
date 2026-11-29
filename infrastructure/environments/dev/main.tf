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

  backend "azurerm" {
    use_azuread_auth = true
  }
}

provider "azapi" {
  skip_provider_registration = true
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
  }
  resource_provider_registrations = "none"
}

data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "dev" {
  name = var.resource_group_name
}

locals {
  tags = {
    project     = "secure-azure-cloud-platform"
    environment = "dev"
    managed-by  = "terraform"
  }
}

resource "azapi_resource" "logs" {
  type      = "Microsoft.OperationalInsights/workspaces@2022-10-01"
  name      = "log-platform-${var.name_suffix}"
  parent_id = data.azurerm_resource_group.dev.id
  location  = data.azurerm_resource_group.dev.location
  tags      = local.tags

  body = {
    properties = {
      sku              = { name = "PerGB2018" }
      retentionInDays  = 30
      workspaceCapping = { dailyQuotaGb = 0.1 }
      features         = { disableLocalAuth = true }
    }
  }
}

resource "azurerm_container_app_environment" "dev" {
  name                = "cae-platform-dev"
  resource_group_name = data.azurerm_resource_group.dev.name
  location            = data.azurerm_resource_group.dev.location
  logs_destination    = "azure-monitor"
  tags                = local.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_monitor_diagnostic_setting" "dev" {
  name                           = "console-and-system-logs"
  target_resource_id             = azurerm_container_app_environment.dev.id
  log_analytics_workspace_id     = azapi_resource.logs.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "ContainerAppConsoleLogs"
  }

  enabled_log {
    category = "ContainerAppSystemLogs"
  }
}

resource "azurerm_key_vault" "dev" {
  # checkov:skip=CKV_AZURE_109:The Consumption MVP uses Entra RBAC on a reachable vault endpoint.
  # checkov:skip=CKV_AZURE_189:Private networking is outside the MVP; vault access requires Entra RBAC.
  # checkov:skip=CKV2_AZURE_32:Private endpoints are outside the MVP; the vault stores synthetic demo values only.
  name                       = "kvplat-${var.name_suffix}"
  resource_group_name        = data.azurerm_resource_group.dev.name
  location                   = data.azurerm_resource_group.dev.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = true
  tags                       = local.tags
}

resource "azurerm_role_assignment" "vault_read" {
  scope                = azurerm_key_vault.dev.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = var.runtime_principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_container_app" "catalog" {
  name                         = "ca-product-catalog"
  resource_group_name          = data.azurerm_resource_group.dev.name
  container_app_environment_id = azurerm_container_app_environment.dev.id
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.runtime_identity_id]
  }

  registry {
    server   = var.registry_host
    identity = var.runtime_identity_id
  }

  ingress {
    external_enabled           = true
    allow_insecure_connections = false
    target_port                = 8080
    transport                  = "http"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  dynamic "secret" {
    for_each = var.demo_secret_name == null ? [] : [var.demo_secret_name]
    content {
      name                = "demo-marker"
      identity            = var.runtime_identity_id
      key_vault_secret_id = "${azurerm_key_vault.dev.vault_uri}secrets/${secret.value}"
    }
  }

  template {
    min_replicas = 0
    max_replicas = 3

    http_scale_rule {
      name                = "http"
      concurrent_requests = 20
    }

    container {
      name   = "catalog"
      image  = "${var.registry_host}/product-catalog@${var.initial_image_digest}"
      cpu    = 0.5
      memory = "1Gi"

      dynamic "env" {
        for_each = var.demo_secret_name == null ? [] : [var.demo_secret_name]
        content {
          name        = "DEMO_MARKER"
          secret_name = "demo-marker"
        }
      }

      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/actuator/health/liveness"
        interval_seconds        = 5
        failure_count_threshold = 24
      }

      liveness_probe {
        transport        = "HTTP"
        port             = 8080
        path             = "/actuator/health/liveness"
        interval_seconds = 15
      }

      readiness_probe {
        transport        = "HTTP"
        port             = 8080
        path             = "/actuator/health/readiness"
        interval_seconds = 5
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [azurerm_role_assignment.vault_read]
}

resource "azurerm_role_assignment" "app_update" {
  scope                = azurerm_container_app.catalog.id
  role_definition_name = "Container Apps Contributor"
  principal_id         = var.app_deployment_principal_id
  principal_type       = "ServicePrincipal"
}

output "catalog_url" {
  value = "https://${azurerm_container_app.catalog.ingress[0].fqdn}"
}

output "key_vault_name" {
  value = azurerm_key_vault.dev.name
}
