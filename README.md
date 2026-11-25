# Multi-Site Resilient, Self-Healing & Automated Kubernetes Platform

## Executive Summary

This project implements a **Multi-Site, Fully Automated, High-Availability & Self-Healing Kubernetes Platform** provisioned and managed entirely from code (Infrastructure as Code). It simulates two geographically separated data centers (**Site-A** as Primary and **Site-B** as Disaster Recovery) connected across a latency-controlled WAN interconnect, fronted by an active Layer-7 HAProxy edge load balancer and protected by multi-layer self-healing automation.

---

## Architecture Overview

```
                                  +-------------------------------------+
                                  |    Global Edge Load Balancer (LB)   |
                                  |       HAProxy (Port 80 & 8404)      |
                                  +------------------+------------------+
                                                     |
                         +---------------------------+---------------------------+
                         |                                                       |
        +----------------v----------------+                     +----------------v----------------+
        |             SITE A              |                     |             SITE B              |
        |      (Primary Data Center)      |<=== WAN Gateway ===>|  (Disaster Recovery Data Center)|
        |     Subnet: 172.28.10.0/24      |  (15ms latency sim) |     Subnet: 172.28.20.0/24      |
        |                                 |                     |                                 |
        |  - Worker 1: site-a-worker1     |                     |  - Worker 3: site-b-worker1     |
        |  - Worker 2: site-a-worker2     |                     |  - Worker 4: site-b-worker2     |
        |  - Replicas: HA Pods (Site-A)   |                     |  - Replicas: HA Pods (Site-B)   |
        +---------------------------------+                     +---------------------------------+
                                                     ^
                                                     |
                                  +------------------+------------------+
                                  |     Self-Healing Control Plane      |
                                  | - K8s Startup/Liveness/Readiness    |
                                  | - In-Cluster CronJob Rebalancer     |
                                  | - Host Watchdog Daemon (self_heal)  |
                                  +-------------------------------------+
```

---

## Multi-Layer Self-Healing Operations

1. **Container & Pod Self-Healing (`manifests/03-ha-deployment.yaml` & `02-app-config.yaml`)**
   - **Startup, Liveness & Readiness Probes:** Continuously probe `/healthz`. If an application worker hangs or hits a fault (`/break`), Kubernetes automatically isolates it from traffic and restarts the container.
   - **Topology Spread & Anti-Affinity:** Enforces `maxSkew: 1` across `topology.kubernetes.io/zone` so replacement pods rebalance evenly across Site-A and Site-B.
   - **Pod Disruption Budget (`05-poddisruptionbudget.yaml`):** Guarantees at least 2 replicas stay online during node drains or disruptions.
2. **In-Cluster Self-Healing Rebalancer (`manifests/06-self-healing-rebalancer.yaml`)**
   - A Kubernetes `CronJob` with scoped RBAC (`ServiceAccount`, `Role`, `RoleBinding`) audits `ha-platform` every minute, purges stuck/crashed pods (`Error`, `CrashLoopBackOff`, `Evicted`), and triggers automated rollout recovery if ready replicas drop below desired state.
3. **Infrastructure, Network & Edge LB Watchdog (`scripts/self_heal.sh`)**
   - **Node Auto-Recovery:** Detects stopped KinD worker containers (`site-a` / `site-b`), restarts them automatically, and re-attaches them to their site networks.
   - **Network & WAN Rule Healing:** Verifies `tc netem` (15ms latency) and `iptables` forwarding rules remain intact and reapplies them if lost.
   - **HAProxy Edge Self-Healing:** Re-renders backend worker IPs and restarts HAProxy if the load balancer service stops.
   - **Audit Trail:** Logs every detected anomaly and automated recovery action with timestamps in `logs/self-heal.log`.

---

## Repository Structure

```
.
├── config/
│   └── multi-site-cluster.yaml         # KinD 5-node multi-zone cluster specification
├── manifests/
│   ├── 01-namespace.yaml               # ha-platform namespace
│   ├── 02-app-config.yaml              # Python 3 Multi-Site HA server, UI & /break fault endpoint
│   ├── 03-ha-deployment.yaml           # HA Deployment with probes, topology spread & anti-affinity
│   ├── 04-service.yaml                 # NodePort service on port 30080
│   ├── 05-poddisruptionbudget.yaml     # Pod Disruption Budget (minAvailable: 2)
│   └── 06-self-healing-rebalancer.yaml # RBAC + CronJob self-healing workload auditor
├── lb/
│   └── haproxy.cfg.template            # Dynamic configuration template for edge LB
├── network/
│   └── setup_multisite_net.sh          # Multi-site network, WAN latency, and routing setup
├── scripts/
│   ├── install_tools.sh                # Prerequisite validation
│   ├── deploy.sh                       # Single-command end-to-end deployment + watchdog startup
│   ├── render_haproxy.sh               # Dynamic backend IP discovery & HAProxy reload
│   ├── self_heal.sh                    # Multi-layer self-healing watchdog (--daemon / --watch / once)
│   ├── teardown.sh                     # Clean resource and daemon destruction
│   ├── rebuild.sh                      # Full teardown and rebuild entirely from code
│   └── test_resilience.sh              # Automated chaos testing & self-healing verification
└── README.md                           # Complete system documentation
```

---

## Quick Start & Self-Healing Commands

```bash
# 1. Make scripts executable and deploy full stack (including self-healing daemon)
chmod +x scripts/*.sh network/*.sh
./scripts/deploy.sh

# 2. Run a manual one-shot self-healing health audit
./scripts/self_heal.sh

# 3. Monitor live self-healing logs
tail -f logs/self-heal.log

# 4. Run chaos & self-healing verification tests (injects pod & node failures)
./scripts/test_resilience.sh

# 5. Full teardown and clean rebuild from code
./scripts/rebuild.sh
```
