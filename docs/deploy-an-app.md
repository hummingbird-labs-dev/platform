# Deploy an app to the cluster (push pattern)

Apps are deployed by their own GitHub Actions pipeline, not by Flux. Flux only manages the one-time prerequisites; the app repo owns only its values file and workflow; the chart is shared from `platform/charts/` and delivered as a versioned OCI artifact from `oci://registry.lan.hummingbirdlabs.dev/charts`. Apps pin a chart version, so chart changes reach an app only when its workflow bumps the pin.

```text
push to main -> arc-runner-set builds image -> registry.lan.hummingbirdlabs.dev/<app>:sha-<sha>
             -> same job runs `helm upgrade --install --atomic` (in-cluster service account)
```

The registry and Kubernetes API are only reachable on the LAN, so the job must run on the in-cluster `arc-runner-set` runners. The runner pod's service account (`arc-system/arc-runner-set-gha-rs-no-permission`) is bound to one generic ClusterRole (`app-deployer`, `platform/platform/runner-rbac/`). Nothing per app lives in this repo.

## 1. Platform prerequisites

Apps deploy into the shared, Flux-owned `applications` namespace (which already has default-deny-ingress allowing ingress-nginx and the shared `InfisicalAuth`): set `namespace.create: false` and `networkPolicy.enabled: false`, install with `--namespace applications` and a unique release name and `fullnameOverride` so resource names do not collide. The namespace notes below only apply to an app that owns its own namespace.

None per app. The shared chart creates everything the app needs in one `helm upgrade --install --take-ownership` (Helm >= 3.17) run after `kubectl create namespace <name>` (Helm cannot install a chart-owned Namespace with `--create-namespace`: it fails with "namespaces already exists"; without a pre-existing namespace it fails with "not found". The pre-created namespace is adopted and labelled by the chart): the Namespace (restricted Pod Security), a default-deny-ingress NetworkPolicy (except ingress-nginx), an `InfisicalStaticSecret` and the Deployment/Service/ServiceAccount/Ingress. Set `infisical.secretPath` and `infisical.keys` in the app's values.

The Ingress host is `<subdomain>.<domain>`: set `ingress.subdomain` in `.github/values.yaml`; the domain comes from the `cluster-vars` ConfigMap (see the platform README, "Cluster domain"). Only the Infisical keys are manual: add the app's secret keys in Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`, path `/applications/<name>`).

## 2. App repo

- A Dockerfile that runs non-root on a port above 1024 with an HTTP health path.
- `.github/values.yaml`: values for a shared chart from `platform/charts/` (currently `nextjs` for Next.js static sites); set `infisical.*` and `ingress.subdomain`; the workflow supplies `image.tag`. The shared chart defaults: 2 replicas, zero-unavailable rolling updates, non-root, read-only root filesystem, dropped capabilities, no service account token, small limits, readiness/liveness probes.
- `.github/workflows/build.yml` (copy from `application-website`, change `IMAGE`, `NAMESPACE` and the release name): pull requests build only; pushes to `main` push `1.0.<run_number>`, `sha-<sha>`, and `latest`, then run `helm upgrade --install <name> oci://registry.lan.hummingbirdlabs.dev/charts/<chart> --version <pinned> -n <name> --take-ownership --values .github/values.yaml --atomic --wait` with `image.tag=sha-<sha>`.

## Node servers and databases

The `nextjs` chart (1.3.0+ for `ingress.subdomain`) can also run a Next.js standalone server: set `env` (list of `{name, value}`) and `envFromSecret: true` to expose every key of the Infisical-synced Secret as env vars, plus `probes.path`, `resources` and `replicaCount` as needed. An app that talks to Postgres must have its namespace added to `postgres-allow-app-namespaces` (`platform/namespaces/platform-services-postgres-clients.yaml`); the chart's NetworkPolicy only restricts ingress, so egress is open.

## Hostnames and exposure

Hostnames come from Infisical, never git. Internal `*.lan` hosts resolve through UniFi DNS and the internal edge Caddy. The external Caddyfile routes the root host (`CADDY_ROOT_HOST`) to the cluster ingress, so exposing an app publicly only needs its `<NAME>_HOSTNAME` to be that root domain (plus DNS/Cloudflare).

## Trade-offs

- **The runner ClusterRole is powerful.** Because the chart creates its own namespace, the runner needs cluster-wide `namespaces` create/get/list/patch plus create/update on deployments, secrets, services, ingresses, networkpolicies and InfisicalStaticSecrets in any namespace. It cannot touch roles, rolebindings or clusterroles, and has no wildcards, but a malicious workflow on `arc-runner-set` could read or overwrite Secrets cluster-wide, relabel any namespace (including removing Pod Security labels) and then deploy a privileged workload there, which is equivalent to cluster admin. Only run trusted repos on `arc-runner-set`. Hardening options: restrict the runner group to selected repos, add a ValidatingAdmissionPolicy limiting namespace names/labels, or go back to a per-app Role.
- Deploys are push-based: git does not hold the live image tag, and manual changes are not reverted. `--atomic` rolls a failed upgrade back automatically. Roll back by re-running an earlier workflow or applying an older `sha-` tag.

## Chart versioning and publishing

- `.github/workflows/publish-charts.yaml` (platform, `arc-runner-set`) runs on changes under `charts/nextjs/` on `main` (and `workflow_dispatch`). It lints, packages, and `helm push`es each chart listed in `CHARTS` to `oci://registry.lan.hummingbirdlabs.dev/charts`. No credentials are needed (the registry has no auth).
- The version comes from `Chart.yaml`. Every chart change must bump `version`; if that version is already published the job warns and skips, so edits without a bump never ship.
- To publish another shared chart, add its name to `CHARTS`. Charts may include `ci/values.yaml` for lint-only required values (excluded from the package via `.helmignore`).
- Apps pin `CHART_VERSION` in their workflow. To adopt a new chart version, publish it first, then change the pin in the app repo.
- Manual publish from a LAN machine: `helm package charts/<chart> && helm push <chart>-<version>.tgz oci://registry.lan.hummingbirdlabs.dev/charts`.
- The registry sets `REGISTRY_HTTP_HOST` to its https host so upload redirects stay on TLS behind the internal-edge proxy; without it Helm pushes fail.

## Moving an app from Flux to a push-deploy chart

Removing an app's manifests from git while Flux (`prune: true`) owns them deletes them. Removing `kustomize.toolkit.fluxcd.io/*` labels or adding `prune: disabled` was NOT enough in practice (the site namespace was pruned when the Kustomization resumed and reconciled the old revision first). Instead: push the removal while the Kustomization is suspended, edit the Kustomization inventory (`kubectl -n flux-system edit kustomization ...` / delete the objects' entries from `.status.inventory`) or keep the objects in git until the Helm release has adopted them, and accept a brief redeploy if unsure.
