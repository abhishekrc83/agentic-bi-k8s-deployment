#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────
# deploy.sh — Deploy Agentic BI Dashboard to Kubernetes
#
# Usage:
#   ./deploy.sh dev              # local / minikube
#   ./deploy.sh prod             # production cluster
#   ./deploy.sh dev --dry-run    # preview without applying
# ─────────────────────────────────────────────────────────────────

ENV="${1:-dev}"
DRY_RUN="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [[ "$ENV" != "dev" && "$ENV" != "prod" ]]; then
  echo "Usage: $0 <dev|prod> [--dry-run]"
  exit 1
fi

echo "╔══════════════════════════════════════════════╗"
echo "║  Agentic BI — Kubernetes Deploy ($ENV)       ║"
echo "╚══════════════════════════════════════════════╝"

# ── Step 1: Check prerequisites ──────────────────────────────────
for cmd in kubectl; do
  if ! command -v "$cmd" &>/dev/null; then
    echo "ERROR: $cmd is required but not found."
    exit 1
  fi
done

# ── Step 2: Check cluster connectivity ───────────────────────────
if ! kubectl cluster-info &>/dev/null; then
  echo "ERROR: Cannot connect to Kubernetes cluster."
  echo "Make sure kubectl is configured (kubeconfig) and the cluster is running."
  exit 1
fi
echo "✓ Cluster reachable: $(kubectl cluster-info 2>/dev/null | head -1)"

# ── Step 3: Check if secrets need to be configured ───────────────
SECRET_FILE="$SCRIPT_DIR/base/secret.yaml"
if grep -q "REPLACE_ME" "$SECRET_FILE"; then
  echo ""
  echo "⚠  Secrets not configured!"
  echo "   Edit $SECRET_FILE and replace all REPLACE_ME values."
  echo ""
  echo "   Quick generate AUTH_SECRET:"
  echo "     node -e \"console.log(require('crypto').randomBytes(32).toString('hex'))\""
  echo "     openssl rand -hex 32"
  echo ""
  read -rp "   Continue anyway (secrets will fail)? [y/N] " confirm
  if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
    exit 1
  fi
fi

# ── Step 4: Apply manifests ──────────────────────────────────────
OVERLAY_DIR="$SCRIPT_DIR/overlays/$ENV"

if command -v kustomize &>/dev/null; then
  echo "→ Using kustomize CLI"
  BUILD_CMD="kustomize build $OVERLAY_DIR"
elif kubectl kustomize --help &>/dev/null 2>&1; then
  echo "→ Using kubectl kustomize"
  BUILD_CMD="kubectl kustomize $OVERLAY_DIR"
else
  echo "→ No kustomize available — applying base manifests directly"
  if [[ "$DRY_RUN" == "--dry-run" ]]; then
    kubectl apply -f "$SCRIPT_DIR/base/" --dry-run=client
  else
    kubectl apply -f "$SCRIPT_DIR/base/"
  fi
  echo "✓ Base manifests applied."
  exit 0
fi

if [[ "$DRY_RUN" == "--dry-run" ]]; then
  echo "→ Dry run (no changes applied):"
  $BUILD_CMD | kubectl apply --dry-run=client -f -
else
  $BUILD_CMD | kubectl apply -f -
fi

# ── Step 5: Wait for rollout ─────────────────────────────────────
if [[ "$DRY_RUN" != "--dry-run" ]]; then
  echo ""
  echo "→ Waiting for deployment rollout..."
  kubectl rollout status deployment/agentic-bi -n agentic-bi --timeout=120s

  echo ""
  echo "✓ Deployment complete!"
  echo ""
  kubectl get pods -n agentic-bi -l app.kubernetes.io/name=agentic-bi
  echo ""

  if [[ "$ENV" == "dev" ]]; then
    NODE_PORT=$(kubectl get svc agentic-bi -n agentic-bi -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null || echo "")
    if [[ -n "$NODE_PORT" ]]; then
      echo "→ Access via NodePort: http://localhost:$NODE_PORT"
    fi
    echo "→ Or port-forward:     kubectl port-forward svc/agentic-bi -n agentic-bi 8080:80"
    echo "                        Then open http://localhost:8080"
  else
    echo "→ Access via Ingress:  https://bi.yourdomain.com"
    echo "   (update /spec/rules/0/host in overlays/prod/kustomization.yaml for your domain)"
  fi
fi
