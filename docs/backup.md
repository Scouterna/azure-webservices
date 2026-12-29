# Backup and restore

What is backed up on this cluster, how, where it goes, what is **not** covered,
and how to get data back. This is the one page to point to when someone asks
"is my data safe?"

The backups below were checked against the live cluster on 2026-12-29. **Restores
are less proven than backups:**

| Restore of | Tested? |
|---|---|
| `files-shared` volumes | Yes, on this cluster, 2026-10-03: into a second namespace, checksums identical |
| `disk-*` volumes | On an earlier cluster only, 2026-08-10: in place and into a second namespace, checksums identical |
| The shared PostgreSQL | Yes, on this cluster, 2026-12-29: to a chosen second, into a second server, all databases intact ([postgres.md](postgres.md#restore-drill--do-this-once-on-a-test-cluster)) |
| Everything, after losing the cluster | **Never.** See [What survives losing the cluster](#what-survives-losing-the-cluster) |

## At a glance

| What | How | When | Kept | Lives in | Survives losing the cluster? |
|---|---|---|---|---|---|
| Project namespaces: Kubernetes objects | Velero `daily-projects` | 02:00 daily | 14 days | `velero` blob container | **Yes** |
| Project `files-shared` volumes | Velero + Kopia file copy | 02:00 daily | 14 days | `velero` blob container | **Yes** |
| Project `disk-*` volumes | Velero CSI disk snapshot | 02:00 daily | 14 days | Azure snapshot in the **node** resource group | **Unverified, probably not** |
| Everything incl. infra namespaces | Velero `weekly-full` | 03:00 Sundays | 90 days | as above | Objects and file copies yes; disk snapshots as above |
| Shared PostgreSQL (all project databases) | CloudNativePG + Barman Cloud: base backup + continuous WAL | 02:30 daily + continuous | 90 days | `cnpg-shared` blob container | **Yes** |
| A project's own Postgres instance | Same mechanism, own container | per project | per project | `cnpg-<project>` blob container | **Yes** |
| Cluster definition, ArgoCD apps, Helm values | Git (`main`) | every commit | forever | GitHub | **Yes** |
| Committed `SealedSecret`s | Git, plus the sealing key in Key Vault | — | — | GitHub + Key Vault | **Yes** |
| Infra secrets (OAuth secrets, storage keys, sealing key) | Key Vault, soft-delete + purge protection | — | 90 days after delete | Key Vault | **Yes** |
| API-server audit log | Log Analytics workspace | continuous | 30 days searchable, 365 in total | `$INFRA_RG` | **Yes** (a log, not a backup) |
| Metrics and logs (Prometheus, Loki, Thanos) | Velero `weekly-full` only | 03:00 Sundays | 90 days | see [Infra volumes](#infra-volumes) | Probably not |
| Grafana UI-made dashboards, Alertmanager silences | Velero `weekly-full` only | 03:00 Sundays | 90 days | see [Infra volumes](#infra-volumes) | Probably not |

A project does not opt in to any of this. A new namespace is picked up by
`daily-projects` automatically, and a new database on the shared server by the
server's own backup.

## Where backups are stored

One storage account, `stwsv2backup`, in the durable resource group
(`webservices-infra`) — **not** the cluster's resource group, so deleting the
cluster does not delete it. Defined in
[`infra/backup-storage.bicep`](../infra/backup-storage.bicep).

| Protection | Setting |
|---|---|
| Redundancy | `Standard_RAGZRS`: zone-redundant and geo-replicated, readable from the secondary region |
| Deleted blob / container | Soft-delete, 30 days |
| Deleted account | `CanNotDelete` lock `no-delete`. Remove it deliberately first ([maintenance.md](maintenance.md#backup-storage-is-reachable-from-any-network)) |
| Public access | Off. Every container is `publicAccess: None` |
| Network | **Open to any network, by design.** Accepted risk, with the reasoning, in [maintenance.md](maintenance.md#backup-storage-is-reachable-from-any-network) |

| Container | Written by | Authenticates with |
|---|---|---|
| `velero` | Velero (objects, Kopia file copies, backup metadata) | Workload Identity, no key |
| `cnpg-shared` | Barman Cloud plugin on the shared Postgres | Storage-account key, `backup-storage-account-key` in Key Vault, delivered by ESO |
| `cnpg-<project>` | A project's own Postgres, if it has one (none today) | Same key; created by [`scripts/onboard-cnpg-backup.sh`](../scripts/onboard-cnpg-backup.sh) |

## What is backed up, and how

### Kubernetes objects and volumes (Velero)

Two schedules in
[`k8s/infra-manifest/velero/schedules/schedules.yaml`](../k8s/infra-manifest/velero/schedules/schedules.yaml):

| Schedule | Scope | When | TTL |
|---|---|---|---|
| `daily-projects` | every namespace **except** the infra ones listed in `excludedNamespaces` (and `postgres`) | 02:00 | 14 days |
| `weekly-full` | every namespace | 03:00 Sundays | 90 days |

Volumes are handled by type:

- **`disk-*` PVCs** get a CSI snapshot, which needs the labelled
  `VolumeSnapshotClass` in
  [`cluster-infra/snapshotclass/disk-snapshot.yaml`](../k8s/infra-manifest/cluster-infra/snapshotclass/disk-snapshot.yaml).
  Without it a backup still reports success but holds no volume contents.
- **`files-shared` PVCs** (Azure Files) have no usable snapshot, so the
  node-agent copies their files with Kopia
  ([`volume-policy.yaml`](../k8s/infra-manifest/velero/schedules/volume-policy.yaml),
  [decisions.md](decisions.md) entry 30). **Only while a pod mounts the PVC.** An
  unmounted PVC is skipped without an error. The copy is not point-in-time.

**`daily-projects` is a denylist.** A new infra namespace must be added to
`excludedNamespaces` by hand, or it is quietly swept into the daily backup.
Nothing enforces or alerts on this ([maintenance.md](maintenance.md#backup-strategy-velero)).

**Secrets are in these backups.** Velero stores every `Secret` object in the
`velero` container, and the Kopia repository key is Velero's static default
(decisions.md entry 30). Access to that container is access to the secrets.

### Databases on the shared PostgreSQL (CloudNativePG)

Defined in
[`k8s/infra-manifest/postgres/cluster.yaml`](../k8s/infra-manifest/postgres/cluster.yaml).
The `postgres` namespace is excluded from `daily-projects` because a database
must not be backed up by copying a live volume. Instead:

- a **base backup** every day at 02:30 (`ScheduledBackup shared-daily`), and
- **continuous WAL archiving**,

both to `cnpg-shared`. Together they allow **point-in-time recovery** to any
moment in the last 90 days, which is stronger than "last night". Retention is
90 days because a dropped table is often noticed weeks late
([postgres.md](postgres.md#backups-and-restoring-from-them)).

`weekly-full` also copies the `postgres` namespace, so the database volume has a
second, secondary path. Treat the CNPG backup as the real one.

### Everything that is reproducible

The cluster is defined in Git. ArgoCD, every common service, every AppProject and
every project namespace come back from `main` with no backup at all, which is why
infra namespaces are only in the weekly backup. What Git does **not** hold is
state: volume contents and rows.

Secrets split two ways ([onboarding.md](onboarding.md), decisions.md entry 21):

- **Infra secrets** live in Key Vault (RBAC, soft-delete, purge protection,
  `CanNotDelete` lock) and ESO recreates them on every rebuild.
- **`SealedSecret`s** live in Git. They stay decryptable only because the
  sealing key is held in Key Vault and re-seeded on rebuild. **Lose that key and
  every committed `SealedSecret` is lost.** The vault is the real backup of it.
  See the sealing-key check in [install.md](install.md) §11.

### Infra volumes

"Infra is reproducible from Git" is true of manifests, not of these volumes. They
are covered by `weekly-full` only:

| PVC | Size | If lost |
|---|---|---|
| `telemetry-store/telemetry-store` | 64Gi | Long-term metrics and logs. Up to a week lost. Accepted |
| `monitoring/prometheus` | 32Gi | Recent metrics; older ones are in the store above |
| `monitoring/loki` | 16Gi | Recent logs; chunks ship to the store above |
| `monitoring/grafana` | 8Gi | Dashboards created in the UI. Dashboards in Git are re-provisioned |
| `monitoring/alertmanager` | 4Gi | Silences only |

Build dashboards in Git (`k8s/infra-manifest/monitoring/dashboards/`) and treat
UI-made ones as scratch. Reasoning: [maintenance.md](maintenance.md#infra-volumes-what-is-actually-protected).

## What is not covered

- **Anything older than the retention window.** 14 days for project namespaces,
  90 days for infra and for Postgres.
- **Unmounted `files-shared` volumes** at backup time, and files being written
  during one.
- **Disk-snapshot data after losing the cluster** — see below.
- **Anything in a project's namespace that the project keeps outside the
  cluster** (external SaaS, a database it runs elsewhere).
- **The Git repo itself.** GitHub is the copy. Everyone with a clone has one too.
- **Restores are manual.** Nothing tests them on a schedule, and a green backup says
  nothing about whether it can be restored.

## What survives losing the cluster

Deleting the cluster deletes its resource group and the node resource group
(`MC_*`). Everything in `webservices-infra` stays.

**Survives:** the blob containers (Velero objects, Kopia file copies, Postgres
base backups and WAL), Key Vault and its secrets (including the sealing key), the
managed identities, the audit workspace, and all of Git.

**Probably does not:** Azure disk snapshots made by Velero's CSI path. The Azure disk
driver puts them in the node resource group, because our
[`VolumeSnapshotClass`](../k8s/infra-manifest/cluster-infra/snapshotclass/disk-snapshot.yaml)
names no other. They are there (checked 2026-12-29), and that group is deleted with
the cluster. Backup *metadata* would survive in blob and still list the backups, but
the disk data they refer to would be gone. Losing the cluster has **not been
tested.** The same reasoning is why Azure Files snapshots were rejected in
decisions.md entry 30, and why Postgres and `files-shared` use blob-resident
copies.

Practical reading: after losing the cluster, expect **project files and every
database on the shared PostgreSQL to come back**, and expect **`disk-*` volume
contents not to.** That is mostly infra telemetry, but one project has real data
there: the MariaDB in `group-trollbackens-scoutkar`.

**A project that runs its own database on a `disk-*` volume should also dump it**
every night to a `files-shared` volume that a running pod mounts at 02:00. The dump
is then copied to blob. **Give the dump its own volume, never one that a web server
publishes**, such as an uploads folder: anyone could download the whole database. A
CronJob's own pod has finished by 02:00, so mount the volume in the database pod too.

The alternative for all disks at once is a `resourceGroup`
in the `VolumeSnapshotClass`, so that snapshots land outside the node resource group.
Test that before relying on it.

## Verify the backups are running

Backups fail quietly: a stalled schedule looks the same as a working one until the
day you need it. Alerts exist (`VeleroBackupFailing`, `VeleroBackupValidationFailing`,
`VeleroNoRecentBackup`, `VeleroBackupMetricsAbsent`, `PostgresWALArchivingFailing`,
`PostgresNoRecentBaseBackup`, in decisions.md entry 11) but check by hand after any change.

```bash
# Velero. Use the qualified CRD names: CloudNativePG also defines "backups".
kubectl -n velero get backupstoragelocation default          # Available
velero schedule get                                          # LAST BACKUP recent
kubectl -n velero get backups.velero.io \
  -l velero.io/schedule-name=daily-projects \
  -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERRORS:.status.errors,EXPIRES:.status.expiration
velero backup describe <backup-name> --details     # volumes: "CSI Snapshots" / "Pod Volume Backups"

# Postgres
kubectl get objectstores.barmancloud.cnpg.io -n postgres shared-store \
  -o jsonpath='{.status.serverRecoveryWindow}{"\n"}'          # lastSuccessfulBackupTime: within the last day
kubectl get backups.postgresql.cnpg.io -n postgres
kubectl get cluster -n postgres shared \
  -o jsonpath='{range .status.conditions[*]}{.type}={.status}{"\n"}{end}'
                                    # ContinuousArchiving=True and LastBackupSucceeded=True
```

Notes that have misled people before:

- The Backup CRD has no status columns. A plain `get` lists a `FailedValidation`
  backup exactly like a good one, hence the `custom-columns`.
- `kubectl get volumesnapshot` is empty after a good backup. Velero deletes the
  temporary object and keeps the Azure snapshot. Look in `velero backup describe
  --details` instead.
- `weekly-full` may report `PartiallyFailed` on a few un-snapshottable cluster
  resources. On `daily-projects` that is not expected; investigate.
- The Postgres `Cluster` has a `lastSuccessfulBackup` status field, and it is **always
  empty here**, because the Barman Cloud plugin reports on the `ObjectStore` instead.
- `BackupStorageLocation: Available` and a serving database both say nothing about
  whether data is arriving.

## Restoring

Pick the situation. Read the whole subsection before running anything, and prefer
restoring **beside** the live data (a second namespace, a second cluster) over
restoring **over** it.

Needs: `KUBECONFIG` for the cluster, and the `velero` CLI from the Velero
releases. Velero restores are objects in the `velero` namespace and Postgres
recovery happens in the `postgres` namespace, so **both are infra's job**
(cluster-admin). A project that needs data back asks infra.

| Situation | Go to |
|---|---|
| A project deleted or corrupted its namespace, objects or files | [A. Namespace or volume](#a-a-namespace-or-a-volume-velero) |
| A table, row or database on the shared Postgres is wrong or gone | [B. Database, point in time](#b-a-database-point-in-time-recovery) |
| The cluster is gone | [C. Rebuild after losing the cluster](#c-rebuild-after-losing-the-cluster) |

### A. A namespace or a volume (Velero)

Tested for both kinds of volume, the disk kind on an earlier cluster only (see the
table at the top).

1. **Find the backup.**
   ```bash
   velero backup get
   velero backup describe <backup-name> --details
   ```
   Pick the newest one from before the damage. `daily-projects-*` goes back 14
   days; for older, `weekly-full-*` goes back 90.

2. **Restore beside the live namespace first**, to look at the data without
   touching production:
   ```bash
   velero restore create --from-backup <backup-name> \
     --include-namespaces <project>-prod \
     --namespace-mappings <project>-prod:<project>-restore
   ```
   Copy back what you need (`kubectl cp`, or point a pod at the restored PVC),
   then delete the `-restore` namespace. Remember it also restores the
   namespace's `Secret`s and workloads; keep it short-lived.

3. **Or restore in place.** Velero never overwrites an existing resource, so
   delete the damaged objects (typically the PVC and the pods using it) first,
   then:
   ```bash
   velero restore create --from-backup <backup-name> \
     --include-namespaces <project>-prod
   ```
   ArgoCD may recreate a deleted object before Velero does. Pause that app's
   automated sync if the two race, or restore into the mapped namespace and swap.

4. **Do not filter with `--include-resources` unless you name the snapshot
   kinds.** A filter that omits them gives a restore that reports `Completed`
   while the PVC stays `Pending` forever. The tell is `CSI Snapshot Restores:
   <none included>` in `velero restore describe`. Either omit the filter or use
   ```bash
   --include-resources persistentvolumeclaims,persistentvolumes,volumesnapshots,volumesnapshotcontents
   ```

5. **A `files-shared` volume fills after its pod starts.** Velero recreates the
   PVC empty and adds a `restore-wait` init container, which holds the app until
   the node-agent has copied the files back. A pod stuck in `Init` is waiting for
   that, not broken. Progress is under `Pod Volume Restores` in
   `velero restore describe <name> --details`.

6. **Check the result.**
   ```bash
   velero restore describe <restore-name>
   velero restore logs <restore-name>
   kubectl get pvc,pods -n <namespace>
   ```
   Then assert on the data itself (open a file, compare a checksum), not on
   `Completed`.

If the namespace was deleted **in Git** as well, restore it first and put the
directory back in `k8s/projects/` after, otherwise ArgoCD and the restore
disagree about who owns it.

### B. A database, point in time recovery

This recovers the **whole shared server** to a moment in time, into a **new**
`Cluster`. You then take what you need out of it. Never recover over the live
server: a failed in-place recovery loses the live database too.

The full drill, including writing and finding a known row, is in
[postgres.md](postgres.md#restore-drill--do-this-once-on-a-test-cluster). When it was
run on 2026-12-29 the recovered server was up in about four minutes. In short, for a
real incident:

1. **Pick the target time** just before the damage, in UTC. Anything inside the
   90-day window works; omit `recoveryTarget` to recover to the latest WAL.

2. **Recover into `shared-restore`.** Use the `Cluster` spec from the drill, with
   the same `imageName` as
   [`postgres/cluster.yaml`](../k8s/infra-manifest/postgres/cluster.yaml) and
   `externalClusters[].plugin.parameters.serverName` set to the name the backup
   was **written under** (the live `serverName` in `cluster.yaml`, or an earlier
   one if the server has been rebuilt since). Do not give `shared-restore` the
   archiver plugin, or it starts writing WAL into the live server's path.
   ```bash
   kubectl get cluster -n postgres shared-restore -w     # wait for "healthy"
   ```

3. **Move the data back with a dump**, which touches only what you name:
   ```bash
   kubectl exec -n postgres <restore-pod> -c postgres -- \
     pg_dump -Fc -d <database> -t <table> > recovered.dump
   ```
   Load it into the live database (`pg_restore`, ideally into a scratch table
   first so the two can be compared). A project cannot do this itself. It needs
   exec in the `postgres` namespace.

4. **Delete the recovery cluster** (`kubectl delete cluster -n postgres
   shared-restore`) once the data is verified.

Replacing the live server with a recovered one is possible but is a planned
operation, not an incident step: the recovered cluster must archive under a
**new** `serverName`, the `Cluster` in Git changes, and every client reconnects.
Do it with another maintainer and read [postgres.md](postgres.md) first.

Per-project instances (`cnpg-<project>`) follow the same steps in the project's
own namespace.

### C. Rebuild after losing the cluster

Follow [install.md](install.md). The durable pieces (Key Vault, storage account,
identities) are reused, so the rebuild is mostly the cluster-derived wiring plus
ArgoCD. What it means for data:

1. **Git and secrets come back by themselves.** ArgoCD reapplies `main`, ESO
   rematerialises infra secrets, and the sealing key is re-seeded from Key Vault.
   Verify that the controller is *sealing* with the Key Vault key
   ([install.md](install.md) §11); otherwise every committed `SealedSecret` is
   unreadable.

2. **Bring Velero back and let it see the old backups.** After the new cluster's
   federated credential is created and `BackupStorageLocation` is `Available`,
   Velero reads the backup list from blob on its own:
   ```bash
   velero backup get          # the old backups should appear within a few minutes
   ```
   If they do not, the BSL is not `Available`; check the Velero identity has both
   `Storage Blob Data Contributor` and `Reader`.

3. **Restore projects** with procedure A, from the newest `daily-projects-*`
   backup, **before** the project's ArgoCD apps start writing into empty volumes.
   `files-shared` content comes back from blob. A `disk-*` volume may not (see
   [above](#what-survives-losing-the-cluster)); if Velero reports the snapshot
   missing, that data must come from elsewhere.

4. **Restore the databases with a recovery bootstrap.** The new shared `Cluster`
   must use a **new** `serverName` for its own archive, and be created with
   `bootstrap.recovery` pointing at the *old* `serverName` as an
   `externalClusters` source (the spec in the drill, but it becomes the real
   `shared` cluster). This differs from a fresh install: **do not empty
   `cnpg-shared`.** Those blobs are what you are recovering from.

5. **Assert, don't eyeball:** a known row in a project database, a known file on
   a restored PVC, `ContinuousArchiving` `True` on the new server, a recovery window
   on the `ObjectStore` the next morning, and the next 02:00 Velero
   backup `Completed`.

Infra volumes (telemetry, Grafana) are not worth restoring after a total loss:
they refill, and the dashboards are in Git.

## When a backup is the wrong answer

- To **undo a bad deploy**, revert the commit. Git is the history of everything
  declarative, and ArgoCD applies the revert.
- To **recover a deleted secret** in Key Vault, recover it within the 90-day
  soft-delete window (`az keyvault secret recover`), not from Velero.
- To **keep a table for years**, export it. 90 days is the ceiling for
  everything here.

## Where the configuration lives

| Concern | File |
|---|---|
| Schedules and TTLs | [`k8s/infra-manifest/velero/schedules/schedules.yaml`](../k8s/infra-manifest/velero/schedules/schedules.yaml) |
| Which volumes are file-copied | [`k8s/infra-manifest/velero/schedules/volume-policy.yaml`](../k8s/infra-manifest/velero/schedules/volume-policy.yaml) |
| Velero install, node-agent, identity | [`k8s/infra-manifest/velero/values.yaml`](../k8s/infra-manifest/velero/values.yaml), [`k8s/argocd/infra-apps/velero.yaml`](../k8s/argocd/infra-apps/velero.yaml) |
| Disk snapshot class | [`k8s/infra-manifest/cluster-infra/snapshotclass/disk-snapshot.yaml`](../k8s/infra-manifest/cluster-infra/snapshotclass/disk-snapshot.yaml) |
| Shared Postgres backup | [`k8s/infra-manifest/postgres/cluster.yaml`](../k8s/infra-manifest/postgres/cluster.yaml) |
| Barman plugin | [`k8s/infra-manifest/barman-cloud-plugin/`](../k8s/infra-manifest/barman-cloud-plugin/README.md) |
| Storage account | [`infra/backup-storage.bicep`](../infra/backup-storage.bicep) |
| Per-project Postgres container | [`scripts/onboard-cnpg-backup.sh`](../scripts/onboard-cnpg-backup.sh) |
| Alert rules | `k8s/infra-manifest/monitoring/governance/platform-health.yaml` |
