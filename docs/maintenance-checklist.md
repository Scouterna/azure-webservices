# Maintenance checklist

The steps of one maintenance cycle, in order. The *why* behind each step, and
the cadences, are in [maintenance.md](maintenance.md); read it once before
your first cycle.

**How to use it.** Open a `Task` issue titled "Run the YYYY-QN maintenance
cycle", paste the checklist sections into it, and tick items as you go. Each
upgrade is its own PR with `(#N)` in its title but no `Fixes #N`; the issue
closes when the cycle does. Every command here only reads, except where a step says it changes the
cluster.

```bash
export KUBECONFIG=<the live cluster's kubeconfig>
```

## 1. Before you start

- [ ] Every ArgoCD app is `Synced`/`Healthy`. Fix anything that isn't **before**
      upgrading, or you won't know which change broke what.
      `kubectl -n argocd get applications`
- [ ] No platform alert is firing in Slack, and none is silenced and forgotten.
- [ ] No project has a launch or staging round on in the next days. Ask in Slack;
      there is no maintenance window (volunteers work any day), so this is the
      only protection projects get.

## 2. Inventory

- [ ] Run `scripts/maintenance-inventory.sh` (about a minute). It prints every
      pin next to the newest upstream release: Helm charts, the Gateway API
      CRDs, the images pinned in files, ArgoCD and the AKS minor. Paste the output
      into the issue.
- [ ] Mark each row as patch, minor or major, and drop what isn't due per the
      cadence table. Two rows need judgement, not arithmetic:
  - **loki**: "latest" is the grafana-community chart. Never move to
    grafana.github.io `7.x`, which is a different (enterprise) product.
  - **gateway-api-crds**: the target is what Traefik's *new* version is built
    against, which the row shows, not the newest Gateway API release.

## 3. Health checks

These find problems that upgrades don't fix and the alerts don't catch.

- [ ] **Images still pullable:** `scripts/check-images-pullable.sh`. Any `FAIL`
      goes down at the next node upgrade, at most a week away, so it is the first
      thing to fix. A `401` on a project's private image (one the pod pulls with
      an `imagePullSecret`) is a false alarm: the script asks anonymously.
- [ ] **Audit logs arriving, cap not hit:** the "Audit logs are actually
      arriving" queries in [install.md](install.md). `latest` within the hour,
      `dataIngestionStatus` = `RespectQuota`.
- [ ] **Velero backups ran:** `velero backup get`. Last night's
      `daily-projects-*` is `Completed`, and so is the latest `weekly-full`
      (`PartiallyFailed` is tolerated there, never on `daily-projects`).
- [ ] **Postgres archiving:** `kubectl get cluster -n postgres shared -o
      jsonpath='{.status.conditions}' | tr ',' '\n' | grep -i archiv`. The
      `ContinuousArchiving` condition must be `True`.
- [ ] **Warning signs upstream:** any pinned project without a release for a
      year, a licence change, or a fork taking its users. Write each one up as an
      issue now, not when it breaks.

## 4. Upgrade, one component at a time

Order: patches first (they prove the loop and are cheap to revert), then
minors, then majors. Leave the Postgres image and anything that restarts Dex or
Traefik for a time when an outage of a few minutes is acceptable.

Repeat for each component:

- [ ] Read **every** changelog between the pin and the target, not just the
      last one. Look for breaking changes, removed or renamed values, and CRD
      changes.
- [ ] Branch from `main`, then bump the pin. Where the pin lives:

  | Component | Pin |
  |---|---|
  | Helm charts | `targetRevision` in `k8s/argocd/infra-apps/<app>.yaml` |
  | Gateway API CRDs | `targetRevision` in `gateway-api-crds.yaml`; **its own PR, merged and verified before Traefik's** |
  | Headlamp | image tag in `k8s/infra-manifest/headlamp/deployment.yaml` |
  | Barman Cloud Plugin | replace the vendored manifest per the README beside it; it carries the `ObjectStore` CRD |
  | Telemetry store (Silo) | image digest in **both** `telemetry-store/values.yaml` and `telemetry-store-buckets/create-buckets-job.yaml` |
  | Shared Postgres | `imageName` in `k8s/infra-manifest/postgres/cluster.yaml`; same major and flavour (`-standard-trixie`) |
  | ArgoCD | not in Git: the hand-applied `install.yaml` in [install.md](install.md); bump that line too |

- [ ] For a chart, render old and new with our values and read the diff:
      ```bash
      for v in <old> <new>; do helm template <rel> <chart> --repo <url> --version $v \
        -n <ns> -f k8s/infra-manifest/<svc>/values.yaml > /tmp/<svc>-$v.yaml; done
      diff /tmp/<svc>-<old>.yaml /tmp/<svc>-<new>.yaml
      ```
      A template error means the values file needs changing. On a major,
      also diff our values against the new chart's `helm show values`.
- [ ] Open the PR with a Conventional title, for example
      `chore(cert-manager): bump chart to v1.21.3 (#N)`. In the body, say what the
      rendered diff shows, the blast radius and how you will verify. Add
      `!` (`chore(traefik)!:`) only if projects must act.
- [ ] After merge, refresh `infra-root` if the PR changed a `targetRevision`
      (it owns the Application spec), then the app.
- [ ] Check that ArgoCD is on the new revision and the pods run the
      new image. Synced alone proves nothing:
      `kubectl -n <ns> get pods -o jsonpath='{..image}' | tr ' ' '\n' | sort -u`
- [ ] Verify the **effect**, with the check for that component:

  | Component | Works when |
  |---|---|
  | cert-manager | `kubectl get certificates -A`: all `Ready=True`; `kubectl get clusterissuers`: both `Ready` |
  | Traefik + Gateway API | an infra app and a project site answer over HTTPS; `kubectl get ingressroutes -A` unchanged |
  | External Secrets | `kubectl get externalsecrets -A`: all `SecretSynced` |
  | Sealed Secrets | controller's cert fingerprint equals Key Vault's and `k8s/access/sealed-secrets.crt`'s (install.md, "adopted the DURABLE key"); the controller is still closed (install.md §11) |
  | Dex | an SSO `kubectl` login works; if `401`, compare the token's `kid` first (maintenance.md) |
  | kube-prometheus-stack | Prometheus targets up, Alertmanager reaches Slack, Grafana dashboards have data |
  | Loki / Alloy | Grafana Explore shows logs from the last few minutes; per-minute line counts have no gap. An Alloy restart logs about a minute of Loki `400`s ("timestamp too old") as it replays: harmless |
  | Thanos / telemetry store | a Grafana query older than Prometheus's local retention returns data |
  | Velero | `BackupStorageLocation` `Available`; the next scheduled backup `Completed` |
  | CloudNativePG / Barman / Postgres image | cluster `healthy`, `ContinuousArchiving=True`, a WAL archived (allow `archive_timeout`, 5 min), projects reconnected (lazy apps only on their next request: check their logs). Operator, plugin and image upgrades all restart the single primary: about **3 min** of outage for every project, not seconds |
  | Headlamp | loads and SSO works |
  | ArgoCD Image Updater | logs show image checks, no auth errors |
  | ArgoCD | UI and SSO work, every app still `Synced` |

## 5. AKS minor (when due)

- [ ] Due when the running minor is the oldest one AKS still supports (the
      inventory's `aks-kubernetes` row); otherwise skip.
- [ ] Bump `kubernetesVersion` in `infra/aks.bicep` and the bicepparam; deploy
      per maintenance.md "AKS upgrades". **Changes the cluster:** a node blip.
- [ ] **A separate, later PR:** bump `pod-security.kubernetes.io/enforce-version`
      in every project namespace and in `k8s/projects/_template/`.

## 6. Close the cycle

- [ ] `scripts/maintenance-inventory.sh` once more; paste it into the issue next
      to the first run. Every row is either current or has a reason recorded.
- [ ] Update the "Current pins" table in [maintenance.md](maintenance.md).
- [ ] Anything that surprised you goes into maintenance.md (or this checklist),
      so the next cycle doesn't hit it.
- [ ] Close the issue and rewrite its body to say what was done.
