#!/usr/bin/env bash
set -euo pipefail

RELEASE_NAME="wordpress"
NAMESPACE="wordpress"
CHART="oci://registry-1.docker.io/bitnamicharts/wordpress"
VALUES="$(dirname "$0")/values.yaml"

# Create namespace if it doesn't exist
kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 || \
  kubectl create namespace "$NAMESPACE"

# Add/upgrade the release
helm upgrade --install "$RELEASE_NAME" "$CHART" \
  --namespace "$NAMESPACE" \
  --values "$VALUES" \
  --wait \
  --timeout 10m

echo ""
echo "=== Deployed ==="
kubectl get pods -n "$NAMESPACE"
echo ""
echo "WordPress URL: http://$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[0].address}'):30080"
