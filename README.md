# Secure Azure Cloud Platform

A portfolio project that packages a Spring Boot Product Catalog API in Docker and defines a secure deployment path to Azure Container Apps. The API serves sample data from memory. The project focuses on infrastructure as code, short-lived deployment credentials, and reviewed releases.

**Status:** The API, container, and Terraform configuration have been verified locally. GitHub Actions workflow definitions are included. Live Azure deployment and operational tests remain pending.

## Architecture

![High-level design of the Secure Azure Cloud Platform](./secure-azure-cloud-platform-architecture.png)

The diagram shows the system at a high level. After a PR merges, infrastructure CD creates a fresh saved plan from main and waits for GitHub approval before applying it.

| Area | Design |
| --- | --- |
| Application | Java 21, Spring Boot, Maven, and a multi-stage Docker image that runs as a non-root user. |
| Bootstrap | Terraform creates resource groups, ACR Basic, a private Blob state backend, and Azure identities. Bootstrap has its own local state. |
| Dev environment | Terraform configures Container Apps Consumption, Key Vault Standard, and monitoring. The API uses HTTPS ingress, HTTP autoscaling with zero to three replicas, and Actuator probes. Dev state lives in the private Blob backend. |
| Identity | GitHub Actions uses GitHub OIDC and Microsoft Entra ID for short-lived Azure access. PR planning, post-merge planning, and approved apply have separate scopes. The app deployment identity updates ACR and the Container App. A separate runtime managed identity pulls images and reads authorized Key Vault secrets. |

## Project structure

- [Application](app/) for the Spring Boot API and its container build.
  - [API source](app/src/main/) and [application tests](app/src/test/).
  - [Maven configuration](app/pom.xml) and [Dockerfile](app/Dockerfile).
- [Infrastructure](infrastructure/) for the Azure resources.
  - [Terraform setup and deployment guide](infrastructure/README.md).
  - [Bootstrap](infrastructure/bootstrap/) for state storage, the registry, identities, and [plan tests](infrastructure/bootstrap/tests/).
  - [Dev environment](infrastructure/environments/dev/) for Container Apps, Key Vault, monitoring, and [plan tests](infrastructure/environments/dev/tests/).
- [Architecture diagram](secure-azure-cloud-platform-architecture.png).
- [GitHub Actions workflows](.github/workflows/) and the [CI/CD setup guide](infrastructure/CI-CD.md).

## Run locally

From the repository root, with JDK 21, Maven, and Docker installed:

```powershell
mvn -B -ntp -f app/pom.xml clean verify
docker build --build-arg APP_VERSION=local -t product-catalog:local app
docker run --rm -p 127.0.0.1:8080:8080 product-catalog:local
```

Open a second terminal and request the API at `http://localhost:8080`. Stop the container with Ctrl+C in the first terminal.

| Endpoint | Purpose |
| --- | --- |
| `GET /api/products` | List sample products. |
| `GET /api/products/{id}` | Get one product. An unknown numeric ID returns 404. |
| `GET /api/version` | Show the build version set through `APP_VERSION`. |
| `GET /actuator/health` | Show overall application health. |
| `GET /actuator/health/liveness` | Check whether the application process should be restarted. |
| `GET /actuator/health/readiness` | Check whether the app can receive traffic. |

See the [Terraform guide](infrastructure/README.md) for local infrastructure verification and the inputs needed for bootstrap.

## Delivery workflow

| Workflow | Trigger | Behavior |
| --- | --- | --- |
| Infrastructure CI | PR into protected `main` | Run Terraform format, init, validate, and Checkov. A trusted PR revision receives a read-only plan and a sanitized summary. Required checks and maintainer review precede merge. |
| Infrastructure CD | Infrastructure merge into `main` | Generate a fresh saved plan from the merged commit and current remote state. After GitHub deployment approval, apply that exact plan. Serialize deployments per state key and keep Blob state locking enabled. |
| Application CI/CD | PR or authorized release | Run Gitleaks, Maven tests, Docker build, and Trivy. Passing release jobs push a commit-tagged image to ACR, deploy its digest, and run a smoke test. The infrastructure workflow continues to own the rest of the Container App configuration. |

PRs run without apply permissions. The infrastructure plan summary contains the tested commit, result, and action counts. Raw plans, state, and secret values stay out of PRs, logs, and public artifacts. The solo maintainer reviews the PR and approves the separate deployment job on GitHub. Automated apply requires an environment that can enforce deployment approval.

### First deployment

1. Review and apply the authorized bootstrap plan to create the registry, state backend, and identities.
2. Publish the first scanned application image to ACR and record its digest.
3. Use the bootstrap outputs and image digest to plan dev. Once the dev plan is approved, apply it to create the Container App and its supporting resources.
4. Verify the HTTPS endpoints, confirm the deployed build through `/api/version`, and check that logs reach Log Analytics. Use a synthetic value for the Key Vault integration check.

## Operations and cleanup

- **Monitor.** Use Azure Monitor for request, replica, and resource metrics. Use KQL against the Container Apps console and system log tables in Log Analytics.
- **Test.** Use bounded k6 traffic to observe scaling, probe behavior, and recovery. Run a Terraform plan after an application release to check for infrastructure drift.
- **Roll back.** Deploy a previously approved image digest as a new revision and repeat the smoke test.
- **Clean up.** After approval, destroy dev before bootstrap so Terraform can still read its remote state. Keep state backups private. The registry and retained data can incur charges while the application is idle.

## Verification status

| Phase | Evidence or remaining verification |
| --- | --- |
| 0. Repository and environment | Local repository and tool checks recorded. |
| 1. Application and Docker | 11 Maven tests passed. Local container smoke tests verified the API, probes, and non-root runtime. |
| 2. Azure infrastructure | Both roots passed Terraform formatting, validation, and mock-provider plan tests. Authenticated Azure plans remain pending. |
| 3. Secure CI/CD | Workflow syntax and scanner behavior verified locally. GitHub protection settings and live approval remain pending. The rebuilt application image passed the local Trivy HIGH/CRITICAL gate. |
| 4. Cloud integration | Azure provisioning, OIDC authentication, managed identity access, and HTTPS smoke tests remain pending. |
| 5. Operational testing | Azure logs and metrics, k6 scaling, rollback, and live drift checks remain pending. |
| 6. Documentation and cleanup | Architecture and local setup are documented here. Deployment evidence, actual costs, and cleanup verification depend on the Azure test run. |
