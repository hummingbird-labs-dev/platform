# Deploy an app to the cluster (push pattern)

Apps are deployed by their own GitHub Actions pipeline, not by Flux. Flux only manages the one-time prerequisites; the app repo owns only its values file and workflow; the chart is shared from `platform/charts/`. The workflow uses the chart from platform `main`, so chart changes apply on the next app deploy.

```text
push to main -> arc-runner-set builds image -> registry.lan.hummingbirdlabs.dev/<app>:sha-<sha>
             -> same job runs `helm upgrade --install --atomic` (in-cluster service account)
```

The registry and Kubernetes API are only reachable on the LAN, so the job must run on the in-cluster `arc-runner-set` runners. The runner pod's service account (`arc-system/arc-runner-set-gha-rs-no-permission`) is bound to a namespace-scoped Role per app, so it can deploy only where a Role grants it.

## 1. Platform prerequisites (one-time per app, Flux-managed)

Copy `platform/platform/deploy-targets/site/` to `deploy-targets/<name>/`, replace the name, and list it in `deploy-targets/kustomization.yaml`:

- `namespace.yaml`: restricted Pod Security namespace.
- `network-policy.yaml`: default-deny ingress except ingress-nginx.
- `deployer-rbac.yaml`: Role for what `helm upgrade --install` needs (deployments, services, ingresses, serviceaccounts, configmaps, pods, and secrets for Helm release state) and a RoleBinding to the runner service account. Namespace-scoped; widen only if the chart needs more kinds.
- `infisical.yaml`: syncs `<NAME>_URL` from Infisical `/lan/hostnames` into `<name>-secret`.

Add `<NAME>_URL` in Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`, path `/lan/hostnames`), for example `site.lan.hummingbirdlabs.dev`. Validate with `kubectl kustomize platform`, then merge to `main`.

## 2. App repo

- A Dockerfile that runs non-root on a port above 1024 with an HTTP health path.
- `deploy/values.yaml`: values for a shared chart from `platform/charts/` (`nextjs` for Next.js static sites, `spring-boot-api` for JVM services); the workflow supplies `image.tag` and `ingress.host`. The shared chart defaults: 2 replicas, zero-unavailable rolling updates, non-root, read-only root filesystem, dropped capabilities, no service account token, small limits, readiness/liveness probes.
- `.github/workflows/build.yml` (copy from `site`, change `IMAGE` and `NAMESPACE`): pull requests build only; pushes to `main` push `1.0.<run_number>`, `sha-<sha>`, and `latest`, then check out the public `platform` repo for the chart, then run `helm upgrade --install <name> platform/charts/<chart> -n <name> --values deploy/values.yaml --atomic --wait` with `image.tag=sha-<sha>` and `ingress.host` read from `<name>-secret`.

## Hostnames and exposure

Hostnames come from Infisical, never git. Internal `*.lan` hosts resolve through UniFi DNS and the internal edge Caddy. The external Caddyfile routes the root host (`CADDY_ROOT_HOST`) to the cluster ingress, so exposing an app publicly only needs its `<NAME>_URL` to be that root domain (plus DNS/Cloudflare).

## Trade-offs

- Any workflow on `arc-runner-set` can use the runner service account, so bindings are limited to the app namespaces listed above.
- Deploys are push-based: git does not hold the live image tag, and manual changes are not reverted. `--atomic` rolls a failed upgrade back automatically. Roll back by re-running an earlier workflow or applying an older `sha-` tag.
