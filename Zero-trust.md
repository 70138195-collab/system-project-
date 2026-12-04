# Zero-Trust Security Architecture (`ha-platform`)

This project implements **Zero-Trust Security ("Never Trust, Always Verify")** across the multi-site Kubernetes platform:

## 1. Continuous Request & Identity Verification
* **Proxy Authentication (`X-ZT-Proxy-Auth`):** Application pods reject any direct or unverified traffic (`403 Forbidden`) that bypasses the HAProxy Load Balancer. HAProxy strips spoofed client headers at the edge and injects a verified secret token (`zt-auth-secrets`).
* **Protected Fault Injection (`/break`):** Triggering simulated pod failure requires a valid administrative token (`X-ZT-Admin-Token`), preventing unauthorized denial-of-service attacks.
* **Structured JSON Audit Logging:** Every `ALLOW` and `DENY` decision is logged with timestamp, client IP, requested path, pod hostname, and site zone.

## 2. Network Micro-Segmentation
* **Kubernetes Default-Deny `NetworkPolicy`:** `manifests/00-zero-trust-policies.yaml` blocks all unapproved pod-to-pod ingress and egress traffic inside `ha-platform`, permitting only TCP port `8080` to `ha-web-app`.
* **Cross-Site Firewall Micro-Segmentation:** `network/` restricts `iptables FORWARD` rules between Site-A (`172.28.10.0/24`) and Site-B (`172.28.20.0/24`) strictly to TCP port `30080` and drops all other lateral traffic.

## 3. Workload Hardening & Least Privilege
* **Non-Root Execution:** Pods run as unprivileged user `UID 10001` with `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, and `capabilities: drop: [ALL]`.
* **Token Isolation:** `automountServiceAccountToken: false` prevents application pods from querying the Kubernetes API server.

## 4. Edge Rate Limiting & Observability Protection
* **DDoS / Brute-Force Protection:** HAProxy enforces per-IP request rate limiting (`429 Too Many Requests`).
* **Authenticated Stats Dashboard:** Port `8404` (`/stats`) is locked behind HTTP Basic Authentication (`stats auth`).