# PostgreSQL on this cluster

**One shared server absorbs many small project databases.** A project gets a
database and a role on it, not its own Postgres instance.

## Why shared

This cluster's expected shape is many small projects — several used by a handful
of people, some for a single season. A dedicated Postgres per project reserves
far more than such a workload uses: on a single node, ten projects with dev+prod
instances would request ~3 CPU before any application runs. One shared server
carries the same databases at a fraction of that.

The trade is isolation. A shared server means shared memory settings, one major
version, and one restore affecting every database on it. That is acceptable for
small projects and **not** acceptable for a heavy one — hence the escape hatch
below.

The alternative we did **not** choose is a managed Azure PostgreSQL with
hand-built DSNs (the J26 model). It works, but every database needs an infra
admin to be available, and this infra team is a small group of volunteers. Here,
adding a database is a commit.

## Layout

```
postgres/                              ← infra-owned namespace
  Cluster shared                       one server, one backup policy
  ObjectStore shared-store             → cnpg-shared container
  Database     <project>-dev/-prod     one per project ENVIRONMENT
  DatabaseRole <project>-dev/-prod     separate role per environment
  Secret postgres-<project>-<env>-role role password, from Key Vault via ESO

<project>-dev/  <project>-prod/        ← project's own namespaces
  Secret <project>-db                  host/port/dbname/username/password/uri
```

**dev + prod is the default**, matching the namespace layout in
[onboarding.md](onboarding.md) §A2. Both templates carry both environments, so a
single `PROJECT` substitution produces every name consistently. Names carry the
environment suffix because all databases share one server and must be unique
across it — and each environment gets its **own role**, so a leaked dev
credential cannot reach prod data.

**One environment only:** delete the prod block from both templates and drop the
`-dev` suffix in what remains (one Key Vault password instead of two).
**Adding staging:** copy a block in each template, change the suffix, and add its
Key Vault password.

Projects connect to `shared-rw.postgres.svc.cluster.local:5432`.

**Why `Database`/`DatabaseRole` are not in the project's namespace:** CNPG
resolves `spec.cluster` by **name only** — there is no namespace field — so both
must sit beside the `Cluster` they belong to. Keeping them infra-owned is also
the safer boundary: a project cannot create objects next to another project's
database.

## Adding a database

1. Generate both manifests. One password per environment is created, sealed, and
   written into the infra file and the project file together:

   ```bash
   scripts/new-project-db.sh <project> dev prod      # list the real environments
   scripts/new-project-db.sh --single <project>      # one namespace, no -env suffix
   ```

   The password is a **SealedSecret**, not a Key Vault key, so this needs a GitHub
   account and cluster access and no Azure account. See
   [onboarding.md](onboarding.md) for the full flow.
2. Commit both files. The `postgres-databases` app applies the infra half; the
   project's own app applies the connection Secret.
3. Rotating: re-run with `--force`. That changes the live role password, so do it
   deliberately.
4. Verify:
   ```bash
   kubectl get database,databaserole -n postgres
   kubectl get sealedsecret -n <project>-prod        # or -n <project> with --single
   ```

`prune` is **disabled** on the `postgres-databases` app and
`databaseReclaimPolicy: retain` is set, so deleting the file does not drop the
data. Retiring a database is deliberate: set `ensure: absent` after taking a
final backup.

## What isolation you actually get

Each database is owned by its own role, and roles cannot read each other's
tables — verified on the test cluster: a role from one environment gets
`permission denied for table` against another's data, and `permission denied for
schema public` if it tries to create anything.

**Any role can still open a connection to any database on the server.** Postgres
grants `CONNECT` to `PUBLIC` by default, so `psql -d someone-elses-db -c 'select 1'`
succeeds. That is a login boundary, not a data boundary — nothing is readable
through it — but it means "can connect" is not a useful isolation test. Test with
real tables.

If a project needs a database no other role may even connect to, revoke it
explicitly:

```sql
REVOKE CONNECT ON DATABASE "<db>" FROM PUBLIC;
GRANT  CONNECT ON DATABASE "<db>" TO "<role>";
```

Projects that need a stronger guarantee than this should get their own instance.

## When a project should get its own instance

Give a project its own CNPG `Cluster`, in its own namespace, when it needs:

- sustained load that would disturb other databases,
- a different major version or an extension the shared server does not carry,
- an independent restore/PITR timeline, or
- data that must not share a server for policy reasons.

The `project-infra` AppProject permits `postgresql.cnpg.io` and `PodMonitor` in a
project namespace exactly for this. Size it, give it its own `ObjectStore`
pointing at a per-project container, and add a `PodMonitor` labelled
`release: kps` so it is monitored like the shared one.

## Capacity

The shared server requests 200m CPU / 1Gi and is sized for the sum of many small
databases, not one workload. Watch it as projects land — `max_connections` is
200, and the CloudNativePG Grafana dashboard shows connections, transactions,
replication lag and cache hit ratio. Raising the request, the storage tier, or
adding a node is a values change; splitting a heavy tenant out to its own
instance is usually the better answer.

## Backups, and restoring from them

The whole-cluster view — Velero, what survives a teardown, and restoring a
namespace or rebuilding — is in [backup.md](backup.md). This section is the
Postgres half.

Every database on the shared server is covered by one backup path: a **daily base
backup** at 02:30 plus **continuous WAL archiving**, written by the Barman Cloud
plugin to the `cnpg-shared` container of the durable backup storage account. That
combination is what makes **point-in-time recovery** possible — recovery to any
moment inside the retention window, not just to the nightly snapshot.

Retention is **90 days** (`ObjectStore.spec.retentionPolicy`). It is sized to how
late a problem is typically noticed rather than to an RPO — a dropped table is
often found weeks later, and a 30-day window can expire first. It matches the
`weekly-full` Velero TTL for the same reason.

Unlike PersistentVolume backups, these are **real objects in blob storage**, so
they survive losing the cluster entirely.

> **`serverName` must change on a rebuild.** Barman stores under
> `<destinationPath>/<serverName>/`, and the backup account deliberately outlives
> the cluster. Rebuilding with the same `serverName` points a **new** database at
> the **old** database's backup path — different system identifier, same
> location. Bump `serverName` (e.g. `shared-1` → `shared-2`) whenever you rebuild
> against a storage account that already holds backups.
>
> It lives in the **`Cluster`'s plugin parameters** in
> `k8s/infra-manifest/postgres/cluster.yaml`, next to `barmanObjectName` — **not**
> on the `ObjectStore`. Barman plugin v0.13.0 forbids it there with a CEL rule on
> the CRD, and an `ObjectStore` carrying it is rejected outright: it is never
> created, so the `Cluster` never bootstraps and no Postgres pod appears at all.

### Verify the backups exist

```bash
kubectl get backups.postgresql.cnpg.io -n postgres   # CNPG's own; plain `backup` may resolve to Velero's
kubectl get objectstores.barmancloud.cnpg.io -n postgres shared-store \
  -o jsonpath='{.status.serverRecoveryWindow}{"\n"}'
```

`lastSuccessfulBackupTime` in that output is the field that matters: it should be
from last night. Do not use `lastSuccessfulBackup` on the `Cluster`. The Barman Cloud
plugin does not fill it in, so it is empty even when backups work.

### Restore drill — do this once, on a test cluster

A backup that has never been restored is a hypothesis. This costs a few minutes and is
the only thing that proves the path.

**Last run: 2026-12-29, on the live cluster, passed.** A row written before the target
time came back, a row written six seconds after it did not, and every database had the
same number of tables and rows as the live server. The recovered server was ready in
about four minutes. It ran on the spot node, to leave the live server's memory alone:
put the affinity and toleration from
[onboarding.md](onboarding.md#running-dev-or-staging-on-the-spot-node) under the
`Cluster`'s `spec.affinity`.

> Pod names below say `shared-1`. The instance number goes up whenever the
> server is re-created (it is `shared-<n>` today, not necessarily 1). Find the
> primary with
> `kubectl get pod -n postgres -l cnpg.io/cluster=shared,cnpg.io/instanceRole=primary`
> and substitute it; likewise `shared-restore-1` is the first instance of the
> recovery cluster.

1. **Write a known row** into a project database:
   ```bash
   kubectl exec -n postgres shared-1 -c postgres -- \
     psql -d <database> -c \
     "create table restore_drill(id int, note text);
      insert into restore_drill values (1, 'written before the drill');"
   ```

2. **Note the recovery target**, a few seconds after step 1. The time has no fractions,
   so noting it at once can put the target *before* the row:
   ```bash
   sleep 3; date -u +%Y-%m-%dT%H:%M:%SZ; sleep 3      # remember this
   ```
   Recovery starts from the last backup **before** the target, normally last night's,
   and replays WAL from there. Only a new server with no backup yet needs one taken
   first, before step 1:
   ```bash
   kubectl apply -f - <<'EOF'
   apiVersion: postgresql.cnpg.io/v1
   kind: Backup
   metadata:
     name: restore-drill
     namespace: postgres
   spec:
     cluster:
       name: shared
     method: plugin
     pluginConfiguration:
       name: barman-cloud.cloudnative-pg.io
   EOF
   kubectl wait --for=jsonpath='{.status.phase}'=completed \
     backups.postgresql.cnpg.io/restore-drill -n postgres --timeout=10m
   ```

3. **Destroy something recoverable** — drop the table, so success is unambiguous:
   ```bash
   kubectl exec -n postgres shared-1 -c postgres -- \
     psql -d <database> -c "drop table restore_drill;" -c "select pg_switch_wal();"
   ```
   `pg_switch_wal` archives the WAL now instead of within five minutes. Recovery to a
   time fails if the archive does not reach past it.

4. **Recover into a SECOND cluster.** Never recover in place during a drill: a
   failed in-place recovery costs you the live database as well. CNPG restores by
   creating a new `Cluster` that bootstraps from the object store:
   ```yaml
   apiVersion: postgresql.cnpg.io/v1
   kind: Cluster
   metadata:
     name: shared-restore
     namespace: postgres
   spec:
     instances: 1
     # Copy it from k8s/infra-manifest/postgres/cluster.yaml; a tag written here would go stale.
     imageName: <the imageName from cluster.yaml>
     storage:
       size: 32Gi
       storageClass: disk-premium
     bootstrap:
       recovery:
         source: shared-origin
         # Omit recoveryTarget to recover to the latest available WAL.
         recoveryTarget:
           targetTime: "<the timestamp from step 2>"
     externalClusters:
       - name: shared-origin
         plugin:
           name: barman-cloud.cloudnative-pg.io
           parameters:
             barmanObjectName: shared-store
             serverName: shared-1
   ```
   The `serverName` here must match the one the backup was written under — that
   is the whole reason it is set explicitly.

5. **Prove it came back:**
   ```bash
   kubectl exec -n postgres shared-restore-1 -c postgres -- \
     psql -d <database> -c "select * from restore_drill;"
   ```
   The row from step 1 must be there. If it is, the backup path works — base
   backup, WAL archiving, credentials, and the object store all.

6. **Clean up** so the drill leaves nothing behind:
   ```bash
   kubectl delete cluster -n postgres shared-restore
   kubectl delete backups.postgresql.cnpg.io -n postgres restore-drill --ignore-not-found
   ```

**What a failure here would mean.** The most likely causes, in order: the
storage-account key in `backup-storage-key` is wrong or rotated; `serverName`
does not match what the backup was written under; or the `cnpg-shared` container
does not exist (it is created by `infra/backup-storage.bicep`, not by CNPG).
`kubectl logs -n postgres shared-1 -c plugin-barman-cloud` shows which.

### What is not covered

- **A dropped table found after 90 days.** Outside the window there is nothing to
  recover from.
- **Backup failure is only partly alerted.** `PostgresWALArchivingFailing` fires
  when WAL archiving breaks — the continuous half. A failing *base* backup has no
  alert of its own; `lastSuccessfulBackupTime` on the `ObjectStore` going stale is the
  signal, and nothing watches it yet.
- **No alert reaches anyone until Alertmanager has its Slack webhook**
  (`install.md` §5c). Until that secret exists, every alert above fires into a
  pod that cannot start.
