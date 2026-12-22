# 🚀 Platform

> The declarative source of truth for the Hummingbird Labs Kubernetes platform.

This repository defines the desired state for cluster- and platform-level systems only, reconciled by Flux (CD). **Applications are never deployed from this repository:** every application is deployed by push (GitHub Actions on the ARC runner, installing a registry Helm chart such as `oci://registry.lan.hummingbirdlabs.dev/charts/nextjs`) from its own repo. All changes are version-controlled so they can be reviewed, validated, reconciled, and reverted.

## 🎯 Purpose

The platform provides a repeatable path for delivering services to Kubernetes without requiring each workload to solve cluster integration, configuration, and delivery independently.

**Includes:**

- ✅ Cluster bootstrap configuration for GitOps reconciliation
- ✅ GitOps application definitions and reconciliation boundaries
- ✅ Shared platform services (ingress, certificates, identity, secrets)
- ✅ Reusable deployment building blocks (Helm charts, Kustomize bases, policies)
- ✅ Charts published to the registry for push-deployed applications (no application manifests live here)

## 🗂️ Repository Boundaries

`platform` owns Kubernetes-level desired state and application delivery. It does not provision underlying infrastructure or duplicate architecture documentation.

| Repository                                                                    | Responsibility                                                     |
| ----------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| 🏗️ [`architecture`](https://github.com/hummingbird-labs-dev/architecture)     | System design, decisions, service catalog, operational model       |
| 🔧 [`infrastructure`](https://github.com/hummingbird-labs-dev/infrastructure) | Compute, networking, DNS, and shared infrastructure                |
| ⚙️ [`configuration`](https://github.com/hummingbird-labs-dev/configuration)   | OS configuration, machine automation, Caddy setup                  |
| ☸️ [`platform`](https://github.com/hummingbird-labs-dev/platform)             | **← YOU ARE HERE** — Kubernetes state, GitOps, services, workloads |
| 🌐 [`edge`](https://github.com/hummingbird-labs-dev/edge)                     | Caddy, TLS, DNS, reverse-proxy routing                             |
| 📊 [`observability`](https://github.com/hummingbird-labs-dev/observability)   | Telemetry, dashboards, alerts, runbooks                            |

## 📐 Delivery Model

**GitOps workflow:**

```
Pull Request → Validation → Merged State → Flux Reconciliation → Kubernetes
```

Version-controlled desired state is reconciled to the cluster by Flux controllers. Direct, untracked changes should be avoided so the repository remains the authoritative record.

## ⚡ Quick Start

### Prerequisites

- ✅ `kubectl` configured to reach your cluster
- ✅ Kubernetes cluster with `NetworkPolicy` support (Cilium, Calico, etc.)
- ✅ GitHub personal access token for the organization

### Installation

**1️⃣ Install Flux CLI and verify cluster:**

```sh
brew install fluxcd/tap/flux
flux check --pre
```

**2️⃣ Create fine-grained GitHub token:**

- Organization: `hummingbird-labs-dev`
- Repository: `platform` only
- Permissions: **Contents: Read and write**
- Store in `.env` (ignored by Git)

```sh
source .env
```

**3️⃣ Bootstrap Flux:**

```sh
flux bootstrap github \
   --token-auth \
   --owner=hummingbird-labs-dev \
   --repository=platform \
   --branch=main \
   --path=bootstrap/flux-system
```

**4️⃣ Enable platform reconciliation:**

Add `platform-kustomization.yaml` to `bootstrap/flux-system/kustomization.yaml` resources, then commit and push.

**5️⃣ Verify:**

```sh
flux get sources git -A
flux get kustomizations -A
kubectl get namespace applications
kubectl get networkpolicy -n applications
```

## 📁 Folder Structure

```
platform/
├── bootstrap/flux-system/   Flux bootstrap & controllers
├── gitops/                  Flux Kustomizations (reconciliation order)
├── platform/
│   ├── controllers/         arc, metallb, ingress-nginx
│   ├── jobs/                warehouse-auth: shared Infisical login (ServiceAccount, auth-delegator, ConfigMap) for job pods
│   ├── namespaces/          Namespaces & default-deny policies
│   └── runner-rbac/         namespaced Roles for push-deploy pipelines (ARC runner)
├── platform-services/       Shared services layer: infisical (+ secrets-operator), postgres, airflow, registry, monitoring
├── charts/                  Shared Helm charts (nextjs, registry)
├── docs/                    Contributor guides
└── .github/workflows/       Manifest validation & chart publishing
```

## 🌐 Networking & Ingress

### MetalLB & nginx-ingress Controller

The platform uses two complementary components to route external traffic to Kubernetes services:

**🔌 MetalLB** — Virtual IP Manager

- Watches for `LoadBalancer` services
- Assigns real IPs from a configured pool
- Makes IPs available on your network

**🔀 nginx-ingress Controller** — Smart Router

- Reads `Ingress` routing rules
- Configures nginx at the MetalLB-assigned IP
- Routes traffic by hostname and path
- Example: `api.example.com` → service port 8080

### Architecture Diagram

```
                   🌍 External Request
                          ↓
                   🔴 Reverse Proxy
               (Caddy or similar)
                          ↓
         ┌────────────────────────────────┐
         │   MetalLB IP Manager            │
         │   (Assigns LoadBalancer IP)     │
         └────────────────────────────────┘
                          ↓
         ┌────────────────────────────────┐
         │   nginx-ingress Controller      │
         │   • Reads Ingress rules         │
         │   • Routes by hostname/path     │
         │   • Terminates TLS             │
         └────────────────────────────────┘
                          ↓
         ┌────────────────────────────────┐
         │   Application Services         │
         │   (ClusterIP, port 8080, etc)  │
         └────────────────────────────────┘
                          ↓
         ┌────────────────────────────────┐
         │   Your Kubernetes Workloads    │
         │   (Pods, Deployments, etc)     │
         └────────────────────────────────┘
```

**Configuration Files:**

- 📍 `platform/controllers/metallb/` — MetalLB Helm chart & IP pools
- 🔀 `platform/controllers/ingress-nginx/` — nginx-ingress configuration

No additional configuration needed—just define an `Ingress` resource in your deployment!

## 📦 Container Registry

The registry no longer runs in the cluster. It runs in a Proxmox LXC (Docker Compose, defined in the `infrastructure` and `configuration` repos) and is served at `registry.${DOMAIN}` through the internal edge (TLS ends there). Auth is currently off (LAN only) and will move to htpasswd. The old PV is deleted; the images left on `k8s-node-2` (`/opt/registry/data`) are a rollback copy you can remove by hand.

```bash
docker tag <app>:<tag> registry.lan.<domain>/<app>:<tag>
docker push registry.lan.<domain>/<app>:<tag>
```

## 📊 Monitoring

> **Currently removed.** The `monitoring` HelmRelease, its HelmRepository and its Infisical sync were deleted from git (it was unused and its node-exporter DaemonSet kept failing); only the PVs in `platform-services/monitoring/persistent-volumes.yaml` remain so the data is kept. Restore from git history to re-enable.

`kube-prometheus-stack` runs in the `monitoring` namespace (`platform-services/monitoring/`) as a Flux `HelmRelease`, replacing the former `monitoring1` LXC.

- **Prometheus:** 15-day retention (also capped at 17GB), 20Gi static `hostPath` PV (`prometheus-manual`, `/opt/monitoring/prometheus` on `k8s-node-3`). The Prometheus operator needs the `prometheus-manual` StorageClass object, so it is declared next to the PV; a root init container fixes data directory ownership.
- **Grafana:** default Kubernetes dashboards, 2Gi PV (`grafana-manual`, `/opt/monitoring/grafana` on `k8s-node-3`), ingress host `grafana.${DOMAIN}`, routed by the internal edge to ingress-nginx (TLS terminates at the edge).
- **Alertmanager:** enabled with defaults and no receivers. Etcd, scheduler, controller-manager and kube-proxy scraping is disabled because kubeadm binds them to localhost.
- **Non-cluster hosts:** Prometheus scrapes node_exporter (`:9100`) on the edge LXCs and Proxmox through `additionalScrapeConfigs`. The secret is rendered from Infisical, so no addresses are in git. The exporter is installed by `configuration/playbooks/node-exporter.yml`.
- **Namespace:** `privileged` Pod Security (node-exporter needs host access) with a default-deny ingress `NetworkPolicy` that allows ingress-nginx and same-namespace traffic.

Infisical keys (`InfisicalStaticSecret` `monitoring`, project `hummingbirdlabs-dev-m77-b`, env `prod`):

| Path            | Key                                  | Value                                                  |
| --------------- | ------------------------------------ | ------------------------------------------------------ |
| `/platform-services/monitoring` | `NODE_EXPORTER_TARGETS`              | Comma-separated `host:9100` list of non-cluster hosts  |
| `/platform-services/monitoring` | `GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD` | Grafana admin login                          |

Also add the Grafana hostname to `INTERNAL_HOSTS` in `/edge/internal` (see the [`edge`](https://github.com/hummingbird-labs-dev/edge) repo) and point LAN DNS at the internal edge.

## 🌬️ Airflow

Apache Airflow runs in the `platform-services` namespace (`platform-services/airflow/`) as a Flux `HelmRelease` of the official `apache-airflow` chart (pinned `1.22.x`, Airflow 3).

- **Executor:** `LocalExecutor`. The scheduler runs tasks itself, so there are no Celery workers, Redis, Flower, statsd or pgbouncer. Move to `KubernetesExecutor` if tasks outgrow the scheduler pod.
- **Metadata DB:** the in-cluster Postgres (`postgresql.platform-services.svc.cluster.local`, same namespace), database and user `airflow`. The chart's bundled Postgres is disabled.
- **DAGs:** git-sync from [`airflow-dags`](https://github.com/hummingbird-labs-dev/airflow-dags) (branch `main`, `dags/` subfolder; `PYTHONPATH=/opt/airflow/dags/repo` so the repo's `common/` and `pipelines/` import). Adding a pipeline is a commit to that repo; no cluster change.
- **ETL pipelines:** DAGs are thin `KubernetesPodOperator` tasks that run each pipeline's own image (`registry.lan.<domain>/etl-<name>`, built by that pipeline's repo CI) in the `jobs` namespace (see below). Airflow itself holds no pipeline credentials.
- **Logs:** 5Gi static `hostPath` PV (`airflow-manual`, `/opt/airflow/logs` on `k8s-node-2`). All Airflow pods are pinned to `k8s-node-2` because the volume is node-local.
- **UI/API:** ingress-nginx host `airflow.${DOMAIN}`, routed by the internal edge (TLS terminates at the edge). Login is the Airflow 3 `SimpleAuthManager` user `admin`.
- **Namespace:** shared `platform-services` (see below).

Infisical keys (`InfisicalStaticSecret` `airflow`, project `hummingbirdlabs-dev-m77-b`, env `prod`):

| Path             | Key                                                   | Value                                                          |
| ---------------- | ----------------------------------------------------- | -------------------------------------------------------------- |
| `/platform-services/airflow` | `AIRFLOW_DB_PASSWORD`                                 | Password of the `airflow` Postgres user (URL-safe characters)  |
| `/platform-services/airflow` | `AIRFLOW_FERNET_KEY`                                  | Fernet key (`python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`) |
| `/platform-services/airflow` | `AIRFLOW_API_SECRET_KEY`, `AIRFLOW_JWT_SECRET`        | Random strings (`openssl rand -hex 32`)                        |
| `/platform-services/airflow` | `AIRFLOW_ADMIN_PASSWORD`                              | Password for the `admin` UI user                               |
| `/platform-services/airflow` | `AIRFLOW_DAGS_REPO_URL`                               | HTTPS clone URL of the (public) DAGs repo                              |

One-time manual steps before the first reconcile:

```bash
# Create the metadata database and user in Postgres (use the AIRFLOW_DB_PASSWORD value)
kubectl -n platform-services exec -it postgresql-0 -- psql -U "$POSTGRES_USER" \
  -c "CREATE USER airflow WITH PASSWORD '<AIRFLOW_DB_PASSWORD>'" \
  -c "CREATE DATABASE airflow OWNER airflow"

# Create the ETL warehouse database and `etl` role (see airflow-dags/sql/bootstrap_warehouse.sql)
kubectl exec -i -n platform-services postgresql-0 -- \
  psql -U "$POSTGRES_USER" -v etl_password="'<WAREHOUSE_DB_PASSWORD>'" -f - < bootstrap_warehouse.sql

# On k8s-node-2: log directory writable by the Airflow user (uid 50000, gid 0)
sudo mkdir -p /opt/airflow/logs && sudo chown 50000:0 /opt/airflow/logs
```

Also add the Airflow hostname to `INTERNAL_HOSTS` in `/edge/internal` (see the [`edge`](https://github.com/hummingbird-labs-dev/edge) repo) and point LAN DNS at the internal edge.

## 🧰 Jobs (ETL pipeline pods)

The `jobs` namespace (`platform/namespaces/jobs-*.yaml`, `platform/jobs/`, `platform-services/jobs/`) runs run-to-completion pipeline pods launched by Airflow's `KubernetesPodOperator` from the [`airflow-dags`](https://github.com/hummingbird-labs-dev/airflow-dags) repo. Each pipeline lives in its own repo (`etl-<name>`) and image.

- **Isolation:** `restricted` Pod Security, default-deny ingress, and `jobs` is in `postgres-allow-app-namespaces` so pods can reach Postgres (5432). Egress is unrestricted, like the rest of the cluster.
- **RBAC:** `airflow-pod-runner` Role (owned by the `platform-services` layer, `platform-services/airflow/jobs-rbac/`, because it grants Airflow access) lets the Airflow `scheduler` and `triggerer` service accounts manage pods and read pod logs in `jobs` only.
- **Secrets:** the shared warehouse connection is Secret `warehouse-db` (`WAREHOUSE_DB_URL`, synced in `platform-services/jobs/warehouse-secrets.yaml`), with ServiceAccount, auth-delegator binding and ConfigMap `warehouse` in `platform/jobs/` for runtime Infisical login. Everything pipeline-specific is owned by the pipeline's repo: its CI applies an `InfisicalStaticSecret` producing Secret `etl-<name>` into `jobs` (`deploy/` in the repo; the runner's `app-deployer` role allows it), and the pod loads both Secrets via `envFrom`. For `etl-ynab`:

| Path           | Key                     | Value                                                    |
| -------------- | ----------------------- | -------------------------------------------------------- |
| `/platform-services/postgres` | `WAREHOUSE_DB_PASSWORD` | Password of the `etl` Postgres user (URL-safe characters); used by `warehouse-db` |
| `/applications/etl-ynab` | `YNAB_API_TOKEN`        | YNAB personal access token                               |
| `/applications/etl-ynab` | `YNAB_BUDGET_ID`        | Budget UUID, or `last-used`                              |

- **Images:** pulled from the in-cluster container registry through its edge hostname (TLS at the edge, no auth), exactly like the `application-website` image, so no node or `imagePullSecrets` configuration is needed.
- **Warehouse DB (one-time):** create the `etl` role and `warehouse` database with `airflow-dags/sql/bootstrap_warehouse.sql`:

```bash
kubectl exec -i -n platform-services postgresql-0 -- sh -c \
  'psql -U "$POSTGRES_USER" -v etl_password="'"'"'<WAREHOUSE_DB_PASSWORD>'"'"'" -f -' < bootstrap_warehouse.sql
```

Adding a pipeline: new `etl-<name>` repo, a `deploy/infisical-static-secret.yaml` applied by its CI, a DAG in `airflow-dags` (see its README).

## 🗄️ Platform services

Flux order: `platform-baselines` → `infisical` (Infisical and its Secrets Operator, path `./platform-services/infisical`, applied by its own Kustomization so it is Ready first) → `platform-services` (own Kustomization, path `./platform-services`). Shared services (postgres, airflow, registry, monitoring; monitoring keeps its own namespace) live in `platform-services/`; the `platform-services` namespace holds: `postgres/` (plain StatefulSet, `postgresql.platform-services.svc.cluster.local:5432`), `airflow/` and `registry/`. The namespace has `baseline` Pod Security and a default-deny ingress `NetworkPolicy` that allows ingress-nginx (also used for the external TCP 5432 passthrough, `platform-services/postgres-postgresql`) and same-namespace traffic. Namespaces that may reach Postgres are listed in `postgres-allow-app-namespaces` (`platform/namespaces/platform-services-postgres-clients.yaml`); add a namespace there to grant access. Secrets for these services are synced by `InfisicalStaticSecret`s in `platform-services` that still use the shared `applications` `InfisicalAuth`.

### Postgres backups

`platform-services/postgres/backup.yaml` runs `pg_dumpall` every night at 02:17 UTC into `/opt/postgres/backups` on `k8s-node-2` and keeps 14 days. Every Sunday `postgres-restore-check` restores the newest dump into a throwaway server inside its pod and prints a table count per database. The dumps survive the loss of `k8s-node-1`, but not of the Proxmox host that runs both nodes, so copy them off that host.

Before Flux applies it, create the directory on `k8s-node-2`:

```bash
sudo install -d -o 999 -g 999 -m 700 /opt/postgres/backups
```

Run both jobs once by hand after the first deploy:

```bash
kubectl -n platform-services create job --from=cronjob/postgres-backup backup-now
kubectl -n platform-services wait --for=condition=complete job/backup-now --timeout=10m
kubectl -n platform-services create job --from=cronjob/postgres-restore-check restore-now
kubectl -n platform-services wait --for=condition=complete job/restore-now --timeout=10m
kubectl -n platform-services logs job/restore-now
```

### Infisical layout

One layer folder with one subfolder per app in project `hummingbirdlabs-dev-m77-b`, env `prod` (read non-recursively; each `InfisicalStaticSecret` lists the exact folders it needs): `/edge` (edge repo; `/edge/external`, `/edge/internal`), `/platform-services/<app>` (`postgres`, `airflow`, `registry`, `monitoring`), `/applications/<app>` (`site`, `etl-ynab`). A key lives in the folder of the app that owns it; consumers add that folder as an extra entry in `spec.sources` (`etl-ynab` also reads `/platform-services/postgres` for `WAREHOUSE_DB_PASSWORD`). Never duplicate a key across folders.

### Renaming/moving the Postgres namespace (`backing-services` → `platform-services`)

The data lives on the `data-postgres-0` PV (`persistentVolumeReclaimPolicy: Retain`, `/opt/postgres/data` on `k8s-node-1`). Deleting the old claim or namespace never deletes that directory; the claim only has to be recreated in the new namespace and the PV unbound from the old claim. Flux does not prune the StatefulSet's PVC (it is created by the StatefulSet, not in git), so the old claim must be removed by hand. Run this **before** pushing the change that Flux reconciles:

```bash
# 1. Stop Flux from reconciling the old layout and take a safety dump
flux suspend kustomization platform-services
kubectl -n backing-services exec postgresql-0 -- sh -c 'pg_dumpall -U "$POSTGRES_USER"' > postgres-backup.sql   # keep outside git

# 2. Stop Postgres and confirm the PV is Retain
kubectl -n backing-services scale statefulset postgresql --replicas=0
kubectl get pv data-postgres-0 -o jsonpath='{.spec.persistentVolumeReclaimPolicy}{"\n"}'   # must print Retain

# 3. Remove the old objects; the PV goes Released and the data stays on disk
kubectl -n backing-services delete statefulset postgresql
kubectl -n backing-services delete pvc data-postgresql-0

# 4. Clear the stale claimRef so the new claim can bind the same PV
kubectl patch pv data-postgres-0 --type merge -p '{"spec":{"claimRef":null}}'

# 5. Push the change and resume Flux. The new StatefulSet creates
#    platform-services/data-postgresql-0 which binds data-postgres-0 (the only PV in `postgres-manual`).
flux resume kustomization platform-services
flux reconcile kustomization platform-baselines --with-source
flux reconcile kustomization platform-services
kubectl -n platform-services get pods,pvc
kubectl get pv data-postgres-0   # Bound to platform-services/data-postgresql-0
```

Clients must use `postgresql.platform-services.svc.cluster.local`. The same `claimRef` clearing applies to the `airflow-logs` PV.

### Moving the registry (`registry` → `platform-services`)

Same pattern: the `registry-data` PV is `Retain` (`/opt/registry/data` on `k8s-node-2`), so the images survive; only the claim is recreated. The old namespace is owned by `platform-baselines` and the HelmRelease by `platform-services`, so suspend both to stop them racing, and expect a few minutes of registry downtime:

```bash
flux suspend kustomization platform-services platform-baselines
# push the change, then:
kubectl -n registry delete helmrelease registry        # uninstalls chart, deletes the PVC; PV stays
kubectl patch pv registry-data --type merge -p '{"spec":{"claimRef":null}}'
flux resume kustomization platform-services && flux reconcile kustomization platform-services --with-source
kubectl -n platform-services get pods,pvc              # pvc Bound to registry-data
curl -s https://registry.lan.<domain>/v2/_catalog      # same images as before
flux resume kustomization platform-baselines           # removes the empty `registry` namespace
```

## 🚀 Deploying Apps

Push-deployed apps (build → registry → helm from the ARC runner) are described in [docs/deploy-an-app.md](docs/deploy-an-app.md).

## 📋 Operating Principles

- 🔍 **Desired state is reviewed state** — All changes via pull requests
- 🔄 **Reuse over repetition** — Shared packages, not copied configuration
- 🛡️ **Safe delivery by default** — Versioned, health-checked, rollback-friendly
- 🔐 **Security first** — No credentials, internal endpoints, or topology in Git
- 📊 **Observability built-in** — Integrate with observability repository

### Application secrets (managed by Infisical)

Workloads in the `applications` namespace consume secrets via native
Kubernetes `Secret` objects that are continuously reconciled from the
self-hosted Infisical instance by the
[Infisical Secrets Operator](platform-services/infisical/secrets-operator).
Authentication uses
[Kubernetes Auth](https://infisical.com/docs/documentation/platform/identities/kubernetes-auth):
Infisical validates a short-lived ServiceAccount token via the cluster's
`TokenReview` API, so no client secrets are stored in Git.

#### Shared platform bootstrap

Once, at the platform level (`platform-services/infisical/bootstrap/`), the
repository defines:

- `ServiceAccount infisical-secrets` in `applications` — shared by every
  app in that namespace.
- `ClusterRoleBinding` to `system:auth-delegator` on that SA — lets
  Infisical validate the client's own token (no long-lived reviewer JWT).
- `Secret infisical-identity` — holds the single machine identity ID used
  by every app in `applications`.
- `InfisicalConnection infisical` — points at the cluster-internal
  Infisical service.
- `InfisicalAuth applications` — the shared K8s auth CR that every
  `InfisicalStaticSecret` in the namespace references.

One placeholder must be filled in after the Infisical UI setup:

| Placeholder | File | Where to get it |
| --- | --- | --- |
| `REPLACE_WITH_MACHINE_IDENTITY_ID` | `platform-services/infisical/bootstrap/identity-secret.yaml` | Infisical UI → Access → Identities → `applications-k8s` → Identity ID |

#### One-time Infisical UI setup

1. Create a Machine Identity called `applications-k8s` at the
   **Organization** level:
   - Delete the default Universal Auth method.
   - Add **Kubernetes Auth** with:
     - Kubernetes host: `https://kubernetes.default.svc.cluster.local`
     - Token Reviewer JWT: *leave empty* (client-JWT self-review)
     - Allowed service account names: `infisical-secrets`
     - Allowed namespaces: `applications`
     - Verify TLS Certificate: off (PoC; can be tightened later)
2. Copy the Identity ID into
   `platform-services/infisical/bootstrap/identity-secret.yaml` and commit.

#### Onboarding a new app

For each application that needs secrets from Infisical:

1. **In Infisical UI**: use the shared `Hummingbirdlabs.dev` project
   (one project, all apps). Ensure the `prod` environment exists, add
   this app's secrets — either at path `/` or under a folder like
   `/<app>` if you want isolation. The shared `applications-k8s`
   identity is already attached with **Viewer** role, so new apps get
   read access automatically. Copy the Project Slug (visible in the
   URL bar while inside the project, e.g. `hummingbirdlabs-dev-a1b2`).
2. **In this repo**: add a single `infisical.yaml` file under the app's
   directory containing only an `InfisicalStaticSecret` (see
   `platform-services/jobs/warehouse-secrets.yaml` as the example). Set:
   - `spec.sources[0].projectSlug` to the Project Slug from step 1.
   - `spec.sources[0].secretPath` to `/` or `/<folder>` matching where
     the secrets live in Infisical.
   - `spec.targets[0].name` to the K8s Secret name the app's Deployment
     already reads via `envFrom`.
   - **Recommended:** always use `spec.targets[0].template` to
     *explicitly* project only the keys this app needs. This decouples
     what a folder holds from what a single app sees, so you can safely
     store many shared secrets in one folder (e.g. `/applications/<app>`)
     without leaking unrelated values into every consumer's Secret.
     Access each source value as `{{ .KEY_NAME.Value }}`.

   Example template pattern:

   ```yaml
   targets:
     - name: <app>-secret
       kind: Secret
       creationPolicy: Owner
       template:
         engineVersion: v1
         data:
           APP_HOSTNAME: "{{ .APP_HOSTNAME.Value }}"
           # only the keys this app actually needs
   ```
3. **In the app's kustomization**: add `- infisical.yaml` to `resources`.
4. Commit; the operator will create and refresh the target Secret every
   60s. Roll the app to pick up the values:

   ```sh
   kubectl rollout restart deployment/<app> -n applications
   ```

The app's `Deployment` and other manifests do not change — the operator
simply becomes the thing that produces the `Secret` that `envFrom`
already references.

### Infisical bootstrap secrets

The self-hosted Infisical instance in `platform-services/infisical` requires a
Kubernetes Secret named `infisical-secrets` in the `platform-services` namespace. It holds
`AUTH_SECRET`, `ENCRYPTION_KEY`, `SITE_URL`, and `ALLOW_INTERNAL_IP_CONNECTIONS`.
Keep values in `platform-services/infisical/.env` (gitignored) using
[`.env.example`](platform-services/infisical/.env.example) as a template:

```sh
openssl rand -base64 32           # → AUTH_SECRET
openssl rand -hex 16              # → ENCRYPTION_KEY
```

Create the Secret after `platform-baselines` has created the namespace and before the
`infisical` Kustomization's HelmRelease starts (otherwise the Infisical pods crash-loop
until it exists):

```sh
kubectl create secret generic infisical-secrets \
  -n platform-services \
  --from-env-file=platform-services/infisical/.env \
  --dry-run=client -o yaml | kubectl apply -f -
```

> ⚠️ **Store `ENCRYPTION_KEY` outside the cluster.** Without it, encrypted data in
> the Infisical database cannot be recovered — even from a backup.

The bundled in-cluster PostgreSQL and Redis are **not** highly available. Their
data is persisted via **two hand-provisioned `PersistentVolume` objects**
(`platform-services/infisical/persistent-volumes.yaml`) that map to
directories on node `k8s-node-1`:

| Component | PV name | Host path on `k8s-node-1` | Size |
| --------- | --------------------- | ------------------------- | ---- |
| Postgres  | `infisical-postgres`  | `/opt/infisical/postgres` | 8 Gi |
| Redis     | `infisical-redis`     | `/opt/infisical/redis`    | 8 Gi |

Both PVs use a dedicated non-provisioning `StorageClass` called
`infisical-manual` (`provisioner: kubernetes.io/no-provisioner`), so no
dynamic provisioner is needed and no other workload can accidentally claim
these volumes. The Postgres and Redis pods are pinned to `k8s-node-1` via
`nodeAffinity` on the PVs; node failure will make the data unavailable
until `k8s-node-1` returns. Suitable for proof-of-concept only.

**Infisical no longer runs in the cluster.** The server, its Postgres and Redis run in a Proxmox LXC (Docker Compose, see the `infrastructure` and `configuration` repos) at `infisical.${DOMAIN}`, fronted by the internal edge. The operator and the ARC runner use the same hostname. The old PVs and PVCs are deleted; the data left on `k8s-node-1` (`/opt/infisical`) is a rollback copy you can remove by hand. The Kubernetes Auth identity must point at the cluster API server (`https://<master>:6443`, CA and token-reviewer JWT) because Infisical can no longer reach the in-cluster Service.

Before Flux reconciles for the first time, create the host directories on
`k8s-node-1`:

```sh
sudo mkdir -p /opt/infisical/postgres /opt/infisical/redis
sudo chmod 0700 /opt/infisical/postgres /opt/infisical/redis
```

Infisical is exposed via the existing `ingress-nginx` controller at the hostname configured in
`platform-services/infisical/helm-release.yaml` (`ingress.hostName`), which
must match `SITE_URL`.

## 🗺️ Roadmap

| Phase            | Goal                                                      |
| ---------------- | --------------------------------------------------------- |
| 1️⃣ **Bootstrap** | Install Flux, establish GitOps reconciliation             |
| 2️⃣ **Services**  | Deploy shared platform services (ingress, certs, secrets) |
| 3️⃣ **Workloads** | Add reusable patterns, deploy applications                |
| 4️⃣ **Controls**  | Policies, validation, promotion, recovery docs            |

## 🤝 Contributing

Keep changes:

- ✅ Focused and declarative
- ✅ Reviewed and validated
- ✅ Free of credentials and topology

Refer to [`architecture`](https://github.com/hummingbird-labs-dev/architecture) for platform decisions.


## Cluster domain

The LAN domain is defined once, as `DOMAIN` in [`bootstrap/flux-system/cluster-vars.yaml`](bootstrap/flux-system/cluster-vars.yaml) (ConfigMap `flux-system/cluster-vars`). The `platform-baselines` and `platform-services` Kustomizations use it as `postBuild.substituteFrom`, so manifests and HelmRelease values write hosts as `<name>.${DOMAIN}`. A literal `$` in those manifests must be written `$${...}`. Push-deployed apps set only `ingress.subdomain` on the `nextjs` chart (1.3.0+), which reads `DOMAIN` from the same ConfigMap via `lookup`. The internal edge Caddy is configured separately (`INTERNAL_HOSTS` in Infisical `/edge/internal`) and must cover `*.<DOMAIN>`.
