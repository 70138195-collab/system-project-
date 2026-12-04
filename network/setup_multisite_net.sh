#!/usr/bin/env bash
set -euo pipefail

echo "[Network] Configuring Zero-Trust Multi-Site Linux networking, IP forwarding, and WAN latency simulation..."

sudo sysctl -w net.ipv4.ip_forward=1 >/dev/null

# Ensure Docker bridge networks exist for Site-A (172.28.10.0/24) and Site-B (172.28.20.0/24)
if ! docker network inspect site-a-net >/dev/null 2>&1; then
  docker network create --subnet=172.28.10.0/24 site-a-net >/dev/null
fi

if ! docker network inspect site-b-net >/dev/null 2>&1; then
  docker network create --subnet=172.28.20.0/24 site-b-net >/dev/null
fi

# Connect KinD worker containers to their site-specific networks if running
for node in multisite-ha-cluster-worker multisite-ha-cluster-worker2; do
  if docker ps --format '{{.Names}}' | grep -q "^${node}$"; then
    docker network connect site-a-net "$node" 2>/dev/null || true
  fi
done

for node in multisite-ha-cluster-worker3 multisite-ha-cluster-worker4; do
  if docker ps --format '{{.Names}}' | grep -q "^${node}$"; then
    docker network connect site-b-net "$node" 2>/dev/null || true
  fi
done

# Apply 15ms simulated WAN latency on site-b bridge interface using tc netem
SITE_B_BR=$(docker network inspect site-b-net -f '{{.Id}}' | cut -c1-12)
BR_IFACE="br-${SITE_B_BR}"
if ip link show "$BR_IFACE" >/dev/null 2>&1; then
  sudo tc qdisc replace dev "$BR_IFACE" root netem delay 15ms 2ms
  echo "[Network] Applied 15ms WAN propagation delay on ${BR_IFACE}."
fi

# Zero-Trust Micro-Segmentation: Allow ONLY Kubernetes NodePort (30080) and ESTABLISHED replies across sites
sudo iptables -C FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null || \
  sudo iptables -I FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

sudo iptables -C FORWARD -s 172.28.10.0/24 -d 172.28.20.0/24 -p tcp --dport 30080 -j ACCEPT 2>/dev/null || \
  sudo iptables -I FORWARD -s 172.28.10.0/24 -d 172.28.20.0/24 -p tcp --dport 30080 -j ACCEPT

sudo iptables -C FORWARD -s 172.28.20.0/24 -d 172.28.10.0/24 -p tcp --dport 30080 -j ACCEPT 2>/dev/null || \
  sudo iptables -I FORWARD -s 172.28.20.0/24 -d 172.28.10.0/24 -p tcp --dport 30080 -j ACCEPT

# Default-Deny all other lateral cross-site traffic
sudo iptables -C FORWARD -s 172.28.10.0/24 -d 172.28.20.0/24 -j DROP 2>/dev/null || \
  sudo iptables -A FORWARD -s 172.28.10.0/24 -d 172.28.20.0/24 -j DROP

sudo iptables -C FORWARD -s 172.28.20.0/24 -d 172.28.10.0/24 -j DROP 2>/dev/null || \
  sudo iptables -A FORWARD -s 172.28.20.0/24 -d 172.28.10.0/24 -j DROP

echo "[Network] Zero-Trust micro-segmented network setup complete."