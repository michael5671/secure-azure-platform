mock_provider "azurerm" {}
mock_provider "azapi" {}

override_data {
  target = data.azurerm_client_config.current
  values = { tenant_id = "00000000-0000-0000-0000-000000000002" }
}

override_data {
  target = data.azurerm_resource_group.dev
  values = {
    id       = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-platform-dev-example01"
    location = "southeastasia"
  }
}

variables {
  resource_group_name         = "rg-platform-dev-example01"
  name_suffix                 = "example01"
  registry_host               = "acrplatexample01.azurecr.io"
  runtime_identity_id         = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-platform-dev-example01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-catalog-dev"
  runtime_principal_id        = "00000000-0000-0000-0000-000000000004"
  app_deployment_principal_id = "00000000-0000-0000-0000-000000000005"
  initial_image_digest        = "sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
}

run "catalog_plan" {
  command = plan

  assert {
    condition     = azurerm_container_app.catalog.template[0].min_replicas == 0 && azurerm_container_app.catalog.template[0].max_replicas == 3
    error_message = "The Container App must scale to zero and cap at three replicas."
  }

  assert {
    condition     = !azurerm_container_app.catalog.ingress[0].allow_insecure_connections && azurerm_container_app.catalog.ingress[0].target_port == 8080
    error_message = "Ingress must enforce HTTPS and target the application's port."
  }

  assert {
    condition     = azurerm_container_app.catalog.template[0].container[0].image == "${var.registry_host}/product-catalog@${var.initial_image_digest}" && one(azurerm_container_app.catalog.registry).identity == var.runtime_identity_id
    error_message = "The initial app must reference a digest and authenticate to the registry with managed identity."
  }
}
