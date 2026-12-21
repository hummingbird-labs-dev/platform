# Runbook: Infisical into `platform-services` (temporary, delete after the move)

Moves Infisical, its Postgres/Redis and the Secrets Operator from namespaces `infisical` and
`infisical-secrets-operator` into `platform-services`, reusing the same PVs (no data copy).
Expected Infisical outage: 20-30 minutes (the pods need ~7 minutes to become Ready).
Run it when no CI deploy and no Airflow `ynab` run is due. Running workloads keep their
already-synced Secrets; only new syncs, deploys and the UI are affected.

Prerequisite: PR "Disable Flux prune on Infisical PVs and StorageClass" is merged and reconciled.

## Before merging the move PR

1. Confirm `ENCRYPTION_KEY` and `AUTH_SECRET` are stored outside the cluster.
2. Keep the operator's CRDs when Helm uninstalls the old release, otherwise every
   `InfisicalStaticSecret` and the Secrets they own are deleted:
   `kubectl get crd -o name | grep secrets.infisical.com | xargs -I{} kubectl annotate {} helm.sh/resource-policy=keep --overwrite`
3. Back up: `kubectl -n infisical exec <postgres pod> -- pg_dump ...` to a file off the cluster.
4. Copy the bootstrap Secret into the new namespace (values never leave the cluster):
   `kubectl -n infisical get secret infisical-secrets -o json | jq 'del(.metadata.uid,.metadata.resourceVersion,.metadata.creationTimestamp,.metadata.ownerReferences,.metadata.managedFields) | .metadata.namespace="platform-services"' | kubectl apply -f -`
5. Quiesce: `flux suspend helmrelease infisical -n infisical`, then scale the Infisical Deployment and the
   Postgres/Redis StatefulSets in `infisical` to 0 (Postgres last, for a clean shutdown). On `k8s-node-1` take a cold copy:
   `sudo tar -C /opt -czf /root/infisical-backup.tgz infisical` (store it off the node too).

## Cutover

1. Merge the move PR. `platform-baselines` uninstalls the old releases (PVCs stay: StatefulSet PVCs
   are not deleted by Helm) and creates the shim Service; the `infisical` Kustomization installs the new
   releases. The new Infisical ingress may fail once while the old host is still registered; it retries.
2. Release the PVs from the old claims. After the old releases are gone:
   `kubectl -n infisical delete pvc data-postgresql-0 redis-data-redis-master-0`
   `kubectl patch pv infisical-postgres infisical-redis --type merge -p '{"spec":{"claimRef":null}}'`
   The pre-created PVCs in `platform-services` then bind and the StatefulSets start.
3. Let the new operator adopt the kept CRDs (they still name the old namespace as release owner):
   `kubectl get crd -o name | grep secrets.infisical.com | xargs -I{} kubectl annotate {} meta.helm.sh/release-namespace=platform-services --overwrite`
   Then `flux reconcile helmrelease secrets-operator -n platform-services`.
4. Wait for `flux get kustomizations infisical` to be Ready.

## Verify

- `kubectl -n platform-services get pods` (infisical x2, infisical-postgres-0, infisical-redis-master-0).
- Log in to `https://infisical.<DOMAIN>`; secrets are present (the DB came from the same PV).
- `kubectl get infisicalstaticsecrets -A` all reconcile; touch a value and see it sync.
- One edge deploy and one `ynab` run succeed (they use the shim DNS name).

## Rollback

- Before the PV release (cutover step 2): revert the move PR; the old PVCs and data are untouched.
- After: revert the PR, delete the new PVCs, patch the PVs' `claimRef` to null again, let the old
  HelmRelease recreate its PVCs. Host directories are unchanged; if damaged, restore the tar from
  before-merge step 5 or `pg_dump`.

## Cleanup (separate PRs)

- `platform/controllers/arc/arc-runners-scale-set-release.yaml`: set `INFISICAL_URL` to
  `http://infisical-infisical-standalone-infisical.platform-services.svc.cluster.local:8080`.
- `etl-ynab`: change `DEFAULT_INFISICAL_URL` the same way and release the image.
- Then delete `platform/controllers/infisical/` (shim and the `infisical` namespace) and this runbook.
