# N8N Production - Complete Prerequisites Automation Guide

## Overview

This guide explains how the N8N production package has been **enhanced with complete automation** for all 6 mandatory prerequisites. All scripts are fully integrated and designed to work together.

## 🎯 The 6 Mandatory Prerequisites

| #   | Prerequisite               | Script                  | Status | Automation           |
| --- | -------------------------- | ----------------------- | ------ | -------------------- |
| 1   | **ConfigMap** (n8n-config) | pre-deployment-setup.sh | ✅     | Full auto            |
| 2   | **Key Vault** (11 secrets) | pre-deployment-setup.sh | ✅     | Full auto            |
| 3   | **PostgreSQL** (database)  | pre-deployment-setup.sh | ✅     | Auto verify + create |
| 4   | **Redis** (cache)          | pre-deployment-setup.sh | ✅     | Auto verify          |
| 5   | **Storage** (containers)   | pre-deployment-setup.sh | ✅     | Full auto            |
| 6   | **Ingress** (≥2 replicas)  | pre-deployment-setup.sh | ✅     | Auto verify          |

---

## 📋 Available Scripts

### 1. **pre-deployment-verify.sh** — Read-Only Verification

Checks if all 6 prerequisites are currently satisfied. **No changes made.**

```bash
bash scripts/pre-deployment-verify.sh
```

**What it does:**

- ✓ Verifies Kubernetes ConfigMap exists and has required keys
- ✓ Checks all 11 Key Vault secrets are populated
- ✓ Confirms PostgreSQL server and database exist
- ✓ Confirms Redis cache exists and SSL is enabled
- ✓ Verifies Storage containers exist
- ✓ Checks Ingress controller has ≥2 replicas

**Returns:**

- Exit code `0` if all prerequisites met (GREEN ✓ READY)
- Exit code `1` if any prerequisites missing (RED ✗ ACTION REQUIRED)

**Best for:** Quick sanity check before deployment

---

### 2. **pre-deployment-setup.sh** — Interactive Prerequisites Setup

Configures all 6 prerequisites with interactive prompts.

```bash
bash scripts/pre-deployment-setup.sh [options]
```

**Options:**

- `--resource-group <name>` — Azure resource group (default: n8n-prod-rg)
- `--keyvault <name>` — Key Vault name (default: n8n-prod-vault)
- `--storage-account <name>` — Storage account name (default: n8nprod)
- `--skip-validation` — Skip final validation check
- `--dry-run` — Show what would be done without making changes

**What it does (interactive):**

1. **ConfigMap Creation**
   - Prompts for: N8N hostname, webhook URL, S3 bucket, S3 endpoint
   - Creates Kubernetes namespace if missing
   - Creates or updates ConfigMap n8n-config

2. **Key Vault Secrets**
   - Prompts for: Database password, Redis password, Admin email, Admin password
   - Generates: Encryption key (automatically)
   - Fetches: Storage account key (from Azure)
   - Sets all 11 secrets in Key Vault

3. **PostgreSQL Verification**
   - Confirms server exists
   - Creates database if missing

4. **Redis Verification**
   - Confirms cache exists
   - Verifies SSL is enabled

5. **Storage Setup**
   - Creates containers: `n8n-backups`, `n8n-binary-data`
   - Sets lifecycle policy (auto-delete backups after 35 days)

6. **Ingress Verification**
   - Checks replicas ≥2
   - Suggests scaling if needed

**Example:**

```bash
# Interactive setup with all prompts
bash scripts/pre-deployment-setup.sh

# Specific resource group and vault
bash scripts/pre-deployment-setup.sh \
  --resource-group my-rg \
  --keyvault my-kv \
  --storage-account mystg

# Dry-run to see what would happen
bash scripts/pre-deployment-setup.sh --dry-run
```

---

### 3. **pre-deployment-verify.sh** — Verification Checklist

Detailed verification with pass/fail report.

```bash
bash scripts/pre-deployment-verify.sh
```

**Output example:**

```
✓ Namespace 'n8n' exists
✓ ConfigMap n8n-config exists
  ✓ Key 'n8n-host' present
  ✓ Key 'webhook-url' present
✓ Key Vault 'n8n-prod-vault' exists
✓ Secret 'n8n-encryption-key' exists
✓ Secret 'postgres-admin-password' exists
[... 9 more secrets ...]
✓ PostgreSQL server found: n8n-db-prod
✓ Database 'n8n_production' exists
✓ Redis cache found: n8n-redis-prod
✓ SSL/TLS enabled
✓ Storage account 'n8nprod' exists
✓ Container 'n8n-backups' exists
✓ Container 'n8n-binary-data' exists
✓ Ingress controller has 2 replicas (ready: 2)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Verification Summary:
  Passed:   23
  Failed:   0
  Warnings: 0

✓ ALL PREREQUISITES VERIFIED - READY FOR DEPLOYMENT
```

---

### 4. **quick-start.sh** — Orchestrated Full Deployment

Combines prerequisites → N8N deployment → monitoring → backups → validation.

```bash
bash scripts/quick-start.sh [options]
```

**Options:**

- `--skip-prerequisites` — Assume setup already done
- `--skip-monitoring` — Skip monitoring stack
- `--skip-backups` — Skip backup CronJobs
- `--skip-validation` — Skip validation checks
- `--dry-run` — Show what would be executed

**Execution flow (15-20 minutes):**

1. **Phase 1:** Prerequisites setup (all 6)
2. **Phase 2:** Helm deployment of N8N
3. **Phase 3:** Monitoring stack (Prometheus + Grafana + AlertManager)
4. **Phase 4:** Backup CronJobs
5. **Final:** Validation checks

**Example:**

```bash
# Full deployment from scratch
bash scripts/quick-start.sh

# Skip prerequisites (assume already done)
bash scripts/quick-start.sh --skip-prerequisites

# Skip monitoring to deploy faster
bash scripts/quick-start.sh --skip-monitoring

# Test run without making changes
bash scripts/quick-start.sh --dry-run
```

---

### 5. **deploy-production.sh** — Master Orchestrator

Complete end-to-end deployment automation with multiple commands.

```bash
bash scripts/deploy-production.sh [command] [options]
```

**Commands:**

| Command    | Purpose                             | Time      |
| ---------- | ----------------------------------- | --------- |
| `verify`   | Check prerequisites only            | 1 min     |
| `setup`    | Configure prerequisites only        | 5-10 min  |
| `deploy`   | Deploy N8N only (assume setup done) | 10-15 min |
| `all`      | Complete start-to-finish deployment | 20-30 min |
| `rollback` | Rollback to previous Helm release   | 2-5 min   |
| `status`   | Show current deployment status      | 1 min     |

**Examples:**

```bash
# 1. Verify prerequisites
bash scripts/deploy-production.sh verify

# 2. If verification passes, deploy
bash scripts/deploy-production.sh deploy

# 3. Or do everything at once
bash scripts/deploy-production.sh all

# 4. Skip monitoring to speed up deployment
bash scripts/deploy-production.sh all --skip-monitoring

# 5. Check what's deployed
bash scripts/deploy-production.sh status

# 6. Rollback if needed
bash scripts/deploy-production.sh rollback
```

---

## 🚀 Recommended Deployment Path

### **Path 1: Safe Step-by-Step (Recommended for First Time)**

```bash
# Step 1: Verify prerequisites are ready
bash scripts/deploy-production.sh verify

# Step 2: If verification passes, setup prerequisites
bash scripts/deploy-production.sh setup

# Step 3: Deploy N8N + monitoring + backups
bash scripts/deploy-production.sh deploy

# Step 4: Monitor status
bash scripts/deploy-production.sh status
```

**Benefits:**

- Full control and understanding at each step
- Easy to troubleshoot issues
- Can pause between steps

---

### **Path 2: Full Automation (After First Deployment)**

```bash
# One command deploys everything
bash scripts/deploy-production.sh all
```

**Benefits:**

- Single command, fully automated
- 20-30 minutes end-to-end
- Includes verification, setup, deploy, monitoring, backups, validation

---

### **Path 3: Quick Deployment (Prerequisites Already Exist)**

```bash
# If infrastructure already configured from previous deployment
bash scripts/quick-start.sh --skip-prerequisites
```

**Benefits:**

- Fastest path: 10-15 minutes
- Assumes ConfigMap, secrets, databases already exist
- Good for redeployment or disaster recovery

---

## 📊 Automation Coverage by Prerequisite

### 1. **ConfigMap (n8n-config)** ✅ 100% Automated

- **Automated:** ✓ Creation, key validation, updates
- **Interactive:** Prompts for: n8n-host, webhook-url, s3-bucket, s3-endpoint
- **Idempotent:** Safe to re-run, skips if exists

### 2. **Key Vault Secrets (11 total)** ✅ 100% Automated

- **Automated:** ✓ Creates all 11 secrets
- **Interactive:** Prompts for passwords + admin credentials
- **Generated:** Encryption key (OpenSSL)
- **Fetched:** Storage account key (from Azure)
- **Idempotent:** Skips existing secrets

### 3. **PostgreSQL Database** ✅ 80% Automated

- **Automated:** ✓ Verifies server exists, creates DB if missing
- **Manual:** PostgreSQL server must already exist in Azure
- **Why:** Server creation handles networking, backups, HA settings

### 4. **Redis Cache** ✅ 80% Automated

- **Automated:** ✓ Verifies exists, checks SSL enabled
- **Manual:** Redis instance must already exist in Azure
- **Why:** Cache creation handles HA, replication, clustering

### 5. **Storage Account & Containers** ✅ 100% Automated

- **Automated:** ✓ Creates containers n8n-backups, n8n-binary-data
- **Automated:** ✓ Sets lifecycle policy (delete backups ≥35 days)
- **Automated:** ✓ Fetches storage account key from Azure
- **Idempotent:** Skips if containers exist

### 6. **Ingress Controller** ✅ 90% Automated

- **Automated:** ✓ Verifies exists with ≥2 replicas
- **Manual:** Installation (first time only)
- **Suggested:** helm install ingress-nginx ingress-nginx/ingress-nginx -n ingress-nginx

---

## 🔑 What Gets Automated vs. What You Provide

### **Your Responsibility (Before Running Scripts)**

Must exist in Azure before automation:

- [ ] PostgreSQL server (admin credentials)
- [ ] Redis cache instance
- [ ] Storage account (basic)
- [ ] Ingress controller (or will install)

Create these via Azure portal or Azure CLI:

```bash
# Create PostgreSQL
az postgres server create -g my-rg -n n8n-db-prod \
  -u n8nadmin -p '<password>' --sku-name B_Gen5_1

# Create Redis
az redis create -g my-rg -n n8n-redis-prod \
  --sku Basic --vm-size c0 --enable-non-ssl-port false

# Create Storage Account
az storage account create -g my-rg -n n8nprod \
  --sku Standard_LRS
```

### **What Scripts Automate**

Everything else:

- ✅ ConfigMap creation (with values you provide)
- ✅ All 11 Key Vault secrets (with values you provide)
- ✅ Database creation (in existing server)
- ✅ Storage containers (n8n-backups, n8n-binary-data)
- ✅ Lifecycle policies (auto-delete old backups)
- ✅ N8N Helm deployment
- ✅ Monitoring stack installation
- ✅ Backup CronJobs
- ✅ Comprehensive validation

---

## 📈 Typical Timeline

| Step                    | Script                   | Duration      | Manual?             |
| ----------------------- | ------------------------ | ------------- | ------------------- |
| Verify Prerequisites    | pre-deployment-verify.sh | 1 min         | No                  |
| Configure Prerequisites | pre-deployment-setup.sh  | 5-10 min      | Interactive prompts |
| Deploy N8N              | Helm                     | 5-10 min      | No                  |
| Deploy Monitoring       | setup-monitoring.sh      | 3-5 min       | No                  |
| Setup Backups           | setup-backup-cron.sh     | 2-3 min       | No                  |
| Validate Deployment     | validate-deployment.sh   | 2-3 min       | No                  |
| **TOTAL**               |                          | **20-30 min** | **Minimal**         |

---

## 🔍 Verification Examples

### Example 1: Everything is ready ✓

```bash
$ bash scripts/pre-deployment-verify.sh

✓ Namespace 'n8n' exists
✓ ConfigMap n8n-config exists
  ✓ Key 'n8n-host' present
✓ Key Vault 'n8n-prod-vault' exists
✓ Secret 'n8n-encryption-key' exists
[... all checks pass ...]

✓ ALL PREREQUISITES VERIFIED - READY FOR DEPLOYMENT
```

→ **Action:** Run `deploy-production.sh deploy`

### Example 2: Prerequisites not set up yet ✗

```bash
$ bash scripts/pre-deployment-verify.sh

✗ Namespace 'n8n' does not exist
✗ ConfigMap n8n-config not found
✗ Key Vault 'n8n-prod-vault' not found
[... multiple failures ...]

✗ ONE OR MORE PREREQUISITES MISSING - FIX ISSUES BEFORE DEPLOYMENT
```

→ **Action:** Run `deploy-production.sh setup` to fix

---

## 🛠️ Troubleshooting

### "ConfigMap not found"

```bash
bash scripts/pre-deployment-setup.sh
# Follow prompts to create ConfigMap
```

### "Key Vault secrets invalid"

```bash
# Re-run setup to populate/update secrets
bash scripts/pre-deployment-setup.sh

# Or manually verify in Azure Portal
az keyvault secret list --vault-name n8n-prod-vault
```

### "PostgreSQL database doesn't exist"

```bash
# Setup script will create it automatically
bash scripts/pre-deployment-setup.sh

# Or manually create
az postgres db create -g my-rg -s n8n-db-prod -n n8n_production
```

### "Storage containers not found"

```bash
# Setup script creates automatically
bash scripts/pre-deployment-setup.sh

# Or manually create
STORAGE_KEY=$(az storage account keys list -g my-rg -n n8nprod --query '[0].value' -o tsv)
az storage container create --account-name n8nprod --name n8n-backups --account-key "$STORAGE_KEY"
az storage container create --account-name n8nprod --name n8n-binary-data --account-key "$STORAGE_KEY"
```

### "Ingress controller not found"

```bash
# Install ingress-nginx
helm install ingress-nginx ingress-nginx/ingress-nginx \
  -n ingress-nginx --create-namespace

# Or verify existing
kubectl get deployment -n ingress-nginx
```

---

## 📝 Environment Variables

Scripts support these environment variables (override defaults):

```bash
# Azure resources
export RESOURCE_GROUP="my-rg"
export KEYVAULT_NAME="my-kv"
export STORAGE_ACCOUNT="mystg"
export DB_HOST="my-db.postgres.database.azure.com"
export REDIS_HOST="my-redis.redis.cache.windows.net"

# N8N configuration
export N8N_HOST="n8n.example.com"
export WEBHOOK_URL="https://n8n.example.com/webhook"
export S3_BUCKET="n8n-binary-data"
export S3_ENDPOINT="https://mystg.blob.core.windows.net"

# Credentials (only set if not interactive)
export DB_PASSWORD="your-db-password"
export REDIS_PASSWORD="your-redis-password"
export ADMIN_EMAIL="admin@example.com"
export ADMIN_PASSWORD="your-admin-password"

# Then run
bash scripts/pre-deployment-setup.sh
```

---

## 🎯 Summary

| Use Case                 | Command                               | Time      |
| ------------------------ | ------------------------------------- | --------- |
| Check if ready           | `deploy-production.sh verify`         | 1 min     |
| First deployment         | `deploy-production.sh all`            | 20-30 min |
| Redeploy (setup exists)  | `quick-start.sh --skip-prerequisites` | 10-15 min |
| Just deploy (full setup) | `deploy-production.sh deploy`         | 10-15 min |
| Check status             | `deploy-production.sh status`         | 1 min     |
| Rollback if issues       | `deploy-production.sh rollback`       | 5 min     |

---

## ✅ What's Next?

After successful deployment:

1. Review monitoring dashboards (Grafana): `kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80`
2. Check N8N UI: `kubectl port-forward -n n8n svc/n8n 5678:5678` → http://localhost:5678
3. Review operational guides: `docs/09-monitoring-operations.md`
4. Test disaster recovery: `docs/08-disaster-recovery-runbook.md`
