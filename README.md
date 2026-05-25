# WordPress on Kubernetes — Setup Guide

Multi-environment WordPress deployment using Docker, Helm, FluxCD GitOps, and the mariadb-operator.

## Architecture

```
wordpress/
├── Dockerfile                          # Multi-stage: WP-CLI builder + wordpress:latest
├── docker-compose.yml                  # Local dev: MySQL + WordPress on :8080
├── helm/                               # Direct Helm deploy (alternative to GitOps)
│   ├── values.yaml
│   └── deploy.sh
├── k8s/
│   └── operator/                       # mariadb-operator Flux manifests
│       ├── helmrepository.yaml
│       ├── helmrelease.yaml
│       └── kustomization.yaml
├── apps/wordpress/
│   ├── base/                           # Shared K8s manifests
│   │   ├── deployment.yaml
│   │   ├── service.yaml
│   │   ├── ingress.yaml
│   │   ├── mariadb.yaml                # MariaDB CR (mariadb-operator)
│   │   ├── mariadb-database.yaml
│   │   ├── mariadb-user.yaml
│   │   └── mariadb-grant.yaml
│   └── overlays/
│       ├── staging/                    # NS: wordpress-staging, host: app.staging.local
│       └── production/                 # NS: wordpress-production, host: app.local, HPA 2-5
└── clusters/my-cluster/               # Flux cluster config
    ├── kustomization.yaml
    ├── wordpress-operator.yaml
    ├── wordpress-staging.yaml
    ├── wordpress-production.yaml
    └── flux-system/
        ├── gotk-sync.yaml
        └── kustomization.yaml
```

## Prerequisites

- Docker (via snap)
- kubectl configured for a running cluster (k3s/kind/etc.)
- Helm (`/snap/bin/helm`)
- FluxCD bootstrapped in the cluster watching `ssh://git@github.com/AlexanderKorotchikov/rd-wordpress`
- `metrics-server` installed in cluster (required for HPA in production)
- Traefik ingress controller installed (k3s includes it by default)

---

## Step 1 — Build and push the Docker image

```bash
cd /home/korotchykov.o/Projects/rd/wordpress

docker build -t sasha543/wordpress-custom:latest .
docker push sasha543/wordpress-custom:latest
```

If you get a permission error:
```bash
sudo snap restart docker
# Wait ~10 seconds, then retry the build
```

---

## Step 2 — Local dev with Docker Compose

```bash
cd /home/korotchykov.o/Projects/rd/wordpress

# First run or after a crash — clean start:
docker compose down -v
docker compose up -d

# Check status:
docker compose ps
docker compose logs wordpress
```

WordPress available at: http://localhost:8080

---

## Step 3 — Install mariadb-operator via Flux

The operator is deployed via FluxCD using the `./k8s/operator` path (two HelmReleases: CRDs first, then the operator with `dependsOn`).

After the repo is pushed, Flux will pick it up automatically. To check status:

```bash
script -q -c "kubectl get helmrelease -n flux-system" /dev/null
script -q -c "kubectl get pods -n mariadb-operator" /dev/null
```

Wait until the operator pod is `Running` before proceeding.

To manually trigger sync:
```bash
script -q -c "kubectl annotate kustomization wordpress-cluster -n flux-system reconcile.fluxcd.io/requestedAt=$(date -u +%FT%TZ) --overwrite" /dev/null
```

---

## Step 4 — Deploy Staging environment

Flux deploys staging automatically from `./apps/wordpress/overlays/staging` once the repo is pushed and the operator is ready.

Staging specs:
- Namespace: `wordpress-staging`
- Replicas: 1 (fixed)
- MariaDB: 2Gi storage, minimal resources
- Ingress: `app.staging.local`

To check:
```bash
script -q -c "kubectl get pods -n wordpress-staging" /dev/null
script -q -c "kubectl get mariadb -n wordpress-staging" /dev/null
script -q -c "kubectl get ingress -n wordpress-staging" /dev/null
```

---

## Step 5 — Deploy Production environment

Flux deploys production automatically from `./apps/wordpress/overlays/production`.

Production specs:
- Namespace: `wordpress-production`
- Replicas: 2–5 (HPA, CPU threshold 70%)
- MariaDB: 5Gi storage, higher resources, InnoDB tuning
- Ingress: `app.local`

To check:
```bash
script -q -c "kubectl get pods -n wordpress-production" /dev/null
script -q -c "kubectl get hpa -n wordpress-production" /dev/null
script -q -c "kubectl get mariadb -n wordpress-production" /dev/null
```

---

## Step 6 — Configure /etc/hosts for local access

Get the cluster node IP:
```bash
script -q -c "kubectl get nodes -o wide" /dev/null
```

Add entries to `/etc/hosts` (replace `<NODE_IP>` with your cluster node IP, typically `172.20.0.2` for k3s):
```
<NODE_IP>  app.staging.local
<NODE_IP>  app.local
```

Then access:
- Staging: http://app.staging.local
- Production: http://app.local

---

## Step 7 (optional) — Direct Helm deploy (without GitOps)

```bash
cd /home/korotchykov.o/Projects/rd/wordpress
bash helm/deploy.sh
```

Or manually:
```bash
script -q -c "helm upgrade --install wordpress oci://registry-1.docker.io/bitnamicharts/wordpress \
  --namespace wordpress \
  --create-namespace \
  --values helm/values.yaml \
  --wait --timeout 10m" /dev/null
```

WordPress available via NodePort: http://<NODE_IP>:30080

---

## Environment differences

| Feature | Staging | Production |
|---|---|---|
| Namespace | `wordpress-staging` | `wordpress-production` |
| Replicas | 1 (fixed) | 2–5 (HPA) |
| MariaDB storage | 2Gi | 5Gi |
| MariaDB resources | 100m CPU / 256Mi | 200m CPU / 512Mi |
| InnoDB tuning | No | Yes |
| Ingress host | `app.staging.local` | `app.local` |