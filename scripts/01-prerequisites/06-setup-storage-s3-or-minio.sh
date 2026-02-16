#!/bin/bash

# ============================================================================
# N8N PRODUCTION - S3 STORAGE SETUP (MinIO or AWS S3)
# ============================================================================
# This script sets up S3-compatible storage for N8N
# Options:
#   1. MinIO on Kubernetes (built into your cluster)
#   2. AWS S3 (production-grade, requires AWS account)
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

prompt() {
  local prompt_msg="$1"
  local default="${2:-}"
  local response
  
  if [ -z "$default" ]; then
    read -p "$(echo -e ${BLUE}?)$(echo -e ${NC}) $prompt_msg: " response
  else
    read -p "$(echo -e ${BLUE}?)$(echo -e ${NC}) $prompt_msg [$default]: " response
    response="${response:-$default}"
  fi
  echo "$response"
}

# ============================================================================
# CONFIGURATION
# ============================================================================

if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
  log_info "Loaded configuration from .env"
fi

# Ask user which option
echo ""
echo -e "${BLUE}S3-Compatible Storage Options:${NC}"
echo "1) MinIO on Kubernetes (RECOMMENDED)"
echo "   - Built into your cluster"
echo "   - No extra cost"
echo "   - Fully S3-compatible"
echo "   - Can scale across Azure"
echo ""
echo "2) AWS S3 (Production-Grade)"
echo "   - AWS-managed service"
echo "   - 11 nines durability"
echo "   - Cross-cloud (Azure + AWS)"
echo "   - Additional cost (~$20-50/month)"
echo ""

CHOICE=$(prompt "Which option? (1 or 2)" "1")

# ============================================================================
# OPTION 1: MinIO ON KUBERNETES
# ============================================================================

if [ "$CHOICE" = "1" ]; then
  
  log_info "Setting up MinIO on Kubernetes..."

  # Check kubectl
  if ! command -v kubectl &> /dev/null; then
    log_error "kubectl not found. Install it first:"
    log_error "  az aks install-cli"
    exit 1
  fi

  # Get user input
  MINIO_NAMESPACE="${MINIO_NAMESPACE:-n8n-minio}"
  MINIO_ADMIN_USER=$(prompt "MinIO admin username" "minioadmin")
  MINIO_ADMIN_PASSWORD=$(prompt "MinIO admin password" "MinAdmin123!@#")
  MINIO_BUCKET_NAME="${MINIO_BUCKET_NAME:-n8n-binary-data}"
  MINIO_STORAGE_SIZE="${MINIO_STORAGE_SIZE:-50Gi}"

  # Create namespace
  log_info "Creating MinIO namespace: $MINIO_NAMESPACE"
  kubectl create namespace "$MINIO_NAMESPACE" 2>/dev/null || log_warn "Namespace already exists"

  # Create secret for MinIO credentials
  log_info "Creating MinIO credentials secret..."
  cat > /tmp/minio-secret.yaml <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: minio-root-user
  namespace: $MINIO_NAMESPACE
type: Opaque
stringData:
  MINIO_ROOT_USER: $MINIO_ADMIN_USER
  MINIO_ROOT_PASSWORD: $MINIO_ADMIN_PASSWORD
EOF

  kubectl apply -f /tmp/minio-secret.yaml --output=none
  log_success "MinIO secret created"

  # Create PVC for MinIO storage
  log_info "Creating storage for MinIO: $MINIO_STORAGE_SIZE"
  cat > /tmp/minio-pvc.yaml <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: minio-data
  namespace: $MINIO_NAMESPACE
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: $MINIO_STORAGE_SIZE
  storageClassName: default
EOF

  kubectl apply -f /tmp/minio-pvc.yaml --output=none
  log_success "Storage PVC created: $MINIO_STORAGE_SIZE"

  # Create MinIO deployment
  log_info "Creating MinIO deployment..."
  cat > /tmp/minio-deployment.yaml <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: minio
  namespace: $MINIO_NAMESPACE
spec:
  replicas: 1
  selector:
    matchLabels:
      app: minio
  template:
    metadata:
      labels:
        app: minio
    spec:
      serviceAccountName: minio
      containers:
      - name: minio
        image: minio/minio:latest
        command:
          - /bin/sh
          - -c
          - minio server /data --console-address ":9001"
        env:
        - name: MINIO_ROOT_USER
          valueFrom:
            secretKeyRef:
              name: minio-root-user
              key: MINIO_ROOT_USER
        - name: MINIO_ROOT_PASSWORD
          valueFrom:
            secretKeyRef:
              name: minio-root-user
              key: MINIO_ROOT_PASSWORD
        ports:
        - containerPort: 9000
          name: api
        - containerPort: 9001
          name: console
        volumeMounts:
        - name: data
          mountPath: /data
        resources:
          requests:
            cpu: 500m
            memory: 512Mi
          limits:
            cpu: 2000m
            memory: 2Gi
        livenessProbe:
          httpGet:
            path: /minio/health/live
            port: 9000
          initialDelaySeconds: 30
          periodSeconds: 10
      volumes:
      - name: data
        persistentVolumeClaim:
          claimName: minio-data
---
apiVersion: v1
kind: Service
metadata:
  name: minio
  namespace: $MINIO_NAMESPACE
spec:
  type: ClusterIP
  ports:
  - port: 9000
    targetPort: 9000
    name: api
  - port: 9001
    targetPort: 9001
    name: console
  selector:
    app: minio
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: minio
  namespace: $MINIO_NAMESPACE
EOF

  kubectl apply -f /tmp/minio-deployment.yaml --output=none
  log_success "MinIO deployment created"

  # Wait for MinIO to be ready
  log_info "Waiting for MinIO to be ready (this may take a minute)..."
  kubectl wait --for=condition=ready pod \
    -l app=minio \
    -n "$MINIO_NAMESPACE" \
    --timeout=300s 2>/dev/null || log_warn "Still starting..."

  # Create bucket
  log_info "Creating MinIO bucket: $MINIO_BUCKET_NAME"
  
  # Wait a bit for MinIO to fully start
  sleep 10

  # Port-forward to create bucket
  kubectl port-forward -n "$MINIO_NAMESPACE" svc/minio 9000:9000 &
  PFPID=$!
  sleep 3

  # Use s3cmd or mc to create bucket
  if command -v mc &> /dev/null; then
    mc alias set minio-local http://localhost:9000 \
      "$MINIO_ADMIN_USER" "$MINIO_ADMIN_PASSWORD" || true
    mc mb minio-local/"$MINIO_BUCKET_NAME" --ignore-existing 2>/dev/null || true
    log_success "Bucket created via mc"
  else
    log_warn "mc not installed, skipping bucket creation via CLI"
    log_info "Bucket will be created on first N8N access"
  fi

  kill $PFPID 2>/dev/null || true

  # Get MinIO service endpoint
  MINIO_ENDPOINT="minio.$MINIO_NAMESPACE.svc.cluster.local:9000"

  # Store credentials
  cat > /tmp/minio-credentials.txt <<EOF
# ============================================================================
# MINIO S3-COMPATIBLE STORAGE CREDENTIALS
# ============================================================================
# Created: $(date)

MINIO_ENDPOINT=$MINIO_ENDPOINT
MINIO_BUCKET=$MINIO_BUCKET_NAME
MINIO_ACCESS_KEY=$MINIO_ADMIN_USER
MINIO_SECRET_KEY=$MINIO_ADMIN_PASSWORD
MINIO_USE_SSL=false

# For N8N Configuration (add to .env or secrets):
export AWS_S3_BUCKET=$MINIO_BUCKET_NAME
export AWS_ACCESS_KEY_ID=$MINIO_ADMIN_USER
export AWS_SECRET_ACCESS_KEY=$MINIO_ADMIN_PASSWORD
export AWS_ENDPOINT_URL=http://$MINIO_ENDPOINT
export AWS_S3_REGION=us-east-1

# Kubernetes secret creation:
kubectl create secret generic minio-s3-credentials \
  --from-literal=access-key=$MINIO_ADMIN_USER \
  --from-literal=secret-key=$MINIO_ADMIN_PASSWORD \
  -n n8n

# MinIO Console (for UI management):
# kubectl port-forward -n $MINIO_NAMESPACE svc/minio 9001:9001
# Then visit: http://localhost:9001
# Login: $MINIO_ADMIN_USER / $MINIO_ADMIN_PASSWORD

EOF

  log_success "MinIO setup complete!"
  log_info "Bucket: $MINIO_BUCKET_NAME"
  log_info "Endpoint: $MINIO_ENDPOINT"
  log_info "Admin UI: kubectl port-forward -n $MINIO_NAMESPACE svc/minio 9001:9001"

  # Update .env
  if [ -f .env ]; then
    sed -i "s|^STORAGE_TYPE=.*|STORAGE_TYPE=s3-minio|" .env || true
    sed -i "s|^MINIO_BUCKET_NAME=.*|MINIO_BUCKET_NAME=$MINIO_BUCKET_NAME|" .env || true
  else
    cat >> .env <<EOF
STORAGE_TYPE=s3-minio
MINIO_BUCKET_NAME=$MINIO_BUCKET_NAME
MINIO_ENDPOINT=$MINIO_ENDPOINT
MINIO_ACCESS_KEY=$MINIO_ADMIN_USER
MINIO_SECRET_KEY=$MINIO_ADMIN_PASSWORD
EOF
  fi

  log_success ".env updated with MinIO credentials"

# ============================================================================
# OPTION 2: AWS S3
# ============================================================================

elif [ "$CHOICE" = "2" ]; then

  log_info "Setting up AWS S3..."

  # Check AWS CLI
  if ! command -v aws &> /dev/null; then
    log_error "AWS CLI not found. Install it first:"
    log_error "  https://aws.amazon.com/cli/"
    exit 1
  fi

  # AWS Configuration
  AWS_S3_BUCKET=$(prompt "AWS S3 bucket name" "n8n-binary-data-$(date +%s)")
  AWS_S3_REGION=$(prompt "AWS region" "us-east-1")
  
  log_info "Checking AWS authentication..."
  if ! aws sts get-caller-identity &> /dev/null; then
    log_error "Not authenticated with AWS. Run: aws configure"
    exit 1
  fi

  # Create S3 bucket
  log_info "Creating S3 bucket: $AWS_S3_BUCKET in $AWS_S3_REGION"

  if aws s3 ls "s3://$AWS_S3_BUCKET" 2>/dev/null; then
    log_warn "Bucket already exists"
  else
    if [ "$AWS_S3_REGION" = "us-east-1" ]; then
      aws s3api create-bucket \
        --bucket "$AWS_S3_BUCKET" \
        --region "$AWS_S3_REGION"
    else
      aws s3api create-bucket \
        --bucket "$AWS_S3_BUCKET" \
        --region "$AWS_S3_REGION" \
        --create-bucket-configuration LocationConstraint="$AWS_S3_REGION"
    fi
    log_success "S3 bucket created"
  fi

  # Enable versioning
  log_info "Enabling bucket versioning..."
  aws s3api put-bucket-versioning \
    --bucket "$AWS_S3_BUCKET" \
    --versioning-configuration Status=Enabled \
    --output none
  log_success "Versioning enabled"

  # Enable encryption
  log_info "Enabling bucket encryption..."
  aws s3api put-bucket-encryption \
    --bucket "$AWS_S3_BUCKET" \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "AES256"
        }
      }]
    }' \
    --output none
  log_success "Encryption enabled (AES256)"

  # Block public access
  log_info "Blocking public access..."
  aws s3api put-public-access-block \
    --bucket "$AWS_S3_BUCKET" \
    --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true" \
    --output none
  log_success "Public access blocked"

  # Get AWS credentials (already configured via aws configure)
  AWS_ACCESS_KEY_ID=$(aws configure get aws_access_key_id)
  AWS_SECRET_ACCESS_KEY=$(aws configure get aws_secret_access_key)

  # Store credentials
  cat > /tmp/aws-s3-credentials.txt <<EOF
# ============================================================================
# AWS S3 STORAGE CREDENTIALS
# ============================================================================
# Created: $(date)

AWS_S3_BUCKET=$AWS_S3_BUCKET
AWS_S3_REGION=$AWS_S3_REGION
AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY=$AWS_SECRET_ACCESS_KEY

# For N8N Configuration (add to .env or secrets):
export AWS_S3_BUCKET=$AWS_S3_BUCKET
export AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID
export AWS_SECRET_ACCESS_KEY=$AWS_SECRET_ACCESS_KEY
export AWS_S3_REGION=$AWS_S3_REGION

# Kubernetes secret creation:
kubectl create secret generic aws-s3-credentials \
  --from-literal=bucket-name=$AWS_S3_BUCKET \
  --from-literal=access-key=$AWS_ACCESS_KEY_ID \
  --from-literal=secret-key=$AWS_SECRET_ACCESS_KEY \
  --from-literal=region=$AWS_S3_REGION \
  -n n8n

EOF

  log_success "AWS S3 setup complete!"
  log_info "Bucket: $AWS_S3_BUCKET"
  log_info "Region: $AWS_S3_REGION"

  # Update .env
  if [ -f .env ]; then
    sed -i "s|^STORAGE_TYPE=.*|STORAGE_TYPE=aws-s3|" .env || true
    sed -i "s|^AWS_S3_BUCKET_NAME=.*|AWS_S3_BUCKET_NAME=$AWS_S3_BUCKET|" .env || true
    sed -i "s|^AWS_S3_REGION=.*|AWS_S3_REGION=$AWS_S3_REGION|" .env || true
  else
    cat >> .env <<EOF
STORAGE_TYPE=aws-s3
AWS_S3_BUCKET=$AWS_S3_BUCKET
AWS_S3_REGION=$AWS_S3_REGION
AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY=$AWS_SECRET_ACCESS_KEY
EOF
  fi

  log_success ".env updated with AWS S3 credentials"

else
  log_error "Invalid choice. Please run again and select 1 or 2."
  exit 1
fi

echo ""
echo -e "${GREEN}✓ S3-Compatible Storage Setup Complete!${NC}"
echo ""
echo "Next steps:"
echo "1. Verify credentials: cat /tmp/*-credentials.txt"
echo "2. Update N8N deployment with credentials"
echo "3. Test by uploading a file through N8N"
echo ""
