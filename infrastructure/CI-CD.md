# CI/CD setup

The workflows run on GitHub Actions. Terraform deploys infrastructure, while the application workflow owns subsequent Container App image updates.

## Checks before Azure access

Push the workflow definitions and open a pull request to see **Infrastructure checks** and **Application checks**. Application CI runs Gitleaks, Maven tests, Docker build, and Trivy. Infrastructure CI runs Terraform formatting, validation, mock tests, and Checkov. Dev changes also require an authenticated PR plan, so they stay blocked until Azure planning is configured. Bootstrap changes are validated locally and reviewed separately because bootstrap uses local state.

Set up branch protection on `main` and require the two checks. The solo maintainer reviews the diff and merges after checks pass. Gitleaks runs in GitHub Actions. Installing it on a workstation does not automatically create a Git hook.

## Configure GitHub environments after approval

| Environment | Azure client ID from bootstrap | GitHub protections |
| --- | --- | --- |
| `infra-pr-plan` | `pr` | Required reviewer checks the exact same-repository PR revision. Permit the PR merge ref pattern `refs/pull/*/merge`. |
| `infra-cd-plan` | `cd-plan` | Restrict to `main`. Reads dev state and writes the private saved plan. |
| `infra-dev` | `infra` | Restrict to `main` and require the maintainer to approve apply. Leave **Prevent self-review** disabled for the solo maintainer. |
| `app-dev` | `app` | Restrict to `main`. Publishes the scanned image and updates the Container App. |

Use the `github_client_ids` bootstrap output to set `AZURE_CLIENT_ID` separately in each environment. Set `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` as repository variables. No Azure client secret is required.

| Repository variable | Value |
| --- | --- |
| `TF_STATE_ACCOUNT`, `TF_STATE_CONTAINER`, `TF_STATE_KEY` | Values from the bootstrap `backend_config` output. |
| `TF_PLAN_CONTAINER` | Bootstrap `plan_container_name` output. |
| `TF_DEV_INPUTS` | JSON from bootstrap `dev_inputs` plus `initial_image_digest`. Use resource identifiers and an image digest only. |
| `INFRA_AZURE_ENABLED` | Set to `true` after bootstrap, the first approved image, and environment protections are ready. Enables authenticated PR and CD planning. |
| `INFRA_APPLY_ENABLED` | Set to `true` only after verifying the approval gate in GitHub. Apply also checks that GitHub recorded an approval for the run. |
| `APP_AZURE_ENABLED` | Set to `true` after the registry, app identity, and `app-dev` protections are ready. |
| `ACR_NAME`, `ACR_LOGIN_SERVER` | Registry name and hostname. |
| `APP_RESOURCE_GROUP`, `APP_NAME` | Dev resource group and Container App name. Required for app deployment. |

Leave cloud flags unset while prerequisites are pending. If GitHub cannot enforce required deployment reviewers for this repository, keep authenticated PR planning and automated apply disabled until a supported gate is available.

## First release and later changes

1. Apply bootstrap after explicit approval using the [Terraform guide](README.md).
2. Run **Application CI and CD** manually on `main` with `publish_only` selected. Record the scanned image digest from the run summary.
3. Set `TF_DEV_INPUTS` and run **Infrastructure CD** on `main` for the initial dev plan. Review its action counts and approve the `infra-dev` deployment in GitHub. Run CD again on `main` if a plan is stale or expires.
4. Later dev changes use a PR preview followed by a fresh plan after merge. The deployment job checks the saved plan checksum and the current `main` SHA before apply. The private plan container has automatic expiration. Short-lived soft-deleted copies follow the storage account recovery policy.
5. Later app releases deploy the scanned image by digest and check readiness, the build SHA, and the product endpoint.

## Security scope and current limits

- Checkov scans Terraform and blocks unexcepted findings. The resource-level exceptions cover Premium ACR features, private networking, and signing outside the MVP. Trivy scans the image before publication. A synthetic ACR with admin access enabled fails Checkov.
- Gitleaks excludes one historical fingerprint for the public Key Vault Secrets User role UUID. New findings still block the build.
- Planning identities have read-only state and Azure resource access. AzureRM also calls the Container Apps List Secrets API during refresh, so the dedicated dev resource group grants planners that one read action. Store secrets in Key Vault and use only Key Vault references on Container Apps. Inline Container App secret values would be visible to anyone with that action. Planners have no Key Vault secret-value role.
- Trivy blocks HIGH and CRITICAL findings. The local image rebuilt with Spring Boot 4.1.3 passed this policy. CI applies the same policy to each release image.
- Azure authentication, GitHub deployment approval, and live release jobs remain unverified until the Azure prerequisites and environment protections are available.
