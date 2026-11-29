#!/usr/bin/env bash
set -euo pipefail
umask 077

mode=${1:?Expected plan or apply}
plan=${2:?Expected a private plan file path}
: "${TF_STATE_ACCOUNT:?Missing state account}"
: "${TF_STATE_CONTAINER:?Missing state container}"
: "${TF_STATE_KEY:?Missing state key}"

diagnostics=$(mktemp)
trap 'rm -f "$diagnostics"' EXIT

if ! terraform init -input=false -lockfile=readonly -backend-config="storage_account_name=$TF_STATE_ACCOUNT" \
    -backend-config="container_name=$TF_STATE_CONTAINER" -backend-config="key=$TF_STATE_KEY" >"$diagnostics" 2>&1; then
    echo "::error::Terraform backend initialization failed. Check the backend settings and identity permissions."
    exit 1
fi

case "$mode" in
    plan)
        if ! terraform plan -input=false -lock=false -out="$plan" >"$diagnostics" 2>&1; then
            echo "::error::Terraform planning failed. Check Azure read permissions and Terraform inputs."
            exit 1
        fi
        if ! terraform show -json "$plan" 2>"$diagnostics" | jq -f "$GITHUB_WORKSPACE/.github/scripts/plan-summary.jq"; then
            echo "::error::Unable to summarize the saved plan."
            exit 1
        fi
        ;;
    apply)
        if ! terraform apply -input=false -lock-timeout=5m "$plan" >"$diagnostics" 2>&1; then
            echo "::error::Terraform apply failed. Review state and generate a fresh plan before retrying."
            exit 1
        fi
        echo "Applied the approved saved plan."
        ;;
    *)
        echo "::error::Unknown Terraform operation."
        exit 1
        ;;
esac
