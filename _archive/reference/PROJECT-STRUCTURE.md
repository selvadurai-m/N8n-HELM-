# N8N Production Package - Complete Project Structure

**Version:** 1.1.0 | **Date:** February 16, 2026

---

## Directory Tree

```
n8n-production/
│
├── README.md                        📖 Main entry point (START HERE)
├── PROJECT-STRUCTURE.md             📋 This file - folder guide
├── QUICKSTART.md                    ⚡ 5-minute reference card
│
├── scripts/                         🔧 Automation scripts (12 total)
│   ├── 01-prerequisites/            Prerequisites setup & verification
│   │   ├── verify-prerequisites.sh       ✅ Read-only verification (1 min)
│   │   ├── configure-prerequisites.sh    🔧 Interactive setup (5-10 min)
│   │   ├── setup-keyvault.sh             🔑 Key Vault initialization
│   │   └── apply-security-policies.sh    🔒 Kyverno, RBAC, network policies
│   │
│   ├── 02-deployment/                Deployment orchestration
│   │   ├── deploy.sh                 🚀 Master orchestrator (main script)
│   │   │   └── Commands: verify, setup, deploy, all, rollback, status
│   │   ├── quick-start.sh            ⚡ Full 4-phase pipeline
│   │   └── validate.sh               ✔️  12-point health validation
│   │
│   └── 03-operations/                Backup, monitoring, restore
│       ├── setup-monitoring.sh       📊 Prometheus + Grafana + AlertManager
│       ├── setup-automated-backups.sh  🔄 CronJobs for backups
│       ├── backup-database.sh        💾 PostgreSQL backup to Azure Storage
│       ├── restore-database.sh       ♻️  Point-in-time recovery
│       └── backup-helm-values.sh     📦 Helm config backup
│
├── docs/                             📚 Documentation (6 comprehensive guides)
│   ├── deployment/                   Pre-deployment guides
│   │   └── 01-pre-deployment-checklist.md
│   │       📋 12-point verification checklist
│   │       📋 GO/NO-GO decision criteria
│   │       📋 Exact deployment order
│   │       📋 Troubleshooting quick reference
│   │       ⏱️  10-15 minutes to complete
│   │
│   ├── operations/                   Operational procedures & runbooks
│   │   ├── 02-disaster-recovery.md
│   │   │   🔄 RTO: 15 min, RPO: 24 hours
│   │   │   💾 Backup strategy (component × method × retention)
│   │   │   🔍 Full database restore (3 scenarios)
│   │   │   📜 Helm values rollback
│   │   │   ✅ Testing schedule (monthly, quarterly, annually)
│   │   │
│   │   ├── 03-monitoring-operations.md
│   │   │   📊 Grafana dashboard navigation
│   │   │   📈 Key metrics with alert thresholds
│   │   │   🚨 Alert response procedures (P1-P4)
│   │   │   📋 Daily/weekly/monthly operational tasks
│   │   │   🐛 Common issues & quick fixes
│   │   │   📝 Metrics retention policy
│   │   │
│   │   └── 04-incident-response.md
│   │       🚨 P1-P4 severity classification
│   │       ⏰ SLAs: P1 5-min response, 1-hour resolution
│   │       📞 Escalation matrix by issue type
│   │       💬 Incident communication templates
│   │       📋 Post-incident RCA procedures
│   │       🎯 Blameless post-mortem framework
│   │
│   └── reference/                    Reference & troubleshooting
│       └── 01-troubleshooting-guide.md
│           🔍 40+ specific issues with solutions
│           📚 8 major categories (Pod, DB, Redis, Network, Performance, Security, Backup, Integrations)
│           🆘 Emergency debug mode instructions
│           💡 Best practices & optimization tips
│
├── kubernetes/                       ☸️  Kubernetes manifests (11 files)
│   ├── manifests/                    Deployments, services, configs
│   │   ├── keyvault-secret-provider.yaml
│   │   │   🔑 Azure Key Vault CSI provider class
│   │   │   📝 11 secrets mapped to env variables
│   │   │
│   │   ├── rbac-n8n.yaml
│   │   │   👤 ServiceAccount (n8n) + Roles + RoleBindings
│   │   │   🔐 Least-privilege permissions
│   │   │   📝 Minimal: pods, configmaps, jobs, deployments
│   │   │
│   │   ├── pod-disruption-budget.yaml
│   │   │   🛡️  PDB for main (minAvailable: 1) & worker (minAvailable: 1)
│   │   │   📈 HPA: CPU 70%, Memory 80% thresholds
│   │   │   🔄 Auto-scaling with limits
│   │   │
│   │   ├── servicemonitor-n8n.yaml
│   │   │   📊 Prometheus ServiceMonitor configuration
│   │   │   🔍 Scrape targets: n8n, n8n-worker, postgres, redis
│   │   │   ⏱️  Scrape interval: 30 seconds
│   │   │
│   │   ├── prometheus-rules-n8n.yaml
│   │   │   🚨 10 alert rules with severity labels
│   │   │   📈 Pod down, memory, CPU, executions, database, Redis, disk, nodes, crashes
│   │   │
│   │   ├── grafana-dashboard-n8n.yaml
│   │   │   📊 Pre-built Grafana dashboards
│   │   │   📈 10+ panels: pod status, executions, memory, CPU, network, webhooks, database
│   │   │   🎨 JSON dashboard embedded in ConfigMap
│   │   │
│   │   └── alertmanager-config.yaml
│   │       🔔 Alert routing configuration
│   │       📨 Slack/PagerDuty integration
│   │       🎯 Route grouping by severity
│   │       ⏱️  Inhibition rules (critical suppresses warning)
│   │
│   └── policies/                     Security policies
│       ├── kyverno-policies.yaml
│       │   🔒 7 security policies enforced:
│       │   ✓ Non-root containers required
│       │   ✓ Resource limits enforced (CPU, memory)
│       │   ✓ Health probes required (liveness, readiness)
│       │   ✓ Image registry restrictions
│       │   ✓ Privilege escalation prevented
│       │   ✓ Container capabilities dropped
│       │
│       ├── network-policy-deny-all.yaml
│       │   🚫 Default deny-all baseline (ingress + egress)
│       │   ✅ Explicit allow: DNS, internal, HTTPS
│       │   🔐 Zero-trust foundation
│       │
│       ├── network-policy-n8n-main.yaml
│       │   🔌 Main pod ingress from: ingress-controller + workers
│       │   📤 Egress to: DNS, PostgreSQL, Redis, external HTTPS
│       │
│       └── network-policy-n8n-worker.yaml
│           🔌 Worker pod ingress from: main pod only
│           📤 Egress to: DNS, databases, external APIs
│
├── helm-values/                      📊 Helm configuration (1 file)
│   └── production-values-secure.yaml
│       🚀 Complete N8N Helm values (337 lines)
│       🖼️  Image: n8nio/n8n:2.7.4, IfNotPresent pull policy
│       📈 Replicas: 2 main, 3 workers, 2 webhooks
│       🔐 Security context: non-root, fsGroup 1000
│       ⚙️  Resource limits: 2Gi/2000m (main), 1Gi/1500m (worker)
│       🔑 20+ environment variables configured
│       💾 Persistence: Azure file storage, 10Gi size
│       🌐 Ingress: nginx class, certmanager, Let's Encrypt
│       ❤️  Health checks: liveness (30s), readiness (15s)
│       🎯 Pod affinity: anti-affinity spreads across nodes
│       👤 Service account: Azure workload identity annotations
│
└── .github/workflows/                🔄 CI/CD pipelines (2 files)
    ├── azure-pipelines-secure.yml
    │   🔐 6-stage Azure Pipelines:
    │   ① SAST Security Scan (SonarCloud, npm audit, TruffleHog)
    │   ② Build & Push (Docker image, Trivy scan, Helm lint)
    │   ③ Push to ACR (Azure Container Registry)
    │   ④ Deploy Staging (develop branch)
    │   ⑤ Deploy Production (main branch, approval gate)
    │   ⑥ Post-deployment validation
    │
    └── security-scan.yml
        🔒 GitHub Actions security scanning:
        ✓ Dependency checking (npm audit, Safety)
        ✓ SAST scanning (Trivy filesystem, secret scanning)
        ✓ Helm validation & container scanning
        ✓ CodeQL analysis (JavaScript, Python)
        ✓ Build & push with security gates
        📨 Slack notifications to security team
        📋 Compliance report generation
```

---

## 📊 File Count Summary

| Directory                | Type          | Count  | Purpose                               |
| ------------------------ | ------------- | ------ | ------------------------------------- |
| scripts/01-prerequisites | Shell scripts | 4      | Setup & verify 6 prerequisites        |
| scripts/02-deployment    | Shell scripts | 3      | Deploy, validate, orchestrate         |
| scripts/03-operations    | Shell scripts | 5      | Backup, monitoring, restore           |
| docs/deployment          | Markdown      | 1      | Pre-deployment checklist              |
| docs/operations          | Markdown      | 3      | Runbooks, monitoring, incidents       |
| docs/reference           | Markdown      | 1      | Troubleshooting guide                 |
| kubernetes/manifests     | YAML          | 7      | Deployments, configs, monitoring      |
| kubernetes/policies      | YAML          | 4      | Kyverno, network policies             |
| helm-values              | YAML          | 1      | N8N Helm configuration                |
| .github/workflows        | YAML          | 2      | CI/CD pipelines                       |
| Root level               | Markdown      | 3      | README, QUICKSTART, PROJECT-STRUCTURE |
| **TOTAL**                |               | **34** |                                       |

---

## 🔄 Typical Script Execution Flow

### Path 1: Recommended (Safe Step-by-Step)

```
1. bash scripts/01-prerequisites/verify-prerequisites.sh
   └─ Read-only check (1 min)

2. If #1 fails → bash scripts/01-prerequisites/configure-prerequisites.sh
   └─ Interactive setup (5-10 min)

3. bash scripts/02-deployment/deploy.sh deploy
   └─ Deploy N8N + monitoring + backups (10-15 min)

4. bash scripts/02-deployment/validate.sh
   └─ Health check (2-3 min)
```

### Path 2: Fully Automated

```
bash scripts/02-deployment/deploy.sh all
└─ Combines all steps above (20-30 min)
```

### Path 3: Operations Only (Post-Deployment)

```
bash scripts/03-operations/setup-monitoring.sh
bash scripts/03-operations/setup-automated-backups.sh
bash scripts/03-operations/backup-database.sh
```

---

## 🔑 Key file Purposes

### Scripts to Run (In Order)

1. **verify-prerequisites.sh**
   - When: Before starting any deployment
   - Purpose: Check if all 6 prerequisites are already satisfied
   - Time: 1 minute
   - Risk: None (read-only)

2. **configure-prerequisites.sh**
   - When: After verification shows issues
     -Purpose: Setup ConfigMap, secrets, containers, etc.
   - Time: 5-10 minutes
   - Risk: Low (idempotent, skips existing)
   - Input: Interactive prompts for passwords/hostnames

3. **deploy.sh** (Master Orchestrator)
   - When: To deploy N8N with full control
   - Commands:
     - `verify` - Check prerequisites
     - `setup` - Setup prerequisites
     - `deploy` - Deploy N8N
     - `all` - Full pipeline
     - `rollback` - Revert version
     - `status` - Show deployment status

4. **validate.sh**
   - When: After deployment to verify health
   - Purpose: 12-point health check
   - Output: Pass/fail with details

---

## 📖 Documentation to Read (In Order)

### For First-Time Deployment

1. **README.md** (this folder)
   - Overview & quick start

2. **docs/deployment/01-pre-deployment-checklist.md**
   - 12-point verification checklist
   - GO/NO-GO criteria
   - Exact deployment order

3. **scripts/02-deployment/deploy.sh all**
   - Execute full deployment

### During Operations

1. **docs/operations/03-monitoring-operations.md**
   - Dashboard navigation
   - Alert response procedures

2. **docs/operations/04-incident-response.md**
   - P1-P4 incident procedures
   - Escalation matrix
   - RCA procedures

### When Issues Occur

1. **docs/reference/01-troubleshooting-guide.md**
   - Common issues & solutions
   - Debug procedures
   - Performance optimization

2. **docs/operations/02-disaster-recovery.md**
   - Backup verification
   - Recovery procedures
   - Post-recovery validation

---

## 🔑 Key Concepts

### 6 Mandatory Prerequisites

1. **ConfigMap (n8n-config)** - N8N configuration values
2. **Key Vault** - 11 encrypted secrets (passwords, keys)
3. **PostgreSQL** - N8N execution history database
4. **Redis** - Queue backend for job distribution
5. **Storage Account** - Backups + binary data
6. **Ingress Controller** - Load balancer (≥2 replicas)

### Deployment Phases

1. **Prerequisite Verification** - Health check
2. **Prerequisite Setup** - Configure Azure resources
3. **N8N Deployment** - Helm install
4. **Monitoring Setup** - Prometheus + Grafana
5. **Backup Setup** - CronJobs for automated backups
6. **Validation** - 12-point health check

### Security Layers

1. **Network Security** - Zero-trust policies (deny-all + explicit allows)
2. **Pod Security** - Non-root, capabilities dropped
3. **RBAC** - Least-privilege roles
4. **Secrets** - Azure Key Vault integration
5. **Policy Enforcement** - Kyverno policies

---

## 🎯 Navigation Guide

**Want to:**

- ✅ Get started quickly? → `README.md`
- ⚡ 5-min reference? → `QUICKSTART.md`
- 📋 Verify prerequisites? → `scripts/01-prerequisites/verify-prerequisites.sh`
- 🔧 Setup infrastructure? → `scripts/01-prerequisites/configure-prerequisites.sh`
- 🚀 Deploy N8N? → `scripts/02-deployment/deploy.sh all`
- ✔️ Validate deployment? → `scripts/02-deployment/validate.sh`
- 📊 Monitor dashboards? → `docs/operations/03-monitoring-operations.md`
- 🚨 Handle incidents? → `docs/operations/04-incident-response.md`
- 💾 Backup/restore? → `docs/operations/02-disaster-recovery.md`
- 🐛 Troubleshoot issues? → `docs/reference/01-troubleshooting-guide.md`
- 📚 Pre-deployment check? → `docs/deployment/01-pre-deployment-checklist.md`

---

## 📈 Size & Scope

| Metric               | Value                   |
| -------------------- | ----------------------- |
| Total Files          | 34                      |
| Total Lines of Code  | 3,500+                  |
| Scripts              | 12                      |
| Documentation        | 6 guides (~2,500 lines) |
| Kubernetes Manifests | 11 (~800 lines)         |
| Helm Values          | 1 (337 lines)           |
| CI/CD Pipelines      | 2 (~400 lines)          |
| Security Policies    | 7 Kyverno + 3 Network   |
| Monitoring Rules     | 10 alerts               |
| Grafana Dashboards   | 1 (10+ panels)          |

---

## ✅ Everything is Ready

```
✓ Security hardened (Kyverno, RBAC, network policies)
✓ High availability (replicas, PDB, HPA)
✓ Monitoring configured (Prometheus, Grafana, alerts)
✓ Backup & recovery automated (RTO 15 min)
✓ CI/CD security scanning (SAST, container scan)
✓ Operational runbooks (deployment, incidents, troubleshooting)
✓ Full automation (scripts handle 95% of setup)
```

**Start here:** `bash scripts/02-deployment/quick-start.sh`
