#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="multisite-ha-cluster"

echo "=== Step 1: Provisioning Multi-Site KinD Cluster ==="
if ! kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
  kind create cluster --config "${ROOT_DIR}/config/multi-site-cluster.yaml"
else
  echo "Cluster ${CLUSTER_NAME} already exists."
fi

echo "=== Step 2: Configuring Multi-Site Network & WAN Latency ==="
bash "${ROOT_DIR}/network/setup_multisite_net.sh"

echo "=== Step 3: Applying Kubernetes HA & Self-Healing Manifests ==="
kubectl apply -f "${ROOT_DIR}/manifests/"
kubectl rollout status deployment/ha-web-app -n ha-platform --timeout=120s

echo "=== Step 4: Generating & Reloading HAProxy Edge Load Balancer ==="
bash "${ROOT_DIR}/scripts/render_haproxy.sh"

echo "=== Step 5: Enabling Background Self-Healing Watchdog ==="
bash "${ROOT_DIR}/scripts/self_heal.sh" --daemon

echo "=== Deployment Complete! ==="
echo "Web UI:        http://localhost/"
echo "Health API:    http://localhost/healthz"
echo "HAProxy Stats: http://localhost:8404/stats"
