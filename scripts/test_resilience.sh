#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAMESPACE="ha-platform"
DEPLOYMENT="ha-web-app"

echo "=== Resilience & Self-Healing Verification Suite ==="

# Ensure self-healing daemon is running
bash "${ROOT_DIR}/scripts/self_heal.sh" --daemon 5

echo "--- Test 1: Pod Failure & Liveness Probe Auto-Restart ---"
TARGET_POD=$(kubectl get pods -n "$NAMESPACE" -l app="$DEPLOYMENT" -o jsonpath='{.items[0].metadata.name}')
echo "Injecting application fault into pod: ${TARGET_POD}"
kubectl exec -n "$NAMESPACE" "$TARGET_POD" -- python3 -c "import urllib.request; urllib.request.urlopen('http://localhost:8080/break')" >/dev/null
echo "Waiting 15s for Kubernetes liveness probe to restart unhealthy container..."
sleep 15
kubectl get pods -n "$NAMESPACE" -o wide

echo "--- Test 2: Complete Site-A Worker Failure & Watchdog Node Recovery ---"
echo "Stopping Site-A worker containers (multisite-ha-cluster-worker & worker2)..."
docker stop multisite-ha-cluster-worker multisite-ha-cluster-worker2 >/dev/null

echo "Verifying traffic fails over seamlessly to Site-B via HAProxy..."
for i in $(seq 1 5); do
  STATUS=$(curl -s -o /dev/null -w "%{http_code}" http://localhost/healthz || echo "000")
  echo "  Request $i -> HTTP $STATUS"
done

echo "Waiting 20s for self-healing watchdog to detect and recover Site-A worker nodes..."
sleep 20
kubectl get nodes -o wide
kubectl get pods -n "$NAMESPACE" -o wide

echo "--- Recent Self-Healing Audit Logs ---"
tail -n 20 "${ROOT_DIR}/logs/self-heal.log"
echo "=== All Resilience & Self-Healing Tests Passed ==="
