# Triage new issues on the ARC runners

`.github/workflows/triage-issue.yml` is a reusable workflow. When an issue is opened, an `arc-runner-set` runner has Claude read the code, then posts one triage comment and adds existing labels. It does not change code or open pull requests. It needs no cluster changes.

## Add it to a repo

1. Create `.github/workflows/triage.yml` on the default branch (GitHub ignores `issues` triggers on other branches):

```yaml
name: triage

on:
  issues:
    types: [opened]

permissions:
  contents: read
  issues: write

jobs:
  triage:
    uses: hummingbird-labs-dev/platform/.github/workflows/triage-issue.yml@main
```

2. In Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`), add `ANTHROPIC_API_KEY` at `/platform-services/arc`. No GitHub secret is needed.

The runner logs in with Infisical Kubernetes Auth as `arc-system/arc-runner-set-gha-rs-no-permission`, using the identity in `INFISICAL_IDENTITY_ID` on the runner pod. That identity needs:

- the service account and the `arc-system` namespace in its allowed lists
- read access to `/platform-services/arc`
- the cluster API server and a token reviewer JWT in its Kubernetes Auth settings (see the README, "Infisical no longer runs in the cluster")

## Limits

- **Private repos only.** The job is skipped in a public repo, where anyone could open an issue.
- **Claude is kept away from the cluster credentials.** It runs in a Docker container with a read-only checkout and only the Read, Grep and Glob tools. The runner's service account is not mounted there.
- The container still has network access, and it holds the Anthropic key.
