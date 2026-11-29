mock_provider "azurerm" {}
mock_provider "azapi" {}

variables {
  name_suffix        = "example01"
  github_repository  = "example/project"
  operator_object_id = "00000000-0000-0000-0000-000000000001"
}

run "secure_bootstrap" {
  command = plan

  assert {
    condition     = !azapi_resource.state_account.body.properties.allowSharedKeyAccess && azapi_resource.state_container.body.properties.publicAccess == "None"
    error_message = "Remote state must use private Blob storage and disable shared-key authentication."
  }

  assert {
    condition     = !azurerm_container_registry.dev.admin_enabled && azurerm_container_registry.dev.azuread_authentication_as_arm_policy_enabled
    error_message = "The registry must support managed identity pulls with its admin user disabled."
  }

  assert {
    condition     = azurerm_federated_identity_credential.github["infra"].subject == "repo:example/project:environment:infra-dev" && azurerm_federated_identity_credential.github["app"].subject == "repo:example/project:environment:app-dev"
    error_message = "Infrastructure and application identities must use separate GitHub environments."
  }

  assert {
    condition = (
      azurerm_federated_identity_credential.github["pr"].subject == "repo:example/project:environment:infra-pr-plan" &&
      azurerm_federated_identity_credential.github["cd-plan"].subject == "repo:example/project:environment:infra-cd-plan" &&
      azurerm_role_assignment.plan_state["pr"].role_definition_name == "Storage Blob Data Reader" &&
      azurerm_role_assignment.plan_state["cd-plan"].role_definition_name == "Storage Blob Data Reader" &&
      azurerm_role_assignment.plan_handoff["infra"].role_definition_name == "Storage Blob Data Reader" &&
      azapi_resource.plan_container.body.properties.publicAccess == "None"
    )
    error_message = "Planning and apply must use separate identities and a private plan container."
  }
}
