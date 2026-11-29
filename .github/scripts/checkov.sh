#!/usr/bin/env bash
set -euo pipefail

root=${1:-"$PWD/infrastructure"}
docker run --rm -v "$root:/infra:ro" \
    -e CKV_PARSE_ERROR_FAIL=true \
    bridgecrew/checkov:3.2.495@sha256:4c2c3b67f09867ef2843a03d8ba82adf712eb93ea3584c1708c24ed584f6da17 \
    --directory /infra --framework terraform --compact --quiet
