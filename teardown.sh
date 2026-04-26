#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────
# teardown.sh — Remove all Agentic BI resources from Kubernetes
# ─────────────────────────────────────────────────────────────────

echo "This will delete the entire 'agentic-bi' namespace and all its resources."
read -rp "Are you sure? [y/N] " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "Aborted."
  exit 0
fi

kubectl delete namespace agentic-bi --ignore-not-found
echo "✓ Namespace 'agentic-bi' deleted."
