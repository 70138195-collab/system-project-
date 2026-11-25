#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="multisite-ha-cluster"
NAMESPACE="ha-platform"
DEPLOYMENT="ha-web-app"
LOG_DIR="${ROOT_DIR}/logs"
LOG_FILE="${LOG_DIR}/self-heal.log"
PID_FILE="${LOG_DIR}/self-heal.pid"

mkdir -p "$LOG_DIR"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

heal_nodes() {
  local nodes=(
    "${CLUSTER_NAME}-control-plane"
    "${CLUSTER_NAME}-worker"
    "${CLUSTER_NAME}-worker2"
    "${CLUSTER_NAME}-worker3"
    "${CLUSTER_NAME}-worker4"
  )
  local restarted=0
  for node in "${nodes[@]}"; do
    if docker ps -a --format '{{.Names}} {{.Status}}' | grep -q "^${node} .*Exited"; then
      log "[NODE-HEAL] Worker/Node ${node} stopped. Restarting container..."
      docker start "$node" >/dev/null
      restarted=1
    fi
  done

  if [[ "$restarted" -eq 1 ]]; then
    log "[NODE-HEAL] Re-attaching multi-site network rules and refreshing HAProxy backends..."
    bash "${ROOT_DIR}/network/setup_multisite_net.sh" >>"$LOG_FILE" 2>&1 || true
    bash "${ROOT_DIR}/scripts/render_haproxy.sh" >>"$LOG_FILE" 2>&1 || true
  fi
}

heal_workloads() {
  if ! kubectl get ns "$NAMESPACE" >/dev/null 2>&1; then
    log "[APP-HEAL] Namespace ${NAMESPACE} missing. Re-applying manifests..."
    kubectl apply -f "${ROOT_DIR}/manifests/" >>"$LOG_FILE" 2>&1
    return
  fi

  # Detect crashed, evicted, or terminating-stuck pods
  local bad_pods
  bad_pods=$(kubectl get pods -n "$NAMESPACE" -l app="$DEPLOYMENT" --no-headers 2>/dev/null |     awk '$3 ~ /Error|CrashLoopBackOff|Evicted|Unknown|ImagePullBackOff/ {print $1}')

  if [[ -n "$bad_pods" ]]; then
    log "[APP-HEAL] Deleting unhealthy pods: ${bad_pods//$'
'/, }"
    echo "$bad_pods" | xargs -r kubectl delete pod -n "$NAMESPACE" --grace-period=0 --force >>"$LOG_FILE" 2>&1
  fi

  # Verify replica count matches desired state
  local desired ready
  desired=$(kubectl get deployment "$DEPLOYMENT" -n "$NAMESPACE" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo 4)
  ready=$(kubectl get deployment "$DEPLOYMENT" -n "$NAMESPACE" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)
  ready=${ready:-0}

  if [[ "$ready" -lt "$desired" ]]; then
    log "[APP-HEAL] Ready replicas (${ready}/${desired}) below target. Checking rollout..."
    kubectl rollout status deployment/"$DEPLOYMENT" -n "$NAMESPACE" --timeout=30s >>"$LOG_FILE" 2>&1 || {
      log "[APP-HEAL] Rollout stalled. Triggering automated rollout restart..."
      kubectl rollout restart deployment/"$DEPLOYMENT" -n "$NAMESPACE" >>"$LOG_FILE" 2>&1
    }
  fi
}

heal_network_and_lb() {
  # Verify WAN netem latency rule is intact on Site-B bridge
  if docker network inspect site-b-net >/dev/null 2>&1; then
    local br_id br_iface
    br_id=$(docker network inspect site-b-net -f '{{.Id}}' | cut -c1-12)
    br_iface="br-${br_id}"
    if ip link show "$br_iface" >/dev/null 2>&1; then
      if ! tc qdisc show dev "$br_iface" | grep -q "netem"; then
        log "[NET-HEAL] WAN latency rule missing on ${br_iface}. Re-applying network rules..."
        bash "${ROOT_DIR}/network/setup_multisite_net.sh" >>"$LOG_FILE" 2>&1 || true
      fi
    fi
  fi

  # Verify HAProxy edge load balancer is running and responsive
  if command -v systemctl >/dev/null 2>&1 && systemctl is-enabled --quiet haproxy 2>/dev/null; then
    if ! systemctl is-active --quiet haproxy; then
      log "[LB-HEAL] HAProxy service down. Re-rendering config and restarting..."
      bash "${ROOT_DIR}/scripts/render_haproxy.sh" >>"$LOG_FILE" 2>&1 || true
      sudo systemctl restart haproxy
    fi
  fi
}

heal_once() {
  heal_nodes
  heal_workloads
  heal_network_and_lb
}

case "${1:-once}" in
  --watch)
    INTERVAL="${2:-10}"
    log "[WATCHDOG] Starting foreground self-healing watchdog (interval: ${INTERVAL}s)..."
    while true; do
      heal_once
      sleep "$INTERVAL"
    done
    ;;
  --daemon)
    INTERVAL="${2:-10}"
    if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
      log "[WATCHDOG] Self-healing daemon already running (PID $(cat "$PID_FILE"))."
      exit 0
    fi
    nohup bash "$0" --watch "$INTERVAL" >/dev/null 2>&1 &
    echo $! > "$PID_FILE"
    log "[WATCHDOG] Started background self-healing daemon (PID $!, interval: ${INTERVAL}s)."
    ;;
  --stop)
    if [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then
      kill "$(cat "$PID_FILE")"
      rm -f "$PID_FILE"
      log "[WATCHDOG] Stopped background self-healing daemon."
    else
      echo "No active self-healing daemon found."
    fi
    ;;
  once|*)
    log "[SELF-HEAL] Running single self-healing health audit..."
    heal_once
    log "[SELF-HEAL] Health audit complete."
    ;;
esac
