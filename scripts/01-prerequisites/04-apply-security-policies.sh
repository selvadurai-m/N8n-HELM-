#!/bin/bash
set -e

# === N8N Security Policy Application ===
# Applies Kyverno policies, RBAC, and network policies
# Usage: ./apply-security.sh

NAMESPACE="n8n"
CLUSTER_CONTEXT="${KUBE_CONTEXT:-}"

echo "=== Applying N8N Security Policies ==="

# 1. Create Namespace
echo "[1/6] Creating namespace: ${NAMESPACE}"
kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

# 2. Install Kyverno if not present
echo "[2/6] Checking Kyverno installation"
if ! kubectl get deployment kyverno -n kyverno &> /dev/null; then
  echo "Installing Kyverno..."
  helm repo add kyverno https://kyverno.github.io/kyverno/
  helm repo update
  helm install kyverno kyverno/kyverno --namespace kyverno --create-namespace \
    --set replicaCount=3 \
    --set config.webhooks[0].namespaceSelector.matchLabels.kyverno=enabled
  echo "Waiting for Kyverno to be ready..."
  sleep 30
else
  echo "Kyverno already installed"
fi

# 3. Label namespace for Kyverno
echo "[3/6] Labeling namespace for policy enforcement"
kubectl label namespace "${NAMESPACE}" kyverno=enabled --overwrite

# 4. Apply Kyverno policies
echo "[4/6] Applying security policies"
kubectl apply -f ./kubernetes/kyverno-policies.yaml

# 5. Apply RBAC
echo "[5/6] Applying RBAC configuration"
kubectl apply -f ./kubernetes/rbac-n8n.yaml

# 6. Apply Network Policies
echo "[6/6] Applying network policies"
kubectl apply -f ./kubernetes/network-policy-deny-all.yaml
kubectl apply -f ./kubernetes/network-policy-n8n-main.yaml
kubectl apply -f ./kubernetes/network-policy-n8n-worker.yaml

echo ""
echo "=== Security Policies Applied Successfully ==="
echo "Verify with:"
echo "  kubectl get clusterpolicies (Kyverno)"
echo "  kubectl get networkpolicies -n ${NAMESPACE}"
echo "  kubectl get rolebindings -n ${NAMESPACE}"
