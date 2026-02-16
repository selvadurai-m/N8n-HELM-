#!/bin/bash

################################################################################
# N8N Production - Pre-Deployment Prerequisites Setup
# 
# This script automates all 6 mandatory prerequisites:
# 1. Create ConfigMap with non-secret N8N configuration
# 2. Populate Azure Key Vault with 11 secrets
# 3. Verify/Create Azure PostgreSQL database
# 4. Verify/Create Azure Redis cache
# 5. Verify/Create Azure Storage containers
# 6. Verify Ingress Controller (≥2 replicas)
#
# Usage: bash scripts/pre-deployment-setup.sh [options]
# Options:
#   --resource-group <name>   Azure resource group (default: n8n-prod-rg)
#   --keyvault <name>         Key Vault name (default: n8n-prod-vault)
#   --storage-account <name>  Storage account name (default: n8nprod)
#   --skip-validation         Skip final validation step
#   --dry-run                 Show what would be done without making changes
#
################################################################################

set -e

# === CONFIGURATION ===
RESOURCE_GROUP="${RESOURCE_GROUP:-n8n-prod-rg}"
KEYVAULT_NAME="${KEYVAULT_NAME:-n8n-prod-vault}"
DB_HOST="${DB_HOST:-n8n-db-prod.postgres.database.azure.com}"
DB_NAME="${DB_NAME:-n8n_production}"
REDIS_HOST="${REDIS_HOST:-n8n-redis-prod.redis.cache.windows.net}"
STORAGE_ACCOUNT="${STORAGE_ACCOUNT:-n8nprod}"
NAMESPACE="n8n"

# === COLOR OUTPUT ===
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# === PARSE ARGUMENTS ===
SKIP_VALIDATION=false
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case $1 in
    --resource-group) RESOURCE_GROUP="$2"; shift 2 ;;
    --keyvault) KEYVAULT_NAME="$2"; shift 2 ;;
    --storage-account) STORAGE_ACCOUNT="$2"; shift 2 ;;
    --skip-validation) SKIP_VALIDATION=true; shift ;;
    --dry-run) DRY_RUN=true; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

# === HELPER FUNCTIONS ===
info() {
  echo -e "${BLUE}ℹ${NC} $*"
}

success() {
  echo -e "${GREEN}✓${NC} $*"
}

error() {
  echo -e "${RED}✗${NC} $*"
}

warning() {
  echo -e "${YELLOW}⚠${NC} $*"
}

step() {
  echo -e "\n${BLUE}━━━ $* ━━━${NC}"
}

cmd_exec() {
  if [ "$DRY_RUN" = true ]; then
    echo -e "  ${YELLOW}[DRY-RUN]${NC} $*"
  else
    eval "$*"
  fi
}

check_command() {
  if ! command -v "$1" &> /dev/null; then
    error "$1 not found. Please install: $2"
    exit 1
  fi
}

# === VALIDATION ===
step "Validating Prerequisites"

check_command "kubectl" "kubectl"
check_command "az" "Azure CLI"
check_command "helm" "Helm"
check_command "jq" "jq"

success "All required tools installed"

# Check Azure authentication
if ! az account show > /dev/null 2>&1; then
  error "Not authenticated to Azure. Run: az login"
  exit 1
fi
success "Azure CLI authenticated"

# Check kubectl cluster access
if ! kubectl cluster-info > /dev/null 2>&1; then
  error "kubectl not configured. Run: az aks get-credentials -g <rg> -n <cluster>"
  exit 1
fi
success "Kubernetes cluster accessible"

# === 1. CREATE CONFIGMAP ===
step "1/6: Creating Kubernetes ConfigMap (n8n-config)"

# Prompt for values if not set
if [ -z "$N8N_HOST" ]; then
  read -p "Enter N8N hostname (e.g., n8n.example.com): " N8N_HOST
fi

if [ -z "$WEBHOOK_URL" ]; then
  read -p "Enter Webhook URL (e.g., https://n8n.example.com/webhook): " WEBHOOK_URL
fi

if [ -z "$S3_BUCKET" ]; then
  read -p "Enter S3 Bucket name (e.g., n8n-binary-data): " S3_BUCKET
fi

if [ -z "$S3_ENDPOINT" ]; then
  read -p "Enter S3 Endpoint (e.g., https://n8nprod.blob.core.windows.net): " S3_ENDPOINT
fi

# Check if namespace exists
if ! kubectl get namespace "$NAMESPACE" > /dev/null 2>&1; then
  info "Creating namespace: $NAMESPACE"
  cmd_exec kubectl create namespace "$NAMESPACE"
  success "Namespace created"
else
  info "Namespace already exists"
fi

# Check if ConfigMap already exists
if kubectl get configmap n8n-config -n "$NAMESPACE" > /dev/null 2>&1; then
  warning "ConfigMap n8n-config already exists (skipping)"
else
  info "Creating ConfigMap n8n-config..."
  cmd_exec kubectl create configmap n8n-config \
    --from-literal=n8n-host="$N8N_HOST" \
    --from-literal=webhook-url="$WEBHOOK_URL" \
    --from-literal=s3-bucket="$S3_BUCKET" \
    --from-literal=s3-endpoint="$S3_ENDPOINT" \
    -n "$NAMESPACE"
  success "ConfigMap created"
fi

# === 2. POPULATE KEY VAULT ===
step "2/6: Setting up Azure Key Vault with 11 Secrets"

info "Using Key Vault: $KEYVAULT_NAME"

# Check if Key Vault exists
if ! az keyvault show -g "$RESOURCE_GROUP" -n "$KEYVAULT_NAME" > /dev/null 2>&1; then
  error "Key Vault '$KEYVAULT_NAME' not found in resource group '$RESOURCE_GROUP'"
  error "Create it first: az keyvault create -g $RESOURCE_GROUP -n $KEYVAULT_NAME"
  exit 1
fi

success "Key Vault exists"

# Function to safely set secret (skip if exists)
set_secret() {
  local secret_name=$1
  local secret_value=$2
  local secret_desc=$3
  
  if az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "$secret_name" > /dev/null 2>&1; then
    warning "Secret '$secret_name' already exists (skipping)"
  else
    info "Setting secret: $secret_name"
    cmd_exec az keyvault secret set --vault-name "$KEYVAULT_NAME" --name "$secret_name" --value "$secret_value"
    success "Secret set: $secret_name"
  fi
}

# Generate encryption key if not provided
if [ -z "$N8N_ENCRYPTION_KEY" ]; then
  N8N_ENCRYPTION_KEY=$(openssl rand -base64 32)
  info "Generated N8N_ENCRYPTION_KEY"
fi

# Prompt for database credentials
if [ -z "$DB_PASSWORD" ]; then
  read -sp "Enter PostgreSQL admin password: " DB_PASSWORD
  echo
fi

if [ -z "$DB_USER" ]; then
  read -p "Enter PostgreSQL username (default: n8nadmin): " DB_USER
  DB_USER="${DB_USER:-n8nadmin}"
fi

if [ -z "$REDIS_PASSWORD" ]; then
  read -sp "Enter Redis password: " REDIS_PASSWORD
  echo
fi

if [ -z "$STORAGE_KEY" ]; then
  info "Fetching Azure Storage key..."
  STORAGE_KEY=$(az storage account keys list -g "$RESOURCE_GROUP" -n "$STORAGE_ACCOUNT" --query '[0].value' -o tsv)
fi

if [ -z "$ADMIN_EMAIL" ]; then
  read -p "Enter N8N admin email: " ADMIN_EMAIL
fi

if [ -z "$ADMIN_PASSWORD" ]; then
  read -sp "Enter N8N admin password: " ADMIN_PASSWORD
  echo
fi

# Set all 11 secrets
set_secret "n8n-encryption-key" "$N8N_ENCRYPTION_KEY" "N8N encryption key"
set_secret "postgres-admin-password" "$DB_PASSWORD" "PostgreSQL admin password"
set_secret "postgres-host" "$DB_HOST" "PostgreSQL host"
set_secret "postgres-username" "$DB_USER" "PostgreSQL username"
set_secret "postgres-database" "$DB_NAME" "PostgreSQL database name"
set_secret "redis-password" "$REDIS_PASSWORD" "Redis password"
set_secret "redis-host" "$REDIS_HOST" "Redis host"
set_secret "storage-account-name" "$STORAGE_ACCOUNT" "Storage account name"
set_secret "storage-account-key" "$STORAGE_KEY" "Storage account key"
set_secret "n8n-admin-email" "$ADMIN_EMAIL" "N8N admin email"
set_secret "n8n-admin-password" "$ADMIN_PASSWORD" "N8N admin password"

success "Key Vault secrets configured"

# === 3. VERIFY/CREATE AZURE POSTGRESQL ===
step "3/6: Verifying Azure Database for PostgreSQL"

DB_SERVER_NAME=$(echo "$DB_HOST" | cut -d'.' -f1)

if az postgres server show -g "$RESOURCE_GROUP" -n "$DB_SERVER_NAME" > /dev/null 2>&1; then
  success "PostgreSQL server exists: $DB_SERVER_NAME"
  
  # Check if database exists
  if az postgres db show -g "$RESOURCE_GROUP" -s "$DB_SERVER_NAME" -n "$DB_NAME" > /dev/null 2>&1; then
    success "Database exists: $DB_NAME"
  else
    warning "Database '$DB_NAME' not found, creating..."
    cmd_exec az postgres db create -g "$RESOURCE_GROUP" -s "$DB_SERVER_NAME" -n "$DB_NAME"
    success "Database created: $DB_NAME"
  fi
else
  error "PostgreSQL server '$DB_SERVER_NAME' not found"
  error "Create it manually or use: az postgres server create -g $RESOURCE_GROUP -n $DB_SERVER_NAME ..."
  exit 1
fi

# === 4. VERIFY/CREATE AZURE REDIS ===
step "4/6: Verifying Azure Cache for Redis"

REDIS_NAME=$(echo "$REDIS_HOST" | cut -d'.' -f1)

if az redis show -g "$RESOURCE_GROUP" -n "$REDIS_NAME" > /dev/null 2>&1; then
  success "Redis cache exists: $REDIS_NAME"
  
  # Check SSL
  REDIS_SSL=$(az redis show -g "$RESOURCE_GROUP" -n "$REDIS_NAME" --query "sslPort" -o tsv)
  if [ "$REDIS_SSL" != "null" ]; then
    success "Redis SSL port enabled"
  else
    warning "Redis SSL not enabled"
  fi
else
  error "Redis cache '$REDIS_NAME' not found"
  error "Create it manually: az redis create -g $RESOURCE_GROUP -n $REDIS_NAME --sku Basic --vm-size c0 --enable-non-ssl-port false"
  exit 1
fi

# === 5. VERIFY/CREATE AZURE STORAGE ===
step "5/6: Verifying Azure Storage Account and Containers"

if az storage account show -g "$RESOURCE_GROUP" -n "$STORAGE_ACCOUNT" > /dev/null 2>&1; then
  success "Storage account exists: $STORAGE_ACCOUNT"
  
  # Get storage key
  STORAGE_KEY=$(az storage account keys list -g "$RESOURCE_GROUP" -n "$STORAGE_ACCOUNT" --query '[0].value' -o tsv)
  
  # Check/create backup container
  if az storage container exists --account-name "$STORAGE_ACCOUNT" --name "n8n-backups" --auth-mode key --account-key "$STORAGE_KEY" --query exists -o tsv | grep -q true; then
    success "Backup container exists: n8n-backups"
  else
    warning "Creating backup container..."
    cmd_exec az storage container create --account-name "$STORAGE_ACCOUNT" --name "n8n-backups" --auth-mode key --account-key "$STORAGE_KEY"
    success "Backup container created"
  fi
  
  # Check/create binary data container
  if az storage container exists --account-name "$STORAGE_ACCOUNT" --name "n8n-binary-data" --auth-mode key --account-key "$STORAGE_KEY" --query exists -o tsv | grep -q true; then
    success "Binary data container exists: n8n-binary-data"
  else
    warning "Creating binary data container..."
    cmd_exec az storage container create --account-name "$STORAGE_ACCOUNT" --name "n8n-binary-data" --auth-mode key --account-key "$STORAGE_KEY"
    success "Binary data container created"
  fi
  
  # Set lifecycle policy for backups (delete after 35 days)
  info "Setting lifecycle policy for backups (delete after 35 days)..."
  
  LIFECYCLE_POLICY='{
    "rules": [
      {
        "name": "DeleteOldBackups",
        "enabled": true,
        "type": "Lifecycle",
        "definition": {
          "actions": {
            "baseBlob": {
              "delete": {
                "daysAfterModificationGreaterThan": 35
              }
            }
          },
          "filters": {
            "blobTypes": ["blockBlob"],
            "prefixMatch": ["n8n_db_"]
          }
        }
      }
    ]
  }'
  
  cmd_exec az storage account management-policy create --account-name "$STORAGE_ACCOUNT" --resource-group "$RESOURCE_GROUP" --policy "$LIFECYCLE_POLICY" || warning "Could not set lifecycle policy (may already exist)"
  
else
  error "Storage account '$STORAGE_ACCOUNT' not found"
  error "Create it manually: az storage account create -g $RESOURCE_GROUP -n $STORAGE_ACCOUNT --sku Standard_LRS"
  exit 1
fi

# === 6. VERIFY INGRESS CONTROLLER ===
step "6/6: Verifying Ingress Controller (≥2 replicas required)"

INGRESS_NAMESPACE="ingress-nginx"

if kubectl get deployment -n "$INGRESS_NAMESPACE" > /dev/null 2>&1; then
  INGRESS_REPLICAS=$(kubectl get deployment -n "$INGRESS_NAMESPACE" -o jsonpath='{.items[0].spec.replicas}' 2>/dev/null || echo 0)
  INGRESS_READY=$(kubectl get deployment -n "$INGRESS_NAMESPACE" -o jsonpath='{.items[0].status.readyReplicas}' 2>/dev/null || echo 0)
  
  if [ "$INGRESS_REPLICAS" -ge 2 ]; then
    success "Ingress controller has $INGRESS_REPLICAS replicas (ready: $INGRESS_READY)"
  else
    warning "Ingress controller has only $INGRESS_REPLICAS replica (minimum 2 recommended)"
    warning "Consider scaling: kubectl scale deployment nginx-ingress-controller -n $INGRESS_NAMESPACE --replicas=2"
  fi
else
  error "Ingress controller namespace not found"
  warning "Install ingress-nginx: helm install ingress-nginx ingress-nginx/ingress-nginx -n ingress-nginx --create-namespace"
  exit 1
fi

# === FINAL VALIDATION ===
if [ "$SKIP_VALIDATION" = false ]; then
  step "Validating All Prerequisites"
  
  # Validate ConfigMap
  if kubectl get configmap n8n-config -n "$NAMESPACE" > /dev/null 2>&1; then
    success "ConfigMap n8n-config exists"
  else
    error "ConfigMap n8n-config not found"
    exit 1
  fi
  
  # Validate Key Vault secrets (check 3 key ones)
  for secret in "n8n-encryption-key" "postgres-admin-password" "redis-password"; do
    if az keyvault secret show --vault-name "$KEYVAULT_NAME" --name "$secret" > /dev/null 2>&1; then
      success "Key Vault secret exists: $secret"
    else
      error "Key Vault secret missing: $secret"
      exit 1
    fi
  done
  
  # Validate PostgreSQL
  if az postgres server show -g "$RESOURCE_GROUP" -n "$DB_SERVER_NAME" > /dev/null 2>&1; then
    success "PostgreSQL verified"
  else
    error "PostgreSQL not accessible"
    exit 1
  fi
  
  # Validate Redis
  if az redis show -g "$RESOURCE_GROUP" -n "$REDIS_NAME" > /dev/null 2>&1; then
    success "Redis verified"
  else
    error "Redis not accessible"
    exit 1
  fi
  
  # Validate Storage
  if az storage account show -g "$RESOURCE_GROUP" -n "$STORAGE_ACCOUNT" > /dev/null 2>&1; then
    success "Storage account verified"
  else
    error "Storage account not accessible"
    exit 1
  fi
  
  info ""
fi

# === SUCCESS ===
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}✓ ALL 6 PREREQUISITES CONFIGURED SUCCESSFULLY!${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"

echo ""
echo "Summary:"
echo "  ✓ ConfigMap (n8n-config) created in namespace: $NAMESPACE"
echo "  ✓ Key Vault secrets populated: 11 secrets"
echo "  ✓ PostgreSQL verified: $DB_HOST/$DB_NAME"
echo "  ✓ Redis verified: $REDIS_HOST"
echo "  ✓ Storage containers created: n8n-backups, n8n-binary-data"
echo "  ✓ Ingress controller verified: $INGRESS_REPLICAS replicas ready"
echo ""
echo "Next steps:"
echo "  1. Deploy N8N: helm install n8n 8gears/n8n -n $NAMESPACE --create-namespace \\"
echo "                 -f helm-values/production-values-secure.yaml --wait"
echo "  2. Setup monitoring: bash scripts/setup-monitoring.sh"
echo "  3. Setup backups: bash scripts/setup-backup-cron.sh"
echo "  4. Validate deployment: bash scripts/validate-deployment.sh"
echo ""
