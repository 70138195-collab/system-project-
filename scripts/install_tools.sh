#!/usr/bin/env bash
set -euo pipefail

echo "[Install] Checking required tools (docker, kind, kubectl, haproxy, iproute2)..."

for cmd in docker kubectl kind haproxy tc iptables; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "  [OK] $cmd found"
  else
    echo "  [MISSING] $cmd is not installed. Please install $cmd before deploying."
  fi
done
