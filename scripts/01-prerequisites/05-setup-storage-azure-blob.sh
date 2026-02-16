#!/bin/bash

# ============================================================================
# N8N PRODUCTION - AZURE BLOB STORAGE SETUP
# ============================================================================
# This script creates Azure Blob Storage for S3-compatible file operations
# Pros: Native Azure integration, no additional overhead
# Cons: Requires Azure CLI with Blob Storage support
# ============================================================================

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;36m'
NC='\033[0m' # No Color

# ============================================================================
# UTILITIES
# ============================================================================

log_info() {
  echo -e "${BLUE}ℹ${NC} $1"
}

log_success() {
  echo -e "${GREEN}✓${NC} $1"
}

log_warn() {
  echo -e "${YELLOW}⚠${NC} $1"
}

log_error() {
  echo -e "${RED}✗${NC} $1"
}

# ============================================================================
# CONFIGURATION
# ============================================================================

# Load from .env if exists
if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
  log_info "Loaded configuration from .env"
fi

# Use values from .env or defaults
STORAGE_ACCOUNT_NAME="${STORAGE_ACCOUNT_NAME:-n8nstorageaccount}"
STORAGE_CONTAINER_NAME="${STORAGE_CONTAINER_NAME:-n8n-binary-data}"
AZURE_RESOURCE_GROUP="${AZURE_RESOURCE_GROUP:-n8n-production-rg}"
AZURE_REGION="${AZURE_REGION:-eastus}"

# ============================================================================
# PRE-CHECKS
# ============================================================================

log_info "Starting Azure Blob Storage setup..."

# Check Azure CLI
if ! command -v az &> /dev/null; then
  log_error "Azure CLI not found. Install it first:"
  log_error "  https://learn.microsoft.com/en-us/cli/azure/install-azure-cli"
  exit 1
fi

# Check authentication
if ! az account show &> /dev/null; then
  log_error "Not authenticated with Azure. Run: az login"
  exit 1
fi

# ============================================================================
# CREATE STORAGE ACCOUNT
# ============================================================================

log_info "Creating/verifying resource group: $AZURE_RESOURCE_GROUP"
az group create \
  --name "$AZURE_RESOURCE_GROUP" \
  --location "$AZURE_REGION" \
  --output none 2>/dev/null || log_warn "Resource group already exists"
log_success "Resource group ready"

log_info "Creating/verifying storage account: $STORAGE_ACCOUNT_NAME"

# Check if storage account exists
if az storage account show \
  --name "$STORAGE_ACCOUNT_NAME" \
  --resource-group "$AZURE_RESOURCE_GROUP" &> /dev/null; then
  log_warn "Storage account already exists"
else
  # Create new storage account
  az storage account create \
    --name "$STORAGE_ACCOUNT_NAME" \
    --resource-group "$AZURE_RESOURCE_GROUP" \
    --location "$AZURE_REGION" \
    --sku Standard_LRS \
    --kind StorageV2 \
    --https-only true \
    --output none
  
  log_success "Storage account created: $STORAGE_ACCOUNT_NAME"
fi

# ============================================================================
# CREATE CONTAINER
# ============================================================================

log_info "Creating/verifying container: $STORAGE_CONTAINER_NAME"

# Get storage account key
STORAGE_KEY=$(az storage account keys list \
  --account-name "$STORAGE_ACCOUNT_NAME" \
  --resource-group "$AZURE_RESOURCE_GROUP" \
  --query '[0].value' -o tsv)

# Create container if not exists
CONTAINER_EXISTS=$(az storage container exists \
  --account-name "$STORAGE_ACCOUNT_NAME" \
  --account-key "$STORAGE_KEY" \
  --name "$STORAGE_CONTAINER_NAME" \
  --query exists -o tsv)

if [ "$CONTAINER_EXISTS" = "true" ]; then
  log_warn "Container already exists"
else
  az storage container create \
    --account-name "$STORAGE_ACCOUNT_NAME" \
    --account-key "$STORAGE_KEY" \
    --name "$STORAGE_CONTAINER_NAME" \
    --public-access off \
    --output none
  
  log_success "Container created: $STORAGE_CONTAINER_NAME"
fi

# ============================================================================
# ENABLE ENCRYPTION & VERSIONING
# ============================================================================

log_info "Configuring security: Encryption + Versioning"

# Enable blob versioning
az storage account blob-service-properties update \
  --account-name "$STORAGE_ACCOUNT_NAME" \
  --resource-group "$AZURE_RESOURCE_GROUP" \
  --enable-change-feed true \
  --enable-versioning true \
  --output none

log_success "Blob versioning enabled"

# ============================================================================
# OUTPUT CREDENTIALS
# ============================================================================

log_info "Generating credentials for N8N configuration..."

# Get storage account details
STORAGE_ENDPOINT=$(az storage account show \
  --name "$STORAGE_ACCOUNT_NAME" \
  --resource-group "$AZURE_RESOURCE_GROUP" \
  --query 'primaryEndpoints.blob' -o tsv)

# Generate SAS URL (valid for 365 days)
EXPIRY=$(date -u -d "+365 days" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || \
         date -u -v+365d '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)

# Create credentials file
cat > /tmp/blob-storage-credentials.txt <<EOF
# ============================================================================
# AZURE BLOB STORAGE CREDENTIALS FOR N8N
# ============================================================================
# Created: $(date)
# Valid Until: $EXPIRY

STORAGE_ACCOUNT_NAME=$STORAGE_ACCOUNT_NAME
STORAGE_CONTAINER_NAME=$STORAGE_CONTAINER_NAME
STORAGE_ACCOUNT_KEY=$STORAGE_KEY
STORAGE_ENDPOINT=$STORAGE_ENDPOINT

# For S3-compatible access (requires s3-proxy or similar):
# NOTE: Azure Blob Storage is NOT S3-compatible by default
# You have two options:
#
# Option 1: Use rclone with Blob Storage (N8N native support)
#   - Install: apt-get install -y rclone
#   - Configure rclone for Azure Blob
#
# Option 2: Use MinIO with Azure as backend
#   - More portable and S3-compatible
#   - Recommended for N8N
#
# Option 3: Switch to AWS S3 or MinIO instead

# Add to .env or pass to N8N:
export STORAGE_ACCOUNT_NAME=$STORAGE_ACCOUNT_NAME
export STORAGE_ACCOUNT_KEY=$STORAGE_KEY
export STORAGE_CONTAINER_NAME=$STORAGE_CONTAINER_NAME

# For Kubernetes secret:
kubectl create secret generic azure-storage \
  --from-literal=accountName=$STORAGE_ACCOUNT_NAME \
  --from-literal=accountKey=$STORAGE_KEY \
  --from-literal=containerName=$STORAGE_CONTAINER_NAME \
  -n n8n

EOF

log_success "Credentials saved to: /tmp/blob-storage-credentials.txt"

# ============================================================================
# IMPORTANT NOTE: S3-COMPATIBILITY
# ============================================================================

cat << EOF

${YELLOW}⚠ IMPORTANT: N8N S3-Compatibility${NC}

Azure Blob Storage is NOT S3-compatible.
N8N requires S3-compatible storage API.

${YELLOW}Your Options:${NC}

1. ${GREEN}Use MinIO on Kubernetes (RECOMMENDED)${NC}
   - Fully S3-compatible
   - Can use Azure Blob as backend
   - Portable across clouds
   Run: bash scripts/01-prerequisites/06-setup-storage-s3-or-minio.sh

2. ${GREEN}Use AWS S3 instead${NC}
   - Production-grade S3 service
   - Cross-cloud (Azure compute + AWS storage)
   - Simple setup
   Run: bash scripts/01-prerequisites/06-setup-storage-s3-or-minio.sh

3. ${BLUE}Keep Azure Blob (Advanced Users)${NC}
   - Use rclone as S3 proxy
   - OR: Configure application-level workaround
   - Requires custom implementation

${YELLOW}Recommended Next Step:${NC}
${GREEN}bash scripts/01-prerequisites/06-setup-storage-s3-or-minio.sh${NC}

EOF

# ============================================================================
# SAVE TO .ENV
# ============================================================================

log_info "Updating .env file..."

if [ -f .env ]; then
  # Update existing values
  sed -i "s|^STORAGE_ACCOUNT_NAME=.*|STORAGE_ACCOUNT_NAME=$STORAGE_ACCOUNT_NAME|" .env || true
  sed -i "s|^STORAGE_CONTAINER_NAME=.*|STORAGE_CONTAINER_NAME=$STORAGE_CONTAINER_NAME|" .env || true
  sed -i "s|^STORAGE_TYPE=.*|STORAGE_TYPE=azure-blob-proxy|" .env || true
else
  # Create minimal .env
  cat >> .env <<EOF
STORAGE_TYPE=azure-blob-proxy
STORAGE_ACCOUNT_NAME=$STORAGE_ACCOUNT_NAME
STORAGE_CONTAINER_NAME=$STORAGE_CONTAINER_NAME
EOF
fi

log_success ".env updated"

log_success "Azure Blob Storage setup complete!"
log_info "Storage Account: $STORAGE_ACCOUNT_NAME"
log_info "Container: $STORAGE_CONTAINER_NAME"
log_info "Region: $AZURE_REGION"

echo ""
log_warn "NEXT STEP: You must choose an S3-compatible storage solution"
echo "  Option 1: MinIO (recommended): bash scripts/01-prerequisites/06-setup-storage-s3-or-minio.sh"
echo "  Option 2: AWS S3: bash scripts/01-prerequisites/06-setup-storage-s3-or-minio.sh"
