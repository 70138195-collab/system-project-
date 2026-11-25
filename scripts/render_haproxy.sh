#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="${ROOT_DIR}/lb/haproxy.cfg.template"
OUTPUT="${ROOT_DIR}/lb/haproxy.cfg"

get_node_ip() {
  local node="$1"
  docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$node" 2>/dev/null | awk '{print $1}'
}

W1_IP=$(get_node_ip "multisite-ha-cluster-worker")
W2_IP=$(get_node_ip "multisite-ha-cluster-worker2")
W3_IP=$(get_node_ip "multisite-ha-cluster-worker3")
W4_IP=$(get_node_ip "multisite-ha-cluster-worker4")

sed -e "s/__SITE_A_WORKER1_IP__/${W1_IP}/g"     -e "s/__SITE_A_WORKER2_IP__/${W2_IP}/g"     -e "s/__SITE_B_WORKER1_IP__/${W3_IP}/g"     -e "s/__SITE_B_WORKER2_IP__/${W4_IP}/g"     "$TEMPLATE" > "$OUTPUT"

if command -v haproxy >/dev/null 2>&1; then
  sudo haproxy -c -f "$OUTPUT"
  sudo cp "$OUTPUT" /etc/haproxy/haproxy.cfg
  sudo systemctl reload haproxy 2>/dev/null || sudo systemctl restart haproxy
  echo "[HAProxy] Configuration rendered and reloaded."
fi
