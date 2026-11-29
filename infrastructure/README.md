# Azure infrastructure

This Terraform configuration deploys the Spring Boot Product Catalog API to Azure Container Apps. The app serves sample data over HTTPS and scales from zero to three replicas. Both Terraform configurations have passed local checks. Azure deployment is pending.

| Directory | Purpose | Terraform state |
| --- | --- | --- |
| [bootstrap](bootstrap/) | Creates the resource groups, private Blob Storage, container registry, and Azure identities. | Local. Keep a private backup. |
| [environments/dev](environments/dev/) | Deploys the API, Key Vault, and monitoring. | Private Azure Blob Storage. |

## Check locally

Run from the repository root with Terraform 1.14.9. Azure credentials are unnecessary for these checks.

```powershell
terraform fmt -check -recursive infrastructure

foreach ($root in 'infrastructure/bootstrap', 'infrastructure/environments/dev') {
    terraform "-chdir=$root" init -backend=false -input=false
    terraform "-chdir=$root" validate
    terraform "-chdir=$root" test
}
```

## Deploy after approval

Use a personal Azure subscription with the required provider registrations and permissions to create resources and assign roles.

1. **Run bootstrap.** In `infrastructure/bootstrap/`, set `ARM_SUBSCRIPTION_ID` and provide `name_suffix`, `github_repository`, and `operator_object_id` in `bootstrap.tfvars`. Run `terraform init` and review `terraform plan -var-file=bootstrap.tfvars -out=bootstrap.tfplan` before applying it.
2. **Publish the first image.** Publish a scanned `product-catalog` image to the registry created by bootstrap and record its digest. See the [CI/CD setup guide](CI-CD.md) for the publish-only workflow and deployment approval.
3. **Deploy dev.** In `infrastructure/environments/dev/`, write the bootstrap `backend_config` output as HCL in `backend.tfbackend`. Save the `dev_inputs` JSON output as `dev.auto.tfvars.json` and add `initial_image_digest`. Run `terraform init -reconfigure -backend-config=backend.tfbackend` and review the dev plan before applying it.
4. **Verify the app.** Get the URL with `terraform output -raw catalog_url`. Check `/api/products`, `/api/version`, and `/actuator/health/readiness`. View application and platform logs in Log Analytics.

Keep state, saved plans, and local variable files out of Git. For cleanup, remove **dev first**, then **bootstrap**, so dev can still access its Blob state during cleanup.
