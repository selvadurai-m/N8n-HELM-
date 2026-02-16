#!/bin/bash

################################################################################
# N8N Production - Master Deployment Orchestrator
#
# Complete end-to-end deployment automation combining ALL scripts.
# This is the entry point for production deployment.
#
# Usage: bash scripts/deploy-production.sh [command] [options]
# 
# Commands:
#   verify              Verify all 6 prerequisites (read-only check)
#   setup               Setup all 6 prerequisites (interactive)
#   deploy              Deploy N8N + monitoring + backups + validation
#   all                 Run verify → setup → deploy → validate (full pipeline)
#   rollback            Rollback to previous Helm release
#   status              Show current deployment status
#
# Examples:
#   bash scripts/deploy-production.sh verify
#   bash scripts/deploy-production.sh setup
#   bash scripts/deploy-production.sh deploy --skip-monitoring
#   bash scripts/deploy-production.sh all
#
################################################################################

set -e

# === CONFIGURATION ===
NAMESPACE="n8n"
RELEASE_NAME="n8n"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# === COLORS ===
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# === HELPERS ===
banner() {
  echo ""
  echo -e "${MAGENTA}╔════════════════════════════════════════════════════════╗${NC}"
  echo -e "${MAGENTA}║${NC} $* ${MAGENTA}║${NC}"
  echo -e "${MAGENTA}╚════════════════════════════════════════════════════════╝${NC}"
  echo ""
}

section() {
  echo -e "\n${CYAN}▶▶▶ $* ◀◀◀${NC}\n"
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

info() {
  echo -e "${BLUE}ℹ${NC} $*"
}

# === COMMAND: VERIFY ===
cmd_verify() {
  banner "VERIFYING N8N PREREQUISITES"
  
  info "Checking all 6 mandatory prerequisites..."
  bash "$SCRIPT_DIR/pre-deployment-verify.sh"
  
  if [ $? -eq 0 ]; then
    banner "✓ ALL PREREQUISITES VERIFIED"
    return 0
  else
    warning "Some prerequisites are missing or misconfigured"
    return 1
  fi
}

# === COMMAND: SETUP ===
cmd_setup() {
  banner "SETTING UP N8N PREREQUISITES"
  
  info "This will configure:"
  echo "  1. Kubernetes ConfigMap (n8n-config)"
  echo "  2. Azure Key Vault secrets (11 total)"
  echo "  3. Azure PostgreSQL database"
  echo "  4. Azure Redis cache"
  echo "  5. Azure Storage containers"
  echo "  6. Kubernetes Ingress Controller"
  echo ""
  
  read -p "Continue with setup? (yes/no) " -r CONFIRM
  if [[ ! "$CONFIRM" =~ ^yes$ ]]; then
    warning "Setup cancelled"
    return 1
  fi
  
  bash "$SCRIPT_DIR/pre-deployment-setup.sh"
  
  success "Prerequisites setup complete"
}

# === COMMAND: DEPLOY ===
cmd_deploy() {
  banner "DEPLOYING N8N TO PRODUCTION"
  
  # Parse deploy options
  local skip_monitoring=false
  local skip_backups=false
  local skip_validation=false
  
  shift || true  # Consume 'deploy' command
  
  while [[ $# -gt 0 ]]; do
    case $1 in
      --skip-monitoring) skip_monitoring=true; shift ;;
      --skip-backups) skip_backups=true; shift ;;
      --skip-validation) skip_validation=true; shift ;;
      *) shift ;;
    esac
  done
  
  # First verify prerequisites
  section "Step 1/5: Verifying Prerequisites"
  if bash "$SCRIPT_DIR/pre-deployment-verify.sh"; then
    success "Prerequisites verified"
  else
    error "Prerequisites check failed. Run 'deploy-production.sh setup' first"
    return 1
  fi
  
  # Deploy
  section "Step 2/5: Deploying N8N via Helm"
  
  if ! command -v helm &> /dev/null; then
    error "helm not found. Please install Helm"
    return 1
  fi
  
  info "Adding Helm repositories..."
  helm repo add 8gears https://8gears.container-registry.azurecr.io/helm/charts 2>/dev/null || true
  helm repo update
  success "Helm repositories updated"
  
  info "Installing N8N Helm chart..."
  if helm list -n "$NAMESPACE" 2>/dev/null | grep -q "^$RELEASE_NAME"; then
    warning "Release already exists, upgrading..."
    helm upgrade "$RELEASE_NAME" "8gears/$RELEASE_NAME" \
      -n "$NAMESPACE" \
      -f "$PROJECT_ROOT/helm-values/production-values-secure.yaml" \
      --wait \
      --timeout 10m
  else
    helm install "$RELEASE_NAME" "8gears/$RELEASE_NAME" \
      -n "$NAMESPACE" \
      --create-namespace \
      -f "$PROJECT_ROOT/helm-values/production-values-secure.yaml" \
      --wait \
      --timeout 10m
  fi
  success "N8N deployed via Helm"
  
  # Setup monitoring
  if [ "$skip_monitoring" = false ]; then
    section "Step 3/5: Setting Up Monitoring"
    bash "$SCRIPT_DIR/setup-monitoring.sh" || warning "Monitoring setup had issues"
    success "Monitoring configured"
  else
    info "Monitoring setup skipped"
  fi
  
  # Setup backups
  if [ "$skip_backups" = false ]; then
    section "Step 4/5: Setting Up Automated Backups"
    bash "$SCRIPT_DIR/setup-backup-cron.sh" || warning "Backup setup had issues"
    success "Backups configured"
  else
    info "Backup setup skipped"
  fi
  
  # Validate
  if [ "$skip_validation" = false ]; then
    section "Step 5/5: Validating Deployment"
    if bash "$SCRIPT_DIR/validate-deployment.sh"; then
      success "Deployment validation passed"
    else
      error "Deployment validation failed"
      return 1
    fi
  else
    info "Validation skipped"
  fi
  
  banner "✓ N8N DEPLOYMENT COMPLETE"
}

# === COMMAND: ALL ===
cmd_all() {
  banner "COMPLETE N8N PRODUCTION DEPLOYMENT PIPELINE"
  
  # Step 1: Verify
  section "Step 1/3: Verifying Prerequisites"
  if cmd_verify; then
    success "Prerequisites verified, proceeding with setup"
  else
    read -p "Prerequisites check failed. Continue with setup anyway? (yes/no) " -r CONTINUE
    if [[ ! "$CONTINUE" =~ ^yes$ ]]; then
      error "Deployment cancelled"
      return 1
    fi
  fi
  
  # Step 2: Setup
  section "Step 2/3: Setting Up Prerequisites"
  cmd_setup || return 1
  
  # Step 3: Deploy
  section "Step 3/3: Deploying N8N"
  shift || true  # Consume 'all' command
  cmd_deploy "$@" || return 1
  
  banner "✓ COMPLETE PIPELINE EXECUTED SUCCESSFULLY"
}

# === COMMAND: ROLLBACK ===
cmd_rollback() {
  banner "ROLLING BACK N8N DEPLOYMENT"
  
  if ! helm list -n "$NAMESPACE" 2>/dev/null | grep -q "^$RELEASE_NAME"; then
    error "Release '$RELEASE_NAME' not found"
    return 1
  fi
  
  info "Previous revisions:"
  helm history "$RELEASE_NAME" -n "$NAMESPACE" || true
  echo ""
  
  read -p "Enter revision number to rollback to (or press Enter to skip): " -r REVISION
  
  if [ -z "$REVISION" ]; then
    warning "Rollback cancelled"
    return 0
  fi
  
  read -p "Rollback to revision $REVISION? (yes/no) " -r CONFIRM
  if [[ ! "$CONFIRM" =~ ^yes$ ]]; then
    warning "Rollback cancelled"
    return 0
  fi
  
  helm rollback "$RELEASE_NAME" "$REVISION" -n "$NAMESPACE" --wait
  success "Rollback completed"
}

# === COMMAND: STATUS ===
cmd_status() {
  banner "N8N DEPLOYMENT STATUS"
  
  section "Helm Release"
  helm list -n "$NAMESPACE" || warning "No Helm releases found"
  
  echo ""
  section "Pod Status"
  kubectl get pods -n "$NAMESPACE" -o wide || warning "No pods found"
  
  echo ""
  section "Services"
  kubectl get svc -n "$NAMESPACE" || warning "No services found"
  
  echo ""
  section "Persistent Volumes"
  kubectl get pvc -n "$NAMESPACE" || warning "No PVCs found"
  
  echo ""
  section "Recent Events"
  kubectl get events -n "$NAMESPACE" --sort-by='.lastTimestamp' | tail -10 || true
}

# === MAIN ===
main() {
  local command="${1:-help}"
  
  case "$command" in
    verify)
      cmd_verify
      ;;
    setup)
      cmd_setup
      ;;
    deploy)
      cmd_deploy "$@"
      ;;
    all)
      cmd_all "$@"
      ;;
    rollback)
      cmd_rollback
      ;;
    status)
      cmd_status
      ;;
    help|"")
      echo ""
      echo -e "${CYAN}N8N Production Deployment Orchestrator${NC}"
      echo ""
      echo "Usage: bash scripts/deploy-production.sh [command] [options]"
      echo ""
      echo "Commands:"
      echo "  verify              Check all 6 prerequisites (read-only)"
      echo "  setup               Setup/configure all prerequisites"
      echo "  deploy              Deploy N8N (assume setup done)"
      echo "  all                 Complete end-to-end deployment"
      echo "  rollback            Rollback to previous Helm release"
      echo "  status              Show current deployment status"
      echo "  help                Show this help message"
      echo ""
      echo "Deploy Options:"
      echo "  --skip-monitoring   Skip monitoring stack deployment"
      echo "  --skip-backups      Skip backup CronJob setup"
      echo "  --skip-validation   Skip final validation"
      echo ""
      echo "Examples:"
      echo "  bash scripts/deploy-production.sh verify"
      echo "  bash scripts/deploy-production.sh setup"
      echo "  bash scripts/deploy-production.sh deploy"
      echo "  bash scripts/deploy-production.sh all"
      echo "  bash scripts/deploy-production.sh deploy --skip-monitoring"
      echo ""
      ;;
    *)
      error "Unknown command: $command"
      echo "Run 'bash scripts/deploy-production.sh help' for usage information"
      exit 1
      ;;
  esac
}

main "$@"
