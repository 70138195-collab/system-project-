#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== Stopping Self-Healing Watchdog ==="
bash "${ROOT_DIR}/scripts/self_heal.sh" --stop || true

echo "=== Deleting KinD Multi-Site Cluster ==="
kind delete cluster --name multisite-ha-cluster || true

echo "=== Cleaning Up Multi-Site Docker Networks ==="
docker network rm site-a-net site-b-net 2>/dev/null || true

echo "=== Teardown Complete ==="
