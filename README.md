# Agentic BI — Kubernetes Deployment

Kubernetes manifests for deploying the [Agentic BI](https://github.com/abhishekrc83/agentic-bi) dashboard using Kustomize, with `dev` and `prod` overlays.

## Table of Contents

- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Project Structure](#project-structure)
- [Quick Start](#quick-start)
- [Configuration](#configuration)
- [Step-by-Step Installation](#step-by-step-installation)
- [Accessing the Application](#accessing-the-application)
- [Production Deployment](#production-deployment)
- [Teardown](#teardown)
- [Troubleshooting](#troubleshooting)
- [Manifest Reference](#manifest-reference)

## Architecture

```
Internet
   │
   ▼
Ingress (nginx)
   │
   ▼
Service (ClusterIP :80 → :3000)
   │
   ▼
Deployment (2+ replicas)
   │  ├── ConfigMap (env vars)
   │  └── Secret (API keys)
   │
   ├── HPA (auto-scale 2–6 pods on CPU/memory)
   ├── PDB (min 1 available during disruptions)
   └── NetworkPolicy (restrict ingress/egress)
```

## Prerequisites

| Tool | Minimum Version | Check |
|------|----------------|-------|
| kubectl | v1.26+ | `kubectl version --client` |
| kustomize (optional) | v5.0+ | `kustomize version` |
| A running K8s cluster | v1.26+ | `kubectl cluster-info` |

Supported clusters: minikube, kind, k3s, EKS, GKE, AKS, or any conformant cluster.

### For local development (minikube)

```bash
# Install minikube (if not installed)
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube

# Start cluster
minikube start

# Enable ingress (optional, for ingress-based access)
minikube addons enable ingress
```

## Project Structure

```
agentic-bi-k8s-deployment/
├── base/
│   ├── kustomization.yaml    # Kustomize base config
│   ├── namespace.yaml        # agentic-bi namespace
│   ├── configmap.yaml        # Non-sensitive env vars
│   ├── secret.yaml           # API keys & auth secrets
│   ├── deployment.yaml       # App deployment (2 replicas)
│   ├── service.yaml          # ClusterIP service
│   ├── ingress.yaml          # Nginx ingress rule
│   ├── hpa.yaml              # Horizontal Pod Autoscaler
│   ├── pdb.yaml              # Pod Disruption Budget
│   └── networkpolicy.yaml    # Network traffic rules
├── overlays/
│   ├── dev/
│   │   └── kustomization.yaml  # Dev: 1 replica, NodePort:30080, lower resources
│   └── prod/
│       └── kustomization.yaml  # Prod: 3 replicas, TLS, stricter limits
├── deploy.sh                 # Automated deploy script
├── teardown.sh               # Remove all resources
└── README.md
```

## Quick Start

```bash
# 1. Clone the repo
git clone <repo-url> && cd agentic-bi-k8s-deployment

# 2. Configure secrets
cp base/secret.yaml.example base/secret.yaml
vi base/secret.yaml   # Replace all REPLACE_ME values

# 3. Deploy to dev
chmod +x deploy.sh
./deploy.sh dev

# 4. Access the app
kubectl port-forward svc/agentic-bi -n agentic-bi 8080:80
# Open http://localhost:8080
```

## Configuration

### Secrets (required — edit before deploying)

Copy the example and fill in real values:

```bash
cp base/secret.yaml.example base/secret.yaml
vi base/secret.yaml   # Replace all REPLACE_ME values
```

| Secret | Description | How to generate |
|--------|-------------|-----------------|
| `GROQ_API_KEY` | Groq LLM API key | Get from [console.groq.com](https://console.groq.com) |
| `ADMIN_SECRET` | Admin login password | Choose a strong password |
| `AUTH_SECRET` | Session signing key (≥32 chars) | `openssl rand -hex 32` |

> **Note:** `base/secret.yaml` is gitignored — only the `.example` template is tracked. For production, use an external secret manager (e.g., AWS Secrets Manager + External Secrets Operator) instead of plain `stringData`.

### ConfigMap (optional tuning)

Edit `base/configmap.yaml` to adjust:

| Variable | Default | Description |
|----------|---------|-------------|
| `LLM_PROVIDER` | `groq` | LLM backend (`groq` or `openai`) |
| `LLM_BUDGET_PER_HOUR` | `200` | Max LLM API calls per hour |
| `RATE_LIMIT_RPM` | `10` | Requests per minute limit |
| `NEXT_PUBLIC_API_BASE_URL` | `` | Public API URL (set if using custom domain) |

## Step-by-Step Installation

### Step 1: Verify cluster access

```bash
kubectl cluster-info
kubectl get nodes
```

### Step 2: Configure secrets

```bash
# Copy the example template
cp base/secret.yaml.example base/secret.yaml

# Generate AUTH_SECRET
openssl rand -hex 32

# Edit the secret file
vi base/secret.yaml
```

Replace:
- `GROQ_API_KEY` → your Groq API key (or uncomment `OPENAI_API_KEY` and set that instead)
- `ADMIN_SECRET` → your admin password
- `AUTH_SECRET` → the 64-char hex string from above

### Step 3: (Optional) Customize config

```bash
vi base/configmap.yaml
```

### Step 4: Preview the deployment (dry run)

```bash
./deploy.sh dev --dry-run
```

This renders all manifests and validates them without applying.

### Step 5: Deploy

```bash
# Dev environment (1 replica, NodePort, lower resources)
./deploy.sh dev

# OR production (3 replicas, TLS, stricter rate limits)
./deploy.sh prod
```

### Step 6: Verify

```bash
# Check pods are running
kubectl get pods -n agentic-bi

# Check all resources
kubectl get all -n agentic-bi

# View logs
kubectl logs -n agentic-bi -l app.kubernetes.io/name=agentic-bi -f
```

### Step 7: Access the application

See [Accessing the Application](#accessing-the-application) below.

## Accessing the Application

### Dev — Port Forward (simplest)

```bash
kubectl port-forward svc/agentic-bi -n agentic-bi 8080:80
# Open http://localhost:8080
```

### Dev — NodePort

The dev overlay exposes the service on NodePort `30080`:

```bash
# minikube
minikube service agentic-bi -n agentic-bi

# OR directly
curl http://<node-ip>:30080
```

### Dev/Prod — Ingress

If you have an nginx ingress controller:

```bash
# Dev: add to /etc/hosts
echo "$(minikube ip) agentic-bi.local" | sudo tee -a /etc/hosts
# Open http://agentic-bi.local

# Prod: point DNS for bi.yourdomain.com to your ingress LB IP
```

## Production Deployment

### 1. Update the domain

Edit `overlays/prod/kustomization.yaml` and replace `bi.yourdomain.com` with your actual domain.

### 2. Set up TLS

Provision a TLS certificate and create the secret:

```bash
kubectl create secret tls agentic-bi-tls \
  -n agentic-bi \
  --cert=path/to/tls.crt \
  --key=path/to/tls.key
```

Or use cert-manager for automatic Let's Encrypt certificates.

### 3. Deploy

```bash
./deploy.sh prod
```

### Production differences from dev

| Setting | Dev | Prod |
|---------|-----|------|
| Replicas | 1 | 3 |
| HPA max | 1 | 10 |
| CPU request | 50m | 250m |
| Memory request | 128Mi | 256Mi |
| CPU limit | 500m | 1000m |
| Memory limit | 256Mi | 512Mi |
| Service type | NodePort:30080 | ClusterIP (via Ingress) |
| Rate limit | 10 rpm | 5 rpm |
| LLM budget/hr | 200 | 100 |
| TLS | No | Yes |

## Teardown

```bash
./teardown.sh
```

This deletes the entire `agentic-bi` namespace and all resources within it.

## Troubleshooting

### Pods stuck in CrashLoopBackOff

```bash
kubectl logs -n agentic-bi -l app.kubernetes.io/name=agentic-bi --previous
kubectl describe pod -n agentic-bi -l app.kubernetes.io/name=agentic-bi
```

Common causes:
- Secrets not configured (still `REPLACE_ME`)
- `AUTH_SECRET` is less than 32 characters
- Invalid API key

### Pods stuck in Pending

```bash
kubectl describe pod -n agentic-bi -l app.kubernetes.io/name=agentic-bi
```

Common causes:
- Insufficient cluster resources (CPU/memory)
- No nodes available

### Health check failures

The app exposes `/api/health`. If probes fail:
- Startup probe allows up to 60s (5s × 12 attempts) for initial boot
- Check if the container port 3000 is correct for your image version

### Ingress not working

```bash
kubectl get ingress -n agentic-bi
kubectl describe ingress agentic-bi -n agentic-bi
```

- Ensure an ingress controller is installed (`kubectl get pods -n ingress-nginx`)
- For minikube: `minikube addons enable ingress`

### Cannot pull image

```bash
kubectl describe pod -n agentic-bi -l app.kubernetes.io/name=agentic-bi | grep -A5 Events
```

- Verify `ghcr.io/abhishekrc83/agentic-bi:latest` is accessible
- If private, create an `imagePullSecret` and add it to the deployment

### Manual kustomize build (debug manifests)

```bash
kubectl kustomize overlays/dev
kubectl kustomize overlays/prod
```

## Manifest Reference

| File | Kind | Purpose |
|------|------|---------|
| `namespace.yaml` | Namespace | Isolates all resources in `agentic-bi` |
| `configmap.yaml` | ConfigMap | Non-sensitive environment variables |
| `secret.yaml` | Secret | API keys and auth tokens |
| `deployment.yaml` | Deployment | App pods with security context, probes, resource limits |
| `secret.yaml.example` | Template | Copy to `secret.yaml` and fill in real values |
| `service.yaml` | Service | Internal ClusterIP routing (port 80 → 3000) |
| `ingress.yaml` | Ingress | External HTTP(S) access via nginx |
| `hpa.yaml` | HPA | Auto-scales on CPU (70%) and memory (80%) |
| `pdb.yaml` | PodDisruptionBudget | Ensures ≥1 pod during voluntary disruptions |
| `networkpolicy.yaml` | NetworkPolicy | Restricts traffic to DNS (53) and HTTPS (443) egress |

## Security Features

- Runs as non-root user (UID 1001)
- Read-only root filesystem
- All Linux capabilities dropped
- Seccomp profile: RuntimeDefault
- Service account token not mounted
- Network policy restricts ingress/egress
- Secrets separated from config
