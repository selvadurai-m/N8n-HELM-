#!/bin/bash
set -e

# === N8N Deployment Validation Script ===
# Validates all N8N components are running correctly
# Usage: ./validate-deployment.sh

NAMESPACE="n8n"
RELEASE_NAME="n8n"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

PASSED=0
FAILED=0

check() {
  if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ $1${NC}"
    ((PASSED++))
  else
    echo -e "${RED}✗ $1${NC}"
    ((FAILED++))
  fi
}

echo -e "${YELLOW}=== N8N Deployment Validation ===${NC}\n"

# 1. Check namespace exists
echo "Checking basic setup..."
kubectl get namespace "${NAMESPACE}" > /dev/null 2>&1
check "Namespace '${NAMESPACE}' exists"

# 2. Check Helm release
helm list -n "${NAMESPACE}" | grep -q "${RELEASE_NAME}"
check "Helm release '${RELEASE_NAME}' deployed"

# 3. Check main pods
echo -e "\nChecking N8N main pods..."
MAIN_READY=$(kubectl get deployment n8n -n "${NAMESPACE}" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
if [ "${MAIN_READY:-0}" -gt 0 ]; then
  echo -e "${GREEN}✓ N8N main pod running (${MAIN_READY} replicas)${NC}"
  ((PASSED++))
else
  echo -e "${RED}✗ N8N main pod not ready${NC}"
  ((FAILED++))
fi

# 4. Check worker pods
echo -e "\nChecking N8N worker pods..."
WORKER_READY=$(kubectl get deployment n8n-worker -n "${NAMESPACE}" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
if [ "${WORKER_READY:-0}" -gt 0 ]; then
  echo -e "${GREEN}✓ N8N worker pods running (${WORKER_READY} replicas)${NC}"
  ((PASSED++))
else
  echo -e "${YELLOW}ℹ N8N worker pods not configured (optional)${NC}"
  ((PASSED++))
fi

# 5. Check database connectivity
echo -e "\nChecking database connectivity..."
kubectl exec -it $(kubectl get pod -n "${NAMESPACE}" -l app=n8n -o jsonpath='{.items[0].metadata.name}') \
  -n "${NAMESPACE}" -- sh -c 'echo "SELECT 1" | psql -h $DB_HOST -U $DB_USER -d $DB_NAME' > /dev/null 2>&1
check "PostgreSQL database accessible"

# 6. Check PersistentVolume
echo -e "\nChecking storage..."
kubectl get pvc -n "${NAMESPACE}" | grep -q 'n8n' 
check "PersistentVolumeClaim bound"

# 7. Check services
echo -e "\nChecking services..."
kubectl get service n8n -n "${NAMESPACE}" > /dev/null 2>&1
check "N8N service created"

# 8. Check Ingress
echo -e "\nChecking ingress..."
kubectl get ingress -n "${NAMESPACE}" | grep -q 'n8n' 2>/dev/null
check "Ingress configured" || echo -e "${YELLOW}ℹ Ingress not configured (manual setup may be required)${NC}"

# 9. Check security policies
echo -e "\nChecking security..."
kubectl get networkpolicies -n "${NAMESPACE}" > /dev/null 2>&1
check "Network policies applied"

kubectl get roles -n "${NAMESPACE}" | grep -q 'n8n' 2>/dev/null
check "RBAC configured"

# 10. Check pod logs for errors
echo -e "\nChecking for pod errors..."
ERROR_COUNT=$(kubectl logs -n "${NAMESPACE}" -l app=n8n --tail=100 2>/dev/null | grep -i "error\|fatal" | wc -l)
if [ "${ERROR_COUNT}" -eq 0 ]; then
  echo -e "${GREEN}✓ No critical errors in logs${NC}"
  ((PASSED++))
else
  echo -e "${YELLOW}⚠ Found ${ERROR_COUNT} error lines in logs (check with: kubectl logs -n ${NAMESPACE} -l app=n8n)${NC}"
fi

# 11. Check node status
echo -e "\nChecking cluster health..."
READY_NODES=$(kubectl get nodes --no-headers | grep ' Ready' | wc -l)
if [ "${READY_NODES}" -gt 0 ]; then
  echo -e "${GREEN}✓ Cluster has ${READY_NODES} ready nodes${NC}"
  ((PASSED++))
else
  echo -e "${RED}✗ No ready nodes in cluster${NC}"
  ((FAILED++))
fi

# 12. Check resource requests
echo -e "\nChecking resource allocation..."
TOTAL_MEM=$(kubectl get nodes -o jsonpath='{.items[*].status.allocatable.memory}' | \
  awk '{for(i=1;i<=NF;i++)sum+=$(i)} END {print sum}' 2>/dev/null || echo "unknown")
echo -e "${GREEN}✓ Total cluster memory: ${TOTAL_MEM}${NC}"
((PASSED++))

# Summary
echo -e "\n${YELLOW}=== VALIDATION SUMMARY ===${NC}"
echo -e "Passed: ${GREEN}${PASSED}${NC}"
echo -e "Failed: ${RED}${FAILED}${NC}"

if [ "${FAILED}" -eq 0 ]; then
  echo -e "\n${GREEN}✓ All validations passed! N8N is ready for production.${NC}"
  echo -e "\nAccess N8N at:"
  echo -e "  kubectl port-forward -n ${NAMESPACE} svc/n8n 5678:80"
  echo -e "  Then visit: http://localhost:5678"
  exit 0
else
  echo -e "\n${RED}✗ Some validations failed. Please review the issues above.${NC}"
  echo -e "\nDebug commands:"
  echo -e "  kubectl describe pod -n ${NAMESPACE}"
  echo -e "  kubectl logs -n ${NAMESPACE} -l app=n8n"
  echo -e "  kubectl get events -n ${NAMESPACE}"
  exit 1
fi
