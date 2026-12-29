# Installing the Webservices v2 cluster

This is the full runbook: from an empty subscription to a running, GitOps-managed
cluster. It is **one continuous shell session** — work top to bottom in a single
terminal. The variables you set in §0 stay live through every later command, so
they are never repeated; a command near the end still uses a variable set at the
start.

The order follows the **dependencies**, not the topic:

1. **Prerequisites** that need nothing from the cluster (quota, GitHub OAuth app,
   Key Vault, identities, secrets, backup storage) — done first, before you spend
   anything on a cluster.
2. **Provision** the cluster.
3. **Cluster-derived wiring** — the few things that need values only a running
   cluster produces (its OIDC issuer, its node resource group).
4. **Bootstrap ArgoCD**, which brings up every common service from Git.

Prerequisite tooling: `az` logged in and pointed at the right subscription
(`az account set --subscription <id>`); `bicep` CLI **0.44.1+** (older versions
can't type-check the `2026-03-01` AKS API — `az bicep upgrade`); `kubectl`; `git`.
The common services are installed **entirely by ArgoCD** — there is no manual
`helm install`.

---

## 0. Environment variables (set these once)

Set these at the top of your shell session. Defaults are the real Scouterna
production values; override any of them for a test deploy (e.g. a throwaway
`CLUSTER`/`CLUSTER_RG`). Everything below refers to these — they are never
re-declared.

```bash
# --- Cluster ---
CLUSTER=webservices-v2            # AKS cluster name (also the dnsPrefix)
CLUSTER_RG=webservices-v2         # resource group that will hold the cluster
LOCATION=swedencentral            # Azure region for everything here

# --- Durable infrastructure (survives cluster teardown/rebuild) ---
INFRA_RG=webservices-infra        # durable RG: Key Vault, identities, backup storage, audit workspace + alerts
KEY_VAULT_NAME=kv-scouterna-webservices       # Key Vault name (globally unique, 3-24 chars)
BACKUP_STORAGE_ACCOUNT=stwsv2backup              # backup storage account (globally unique, 3-24 lowercase alnum)
LOG_WORKSPACE=log-webservices     # audit workspace (must match auditWorkspaceName in the bicepparam)
# Receives the audit-pipeline alerts. A shared, monitored mailbox rather than a
# person, whose address stops being read when they move on. Override it in the
# shell for an install where that mailbox is not ready yet.
ALERT_EMAIL=info@scouterna.se
# Both must match the channels in kube-prometheus-stack-values.yaml.
SLACK_ALERT_CHANNEL='#webservice-monitor-alerts'            # platform alerts: infra acts on these
SLACK_PROJECT_ALERT_CHANNEL='#webservices-project-alerts'   # project alerts, by default
# Alertmanager posts through one Incoming Webhook per channel: the webhook decides
# the channel, not the config. Create a Slack app with one scoped to each, then paste
# the URLs here in your shell. They are bearer credentials: anyone holding one can
# post to the channel, so the real values never get committed.
SLACK_WEBHOOK_URL=<incoming-webhook-url-from-slack>
SLACK_PROJECT_WEBHOOK_URL=<incoming-webhook-url-from-slack>

# --- Identities (in $INFRA_RG; persist across rebuilds) ---
ESO_IDENTITY=id-eso-webservices       # managed identity ESO authenticates as
VELERO_IDENTITY=id-velero-webservices # managed identity Velero authenticates as
FEDCRED_ESO=eso-$CLUSTER              # ESO federated-credential name (one per cluster)
FEDCRED_VELERO=velero-$CLUSTER        # Velero federated-credential name (one per cluster)

# --- DNS / access ---
# ZONE is the DNS suffix this install reserves: all of it is infra's EXCEPT
# $APP_DOMAIN, which is project territory, and admission enforces that split in
# project namespaces — docs/decisions.md entry 22. It is a name, not an Azure
# resource; the zone that holds the records is $DNS_ZONE below.
# ZONE, HOST and APP_DOMAIN reach the manifests as placeholders, filled in §9a.
# Setting them here is enough — nothing downstream needs editing by hand.
ZONE=ws.scouterna.net             # test: test.ws.scouterna.net
HOST=infra.$ZONE                  # infra apps: grafana.$HOST, headlamp.$HOST, dex.$HOST
APP_DOMAIN=app.$ZONE              # projects publish here, and nowhere else in $ZONE
# The delegated Azure DNS zone, in $INFRA_RG — the resource the §11 records are
# written into, and the SAME zone for every install. A test install reserves
# test.ws.scouterna.net but its records still live here, as `*.infra.test`:
# there is no test.ws.scouterna.net zone in Azure. Not a placeholder; §11 only.
DNS_ZONE=ws.scouterna.net

# --- Subscription (set EXPLICITLY — see the warning below) ---
SUBSCRIPTION_ID=<the-target-subscription-id>
az account set --subscription "$SUBSCRIPTION_ID"
```

> ⚠️ **Pin the subscription before anything else.** `az` remembers a default
> subscription across sessions, and it may not be the one you think — a login for
> unrelated work silently changes it. Every command below acts on whatever
> subscription is active, including the destructive ones (`az group delete` in a
> teardown). Deploying — or deleting — in the wrong subscription is the single
> most damaging mistake available here, so set it explicitly rather than deriving
> it from the current login, then **verify** you are where you intend to be:
>
> ```bash
> az account show --query "{name:name, id:id}" -o table   # is this the right one?
> az group list --query "[].name" -o tsv | head           # do these look familiar?
> ```
>
> Re-run the `az account set` line whenever you open a new terminal for this
> runbook.

> A few values are read from the *running cluster* later (its OIDC issuer, its
> node resource group) and are set into variables at that point (§7, §8).

---

# Part 1 — Prerequisites (no cluster needed)

Everything in Part 1 can be done before the cluster exists. On a **rebuild**, the
durable pieces ($INFRA_RG, $KEY_VAULT_NAME, the identities, $BACKUP_STORAGE_ACCOUNT, $LOG_WORKSPACE, the secrets) usually
already exist and these steps are idempotent no-ops — safe to re-run.

## 1. vCPU quota (do this FIRST — it blocks the deploy)

A fresh subscription in `$LOCATION` typically has **0** quota for the VM family we
use and a low total-regional cap. Check and raise before deploying.

```bash
SCOPE="subscriptions/$SUBSCRIPTION_ID/providers/Microsoft.Compute/locations/$LOCATION"
az quota show --resource-name standardDSv6Family --scope "$SCOPE" --query '{name:name.value, limit:properties.limit.value}' -o table
az quota show --resource-name cores             --scope "$SCOPE" --query '{name:name.value, limit:properties.limit.value}' -o table
```

The bare `-o table` prints only the `Name` column — the limit lives in a nested
field it drops; the `--query` above pulls out the number. One `Standard_D4s_v6`
node needs **4 vCPU**; if both limits are already ≥ 4 (with regional headroom) you
can skip ahead. A limit of **0** (common on a fresh subscription) blocks the
deploy — raise it (values are examples; leave headroom for a 2nd node + surge):

```bash
az quota update --resource-name standardDSv6Family --scope "$SCOPE" --limit-object value=16 --resource-type dedicated
az quota update --resource-name cores              --scope "$SCOPE" --limit-object value=32 --resource-type dedicated
```

**Gotchas:**
- The cluster uses **`Standard_D4s_v6`** (Intel, `standardDSv6Family`) — chosen
  over the equally-sized AMD `Standard_D4as_v5` because v6 allows **12 attachable
  data disks instead of 8**, and disk count (not CPU or memory) is what this
  cluster runs out of first. See [postgres.md](postgres.md) and the disk note below.
- The older Intel `standardDSv5Family` is **not grantable** on this subscription
  (`QuotaNotAvailableForResource` from the direct quota API). That restriction is
  specific to the v5 family — **`standardDSv6Family` is grantable**, so v6 gets us
  Intel and more disk slots at the same size and price class.
- `az quota update` needs the `quota` CLI extension (`az extension add --name quota`).
- On some subscriptions (notably **Sponsorship**) `az quota update` is rejected —
  raise it from the portal instead: *Subscription → Usage + quotas → find the
  family → Request increase*.
- Ephemeral OS disk is **not supported** on `D4s_v6` (it has no local temp disk) —
  we use a managed OS disk (already set in `infra/aks.bicep`). The `D4ds_v6`
  variant does have local NVMe if that ever becomes desirable; `emptyDir` does
  **not** need it, and falls back to the OS disk's ephemeral storage.

## 2. GitHub OAuth apps (Grafana login + Dex SSO)

The cluster uses GitHub as its identity provider in **two independent places**, so
you need **two separate GitHub OAuth Apps** (they have different callback URLs and
cannot share one registration):

| OAuth App | Used by | Why separate |
|---|---|---|
| **Grafana** | Grafana's own `auth.github` login | Callback `…/login/github` |
| **Dex** | Dex → Headlamp *and* `kubectl` SSO | Callback `…/callback`; Dex fronts all cluster auth |

Both are restricted to the **Scouterna** org. Do this before writing the Key Vault
secrets (§6) so both client secrets are ready.

### 2a. Grafana OAuth app

Daily Grafana login is **GitHub OAuth**, with GitHub teams → Grafana roles (config
in `kube-prometheus-stack-values.yaml`, `grafana.ini` `auth.github`). The admin
password is **break-glass only**.

1. Create a **GitHub OAuth App** (Scouterna org → Settings → Developer settings →
   OAuth Apps): Homepage `https://grafana.$HOST`, callback
   `https://grafana.$HOST/login/github`.
2. Capture its **Client ID** and **Client Secret** — the ID fills a Grafana
   manifest (§9), the secret goes into Key Vault (§6):
   ```bash
   GRAFANA_GITHUB_CLIENT_ID=<client-id-from-the-grafana-oauth-app>
   GRAFANA_GITHUB_CLIENT_SECRET=<client-secret-from-the-grafana-oauth-app>
   ```
3. Later, set `role_attribute_path` in the Grafana values to the real Scouterna
   team slugs.

### 2b. Dex OAuth app (developer SSO for Headlamp + kubectl)

Dex is the cluster's OIDC provider: developers log in to **Headlamp** and get
**`kubectl` credentials** as their GitHub identity, with GitHub teams mapped to
RBAC. Without this, Headlamp and `kubectl` SSO do not work. See
[onboarding.md](onboarding.md) section B.

1. Create a **second GitHub OAuth App**: Homepage `https://dex.$HOST`, callback
   **`https://dex.$HOST/callback`**.
2. Capture its Client ID and Client Secret, plus invent a random shared secret for
   the Dex↔Headlamp static client:
   ```bash
   DEX_GITHUB_CLIENT_ID=<client-id-from-the-dex-oauth-app>
   DEX_GITHUB_CLIENT_SECRET=<client-secret-from-the-dex-oauth-app>
   DEX_HEADLAMP_CLIENT_SECRET=$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)
   ```
   `DEX_GITHUB_CLIENT_ID` fills a Dex manifest (§9); the two secrets go into Key
   Vault (§6). The Headlamp secret is **not** issued by GitHub — it is a value you
   invent, shared between Dex's `headlamp` static client and Headlamp itself.

> Deferring GitHub login? Set the variables to placeholder strings now — the
> cluster comes up fine, and only the GitHub logins stay inactive until you set the
> real values, re-write the Key Vault secrets (§6), re-fill the manifests (§9), and
> re-push. Note that deferring the **Dex** app also defers `kubectl` SSO, so you
> will be relying on the admin kubeconfig until it is configured.

## 3. Durable Key Vault

The Key Vault lives in the **durable** resource group ($INFRA_RG) so it survives
cluster teardown/rebuild.

```bash
az group create -n $INFRA_RG -l $LOCATION
az deployment group create -g $INFRA_RG -f infra/keyvault.bicep -p keyVaultName=$KEY_VAULT_NAME
```

The `-g $INFRA_RG` on the deployment is what places the vault in that resource
group — the Bicep names no RG itself. The vault inherits the RG's location
(`keyvault.bicep` uses `resourceGroup().location`), so the RG's `-l $LOCATION` puts
the vault in the right region too.

> **Gotcha:** Key Vault names are globally unique across ALL Azure tenants, and
> `az keyvault check-name` is optimistic (can report a taken name as available). A
> generic name like `kv-webservices` was already taken → deploy failed with
> `VaultAlreadyExists`. Use a distinctive namespaced name. The vault uses **RBAC
> authorization** + **purge protection** (see the Bicep).

## 4. Managed identities + Key Vault role grant

Two managed identities live in $INFRA_RG and persist across rebuilds: one for ESO
(reads Key Vault), one for Velero (writes backups). Create them, grant ESO read
access to the vault, and grant yourself write access:

```bash
KEY_VAULT_ID=$(az keyvault show -n $KEY_VAULT_NAME --query id -o tsv)

# Let yourself write secrets. Under RBAC authorization even the account that
# created the vault needs an explicit role, and §5 already writes one secret,
# so this cannot wait for §6.
ME=$(az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Key Vault Secrets Officer" --scope "$KEY_VAULT_ID"
sleep 20    # RBAC propagation; a write attempted too early fails Forbidden

# ESO identity — reads secrets from the Key Vault
az identity create -g $INFRA_RG -n $ESO_IDENTITY -l $LOCATION
ESO_PRINCIPAL=$(az identity show -g $INFRA_RG -n $ESO_IDENTITY --query principalId -o tsv)
az role assignment create --assignee-object-id "$ESO_PRINCIPAL" --assignee-principal-type ServicePrincipal \
  --role "Key Vault Secrets User" --scope "$KEY_VAULT_ID"

# Velero identity — created now; its role grants (on the backup storage) are in §5
az identity create -g $INFRA_RG -n $VELERO_IDENTITY -l $LOCATION
```

The federated credentials that bind these identities to the *cluster* come later
(§7) — they need the cluster's OIDC issuer, which doesn't exist yet.

## 5. Backup storage account (Velero + CNPG)

Backups go to a durable, external storage account in $INFRA_RG (see
`infra/backup-storage.bicep`). Storage account names are **globally unique, 3–24
chars, lowercase alphanumeric only** (no hyphens). On a rebuild it usually already
exists — the deployment is idempotent.

```bash
az deployment group create -g $INFRA_RG -f infra/backup-storage.bicep -p storageAccountName=$BACKUP_STORAGE_ACCOUNT

VELERO_PRINCIPAL=$(az identity show -g $INFRA_RG -n $VELERO_IDENTITY --query principalId -o tsv)
STORAGE_ID=$(az storage account show -g $INFRA_RG -n $BACKUP_STORAGE_ACCOUNT --query id -o tsv)
az role assignment create --assignee-object-id "$VELERO_PRINCIPAL" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$STORAGE_ID"   # data plane
az role assignment create --assignee-object-id "$VELERO_PRINCIPAL" --assignee-principal-type ServicePrincipal \
  --role "Reader" --scope "$STORAGE_ID"                          # mgmt plane (REQUIRED)
```

> **Note:** the Velero identity needs **both** `Storage Blob Data Contributor`
> **and** `Reader`. With only the data-plane role the BackupStorageLocation
> validates as Available but backups stall on a silent 403.

The `velero` and `cnpg-shared` containers are both created by the Bicep
deployment above — the shared Postgres server's container must exist **before**
it starts archiving (unlike Velero, CNPG's `ObjectStore` does not create one;
without it the `Cluster` comes up but `ContinuousArchiving` never goes `True`).

The shared PostgreSQL server additionally needs the **storage-account key** in
Key Vault. Velero uses Workload Identity,
but the CNPG Barman plugin still needs a key (its Managed-Identity path is
finicky with multiple node identities), and ESO reads it from the vault:

```bash
az keyvault secret set --vault-name $KEY_VAULT_NAME --name backup-storage-account-key \
  --value "$(az storage account keys list -g $INFRA_RG -n $BACKUP_STORAGE_ACCOUNT \
              --query '[0].value' -o tsv)" >/dev/null
```

> Without this secret the failure is quiet: the `Cluster` starts and serves
> queries, `postgres-backup-storage` sits `SecretSyncedError`, and
> `ContinuousArchiving` never goes `True` — a working database that is not being
> backed up. **§11 verifies this** once there is a cluster to verify against.

> **REBUILD ONLY — give the new server a new `serverName`, and keep what is in
> `cnpg-shared`.** The storage account is durable, so a rebuild inherits the old
> cluster's database backups, and they are what you recover the databases from
> ([backup.md](backup.md#c-rebuild-after-losing-the-cluster)). Barman refuses to
> archive into a path that already holds another server's backups, so bump
> `serverName` in `postgres/cluster.yaml` first
> ([postgres.md](postgres.md#backups-and-restoring-from-them)). Reusing the old name
> looks identical to the missing-key case above: `Ready=True`, queries served,
> `ContinuousArchiving=False`, nothing archived.
>
> **Only if you have decided to throw the old databases away for good**, delete that
> server's backups. Set the name yourself; it is the old `serverName`:
> ```bash
> OLD_SERVER=<old-serverName>
> KEY=$(az storage account keys list -g $INFRA_RG -n $BACKUP_STORAGE_ACCOUNT --query '[0].value' -o tsv)
> az storage blob list --account-name $BACKUP_STORAGE_ACCOUNT --account-key "$KEY" \
>   -c cnpg-shared --prefix "${OLD_SERVER:?}/" --query 'length(@)'   # what would go
> az storage blob delete-batch --account-name $BACKUP_STORAGE_ACCOUNT --account-key "$KEY" \
>   -s cnpg-shared --pattern "${OLD_SERVER:?}/*"
> ```
> Use the **account key**, not `--auth-mode login`: listing blobs needs a Storage
> Blob Data role that infra logins do not necessarily hold, and the failure looks
> like an empty container rather than a permission error. Leave the other
> containers alone — `velero` and any `cnpg-<project>` hold live backups.

## 5b. Audit log workspace

The API server's audit log is shipped to a Log Analytics workspace in `$INFRA_RG`,
so it survives a cluster teardown — including one that is itself what you are
investigating. Do this **before §7a** — the cluster carries a diagnostic setting
that references this workspace by name.

```bash
# filterAuditNoise=false: the noise filter targets a table that does not exist yet.
# §11 re-runs this without it. On a rebuild the table exists — drop the flag here,
# or the filter is unlinked until §11. decisions.md entry 9.
az deployment group create -g $INFRA_RG -f infra/loganalytics.bicep \
  -p workspaceName=$LOG_WORKSPACE -p filterAuditNoise=false
```

> **What a wrong name actually does.** The cluster's reference is `existing`, which
> compiles to a computed resource ID with no lookup — so `what-if` **cannot** detect
> a mismatch, and a name that happens to match some *other* workspace deploys
> happily and ships the audit log there. A name matching nothing fails at deploy,
> but **not atomically**: the cluster is created first, so §7a reports Failed with a
> running, audit-less cluster. Fix the name and re-run §7a; do not tear anything
> down. The only proof this works is the §11 query.

Idempotent, so a rebuild re-runs it as a no-op. **Assert** both the name and the
resource group — the name alone is not enough, because §0 invites overriding
`$INFRA_RG` for a test deploy while the bicepparam pins the RG:

```bash
grep -q "auditWorkspaceName = '$LOG_WORKSPACE'"          infra/env/webservices.bicepparam \
  && grep -q "auditWorkspaceResourceGroup = '$INFRA_RG'" infra/env/webservices.bicepparam \
  && echo "audit workspace OK: $LOG_WORKSPACE in $INFRA_RG" \
  || echo "MISMATCH — bicepparam says: $(grep auditWorkspace infra/env/webservices.bicepparam | tr '\n' ' ')"

az monitor log-analytics workspace show -g $INFRA_RG -n $LOG_WORKSPACE \
  --query '{name:name, retention:retentionInDays, capGb:workspaceCapping.dailyQuotaGb, ingestion:workspaceCapping.dataIngestionStatus}' -o table
```

If you overrode `$INFRA_RG` **or** `$LOG_WORKSPACE`, add
`-p auditWorkspaceName=$LOG_WORKSPACE -p auditWorkspaceResourceGroup=$INFRA_RG` to
the §7a deployment alongside the existing `-p clusterName=$CLUSTER`. A test
cluster with its own durable resources overrides both.

> **It is capped at 1 GB/day, and the cap loses data.** Ingestion stops for the
> rest of the UTC day once hit — that protects the budget and is the right default
> for this cluster, but it means an audit gap exactly when something is generating
> a lot of API traffic. Raise `dailyQuotaGb` deliberately if that trade-off is
> wrong for you; the reasoning is in [decisions.md](decisions.md) entry 9.

**Then point the vault's audit log at it.** §3 deployed the vault before this
workspace existed. Re-run it with the workspace, so the vault records every secret
read ([decisions.md](decisions.md) entry 9). On a rebuild the workspace already
exists, so you can pass the parameter in §3 directly:

```bash
az deployment group create -g $INFRA_RG -f infra/keyvault.bicep \
  -p keyVaultName=$KEY_VAULT_NAME -p auditWorkspaceName=$LOG_WORKSPACE

az monitor diagnostic-settings list --resource "$(az keyvault show -n $KEY_VAULT_NAME --query id -o tsv)" \
  --query '[].{name:name, logs:logs[?enabled].category}' -o json   # expect audit-to-log-analytics, AuditEvent
```

## 5c. Audit alerting

Three rules, deployed outside the cluster so they still fire when the cluster is
the problem — and independent of the in-cluster Alertmanager gap:

```bash
az deployment group create -g $INFRA_RG -f infra/alerts.bicep   -p workspaceName=$LOG_WORKSPACE alertEmail=$ALERT_EMAIL
```

- `audit-diagnostic-setting-deleted` and `audit-workspace-deleted` — someone
  deletes the diagnostic setting or the workspace. Collection stops silently; the
  Activity Log is the only record. Two rules rather than one because Azure
  rejects a subscription-scope Administrative alert unless `operationName` is a
  top-level `equals`, so it cannot match a list.
- `audit-ingestion-capped` — the daily cap stops ingestion. The workspace keeps
  reporting healthy while dropping everything, so nothing else would show it.

**Confirm the email receiver is actually confirmed.** Azure sends a subscription
notice to a new address, and until someone acts on it the receiver exists while
delivering nothing:

```bash
az monitor action-group show -g $INFRA_RG -n audit-alerts \
  --query "emailReceivers[].{name:name, address:emailAddress, status:status}" -o table
```

Expect `status: Enabled`. `Disabled` means the confirmation mail was not accepted —
the alert will fire and reach no one.

> The Activity Log alert and the action group cost nothing. The cap rule is a log
> alert and is billed per rule per month — small, but not zero. See
> [decisions.md](decisions.md) entry 9 if you would rather drop it and rely on the
> quarterly check instead.

## 6. Write the bootstrap secrets to Key Vault

**Key Vault is the source of truth.** ESO's `ExternalSecret`s (in
`k8s/infra-manifest/external-secrets/`) materialize these into the cluster, so a
**rebuild recreates them automatically** — you never hand-create in-cluster
secrets.

Your write access to the vault was granted back in §4, because §5 already
needed it. Set the secrets now. The GitHub client secret is the real value
from §2.

```bash
az keyvault secret list --vault-name $KEY_VAULT_NAME --query "[].name" -o tsv   # what already exists (durable vault)

az keyvault secret set --vault-name $KEY_VAULT_NAME --name telemetry-store-root-user     --value admin
az keyvault secret set --vault-name $KEY_VAULT_NAME --name telemetry-store-root-password --value "$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name grafana-admin-password      --value "$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name grafana-github-client-secret --value "$GRAFANA_GITHUB_CLIENT_SECRET"

# Dex SSO (§2b) — without these, Headlamp and kubectl SSO do not work
az keyvault secret set --vault-name $KEY_VAULT_NAME --name dex-github-client-secret   --value "$DEX_GITHUB_CLIENT_SECRET"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name dex-headlamp-client-secret --value "$DEX_HEADLAMP_CLIENT_SECRET"

# Slack incoming webhooks for Alertmanager (§0). Both are needed: one missing
# keeps the whole alertmanager-slack Secret from syncing. Stored ONLY if it is a real
# webhook: a placeholder here leaves Alertmanager running and delivering
# nothing, which reads exactly like a quiet channel. Not `exit 1`, so pasting
# this block into an interactive shell cannot close it.
store_webhook() {   # <Key Vault secret name> <url>
  case "$2" in
    https://hooks.slack.com/services/*)
      az keyvault secret set --vault-name $KEY_VAULT_NAME --name "$1" --value "$2" -o none && echo "stored $1" ;;
    *)
      echo "NOT STORED: $1 is not a real Slack webhook — see §0" ;;
  esac
}
store_webhook alertmanager-slack-webhook-url          "$SLACK_WEBHOOK_URL"
store_webhook alertmanager-slack-projects-webhook-url "$SLACK_PROJECT_WEBHOOK_URL"
```

**Sealed Secrets sealing key (do this once; it must survive every rebuild).** The
Sealed Secrets controller would otherwise generate its own RSA key on first start
and self-rotate it — a rebuild would then mint a *new* key and make every
committed `SealedSecret` undecryptable. So we generate one long-lived key pair,
store it in the durable Key Vault, and let ESO re-materialize it on each rebuild
*before* the controller starts (which adopts it instead of generating a fresh
one). Auto-rotation is disabled in the controller values (`keyrenewperiod "0"`).
Generate and store the pair **only if it isn't already in the vault** (a rebuild
must reuse the existing one):

```bash
if ! az keyvault secret show --vault-name $KEY_VAULT_NAME --name sealed-secrets-tls-key >/dev/null 2>&1; then
  openssl req -x509 -nodes -newkey rsa:4096 -keyout /tmp/ss-tls.key -out /tmp/ss-tls.crt \
    -subj "/CN=sealed-secret/O=sealed-secret" -days 3650
  az keyvault secret set --vault-name $KEY_VAULT_NAME --name sealed-secrets-tls-crt --file /tmp/ss-tls.crt
  az keyvault secret set --vault-name $KEY_VAULT_NAME --name sealed-secrets-tls-key --file /tmp/ss-tls.key
  shred -u /tmp/ss-tls.key /tmp/ss-tls.crt    # never leave the private key on disk
fi
```

**Live cluster only, and only when the key pair is new:** publish the public half,
which projects seal with ([k8s/access/README.md](../k8s/access/README.md)), and
commit it. A rebuild that reuses the key skips this.

```bash
az keyvault secret show --vault-name $KEY_VAULT_NAME --name sealed-secrets-tls-crt \
  --query value -o tsv > "$(git rev-parse --show-toplevel)/k8s/access/sealed-secrets.crt"
```

**Never do this for a test cluster.** `scripts/new-project-db.sh` and every project
seal with that file, and what they seal would not decrypt in the live cluster. Save
a test cluster's certificate outside the repo and pass it with `--cert`.

The `ExternalSecret`s then produce the in-cluster secrets consumers expect:
`telemetry-store-root`, `loki-telemetry-store`, `thanos-objstore` (composed from
the telemetry-store values),
`grafana-admin`, `grafana-github-oauth`, `dex-oauth` (Dex's GitHub + Headlamp
client secrets), `headlamp-oidc` (the same Headlamp secret, in its own namespace),
and the Sealed Secrets `sealed-secrets-key` (a `kubernetes.io/tls` Secret labelled
`active`, which the controller adopts).

> **How the ordering works (no hand-seeding):** sync-waves are arranged so secrets
> exist before the things that use them. The ESO operator is wave 0; the
> `ClusterSecretStore` + `ExternalSecret`s (the `external-secrets-config` app) are
> wave 1, alongside the telemetry store and ahead of wave-2 monitoring. If a
> consumer starts a moment before its secret is materialized it crash-loops and
> **self-heals** the instant ESO reconciles the value. A rebuild recreates every
> secret from the Key Vault.

> **Why infra secrets stay on KV/ESO (not Sealed Secrets):** the cluster also runs
> Sealed Secrets (the self-service, commit-safe path for *projects*), so it's fair
> to ask why these infra secrets aren't sealed instead. They shouldn't be, for
> three reasons: **(1) dependency direction** — Sealed Secrets is *built on top of*
> KV/ESO here (its sealing key is itself an `ExternalSecret` from the Key Vault),
> so sealing an infra secret wouldn't remove the KV dependency, only add the
> controller as an extra hop that must be healthy. **(2) Bootstrap ordering** —
> these secrets are consumed in waves 1–2; the sealed-secrets controller is itself
> wave 2, so a sealed infra secret would gain a longer, more fragile dependency
> chain than reading straight from KV. **(3) Value handling** — the random secrets
> (`telemetry-store-*`, `grafana-admin-password`) are generated with
> `openssl rand` directly into KV and no human ever sees the plaintext; the GitHub
> client secrets are external values you must custody centrally and rotate.
> Sealing either would mean handling the raw plaintext locally at `kubeseal`
> time — a downgrade. So: **infra secrets → KV/ESO** (early, durable,
> controller-independent); **project secrets → Sealed Secrets or KV/ESO**, the
> project's choice (see onboarding.md "Secrets").

---

# Part 2 — Provision the cluster

## 7a. Review params + deploy

`infra/env/webservices.bicepparam` holds the cluster shape (name, region, VM size,
node count, SLA tier). It is committed and holds no secrets. The cluster **name**
is overridden on the command line below (so a test deploy needs no edit to the
committed file); if you changed `$LOCATION` or want a different node size/count,
edit the param file.

```bash
az group create -n $CLUSTER_RG -l $LOCATION
az deployment group what-if -g $CLUSTER_RG -f infra/main.bicep -p infra/env/webservices.bicepparam -p clusterName=$CLUSTER   # preview, creates nothing
az deployment group create  -g $CLUSTER_RG -f infra/main.bicep -p infra/env/webservices.bicepparam -p clusterName=$CLUSTER
```

> **`-p clusterName=$CLUSTER` is not optional.** The param file pins
> `clusterName = 'webservices-v2'` (the production name), so without this
> override a test deploy creates a resource group named `$CLUSTER_RG` containing
> a cluster still called `webservices-v2` — and every later step that does
> `az aks show -n $CLUSTER` fails with "not found". A CLI `-p` takes precedence
> over the same parameter in the `.bicepparam` file.

> **A test cluster with its own durable resources overrides three params, not
> one.** The param file pins the audit workspace to the production name *and*
> resource group, so override both alongside `clusterName`:
> ```
> -p auditWorkspaceName=$LOG_WORKSPACE -p auditWorkspaceResourceGroup=$INFRA_RG
> ```
> §5b asserts these two against the bicepparam and prints `MISMATCH` if they
> disagree — that assertion is what catches a forgotten override. Why a test
> cluster gets its own durable resources at all: [decisions.md](decisions.md)
> entry 20.

`$CLUSTER_RG` is the cluster's resource group, distinct from the durable
`$INFRA_RG`. AKS also auto-creates a *node* resource group (named
`MC_<cluster-rg>_<cluster>_<location>` by Azure) for the VMs/disks/LB; you don't
create it, and `az group delete -g $CLUSTER_RG` removes both.

A good `what-if` ends with `Resource changes: 2 to create.` and a
`+ Microsoft.ContainerService/managedClusters/<cluster>` block. Deploy takes
~5–10 min.

## 7b. Get credentials + verify

```bash
az aks get-credentials -g $CLUSTER_RG -n $CLUSTER --admin --overwrite-existing \
  --file ./.kube-webservices                     # gitignored (.kube-*)
export KUBECONFIG=$PWD/.kube-webservices
kubectl get nodes -o wide                        # Ready, Standard_D4s_v6, AzureLinux
kubectl -n kube-system get pods | grep cilium    # cilium + cilium-operator Running (eBPF dataplane)
```

> **`--overwrite-existing` matters on a rebuild.** A rebuilt cluster reuses the
> name but gets a new CA cert and endpoint, so a leftover entry from the previous
> cluster is stale. Without the flag `az` refuses to replace it; with it the entry
> is replaced (it overwrites the matching cluster entry, not the whole file). A
> stale entry fails as TLS or connection errors that read like a broken new
> cluster. To be certain of a clean file, `rm -f ./.kube-webservices` first.

The `--admin` kubeconfig is the infra bootstrap credential — a static cert that
bypasses Dex and RBAC entirely. It is **deleted in §12** once developer SSO is
proven; re-runnable at any time if you need it back.

---

# Part 3 — Cluster-derived wiring

These steps need values only the *running* cluster produces. Fetch them into
variables now.

## 8. Federate the identities to the cluster's OIDC issuer

The cluster's OIDC issuer is **per-cluster** — a rebuild mints a new one, so this
is the one identity step that must be redone each rebuild (the identities and role
grants from Part 1 persist). Both ESO and Velero bind to the same issuer.

```bash
ISSUER=$(az aks show -g $CLUSTER_RG -n $CLUSTER --query oidcIssuerProfile.issuerUrl -o tsv)

az identity federated-credential create -g $INFRA_RG --identity-name $ESO_IDENTITY \
  -n $FEDCRED_ESO --issuer "$ISSUER" \
  --subject "system:serviceaccount:external-secrets:external-secrets" \
  --audiences "api://AzureADTokenExchange"

az identity federated-credential create -g $INFRA_RG --identity-name $VELERO_IDENTITY \
  -n $FEDCRED_VELERO --issuer "$ISSUER" \
  --subject "system:serviceaccount:velero:velero" \
  --audiences "api://AzureADTokenExchange"
```

## 8b. Enable the JWTAuthenticator preview (subscription-wide)

Without this, Headlamp and `kubectl` SSO **do not work**: Dex issues a valid
token, the API server does not trust it, and every request is rejected. It is an
AKS control-plane resource applied with `az` — not GitOps — so it is easy to skip,
and the symptom does not point at it: the GitHub login succeeds and then **bounces
straight back to the login screen**. (A login that succeeds and shows an *empty*
UI is a different fault — that is RBAC, §8c or Headlamp's own role.)

It is placed here because `az feature register` is subscription-wide and can take
several minutes to leave `Registering`. Doing it now keeps it off the critical
path; the authenticator that uses it is registered in §11.

> **Preview feature.** `JWTAuthenticatorPreview` is in preview; weigh that before
> relying on it in production. The cluster is fully usable without it — you just
> administer it with the admin kubeconfig instead of GitHub SSO.

> ⚠️ **`az feature register` is SUBSCRIPTION-wide, not cluster-scoped.** The three
> commands this SSO path needs have three different blast radii, and only one is
> confined to this cluster:
>
> | Command | Scope | Reaches other clusters? |
> |---|---|---|
> | `az extension add` | this **workstation** only | no — just your local `az` |
> | `az feature register` | the whole **subscription** | **yes, potentially** |
> | `az aks jwtauthenticator add` (§11) | this **cluster** only | no |
>
> If the subscription also hosts production workloads, registering a preview
> feature there is a decision to make deliberately — not a routine step. In
> practice the risk is low (registering *enables* a capability; it does not alter
> existing clusters, which keep running unchanged unless someone configures a
> JWTAuthenticator on them), but Microsoft's preview terms apply subscription-wide
> and preview features have historically changed defaults for newly-created
> resources. Check what is already registered before adding to it, and note that
> unregistering is possible but re-registering takes minutes:
>
> ```bash
> az feature list --namespace Microsoft.ContainerService \
>   --query "[?properties.state=='Registered'].name" -o tsv     # what is already on
> # az feature unregister --namespace Microsoft.ContainerService --name JWTAuthenticatorPreview
> ```
>
> A side effect of the extension: every later `az aks` command prints
> `WARNING: The behavior of this command has been altered by the following
> extension: aks-preview`. That is expected, not a problem.

```bash
# Check first. All three must be true before the authenticator can be added,
# and on a subscription that has done this before they already are.
az extension list --query "[?name=='aks-preview'].version" -o tsv   # expect a version
az feature show --namespace Microsoft.ContainerService \
  --name JWTAuthenticatorPreview --query properties.state -o tsv    # expect Registered
az provider show --namespace Microsoft.ContainerService \
  --query registrationState -o tsv                                  # expect Registered
```

**All three as expected? Skip the rest of this step** and continue at §8c.
Feature registration is subscription-wide and permanent, so an earlier install on
this subscription has already done it — there is nothing to repeat. Otherwise run
only the parts that came back wrong:

```bash
az extension add --name aks-preview                                    # once per workstation
# "No stable version ... Preview versions allowed" and "already installed" are
# both normal: aks-preview only ever ships preview builds.

az feature register --namespace Microsoft.ContainerService --name JWTAuthenticatorPreview
az feature show --namespace Microsoft.ContainerService --name JWTAuthenticatorPreview \
  --query properties.state -o tsv                                      # wait for "Registered"

# REQUIRED once the feature flips, and the step most often skipped: until the
# provider is re-registered the feature reads Registered without being in effect.
az provider register --namespace Microsoft.ContainerService
```

`infra/jwtauthenticator/dex.json` and the `az aks jwtauthenticator add` that
consumes it are **not here** — they are in §11, once Dex is actually serving.
Azure fetches the issuer's discovery document and refuses an issuer it cannot
reach, so the command cannot run before DNS and certificates exist:

```
(JWTAuthenticatorInvalidIssuer) The issuer URL "https://dex.<HOST>" must be
publicly accessible.
```

Only the subscription-level enablement above belongs this early.

## 8c. Grant the infra team cluster-admin

RBAC still has to say what those identities may do. Bind the infra team's group
string to `cluster-admin` (adjust the team name if yours differs):

```bash
kubectl create clusterrolebinding webservices-infra-admin \
  --clusterrole=cluster-admin \
  --group="aks:jwt:Scouterna:Webservices Infra"
```

> **The group string must match what Dex emits, exactly.** It is the team's
> **display name verbatim** (spaces included), not the slug. A mismatch fails
> **silently** — login succeeds and the user simply sees nothing.
>
> Dex does not exist yet (wave 2, deployed in §10), so this binding is made from
> the known team name now and **confirmed against a real token in §11**. RBAC
> accepts a group that has no members yet, so creating it here is safe.

### The shared developer kubeconfig

Developers reach the cluster with `kubectl` through the same Dex login. They need
a kubeconfig that points at this cluster and shells out to `kubectl oidc-login` —
**onboarding.md tells them to get it from the infra team, so it has to exist.**

It holds **no secrets**: the API address, the cluster's public CA, and an `exec`
block. It is **identical for every developer** — identity is established at login
time, so it can be committed and handed out freely. Generate it once per cluster
(the server address and CA are cluster-specific):

```bash
SERVER=$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')
CA=$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')

cat > k8s/access/oidc-kubeconfig <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: webservices
    cluster:
      server: $SERVER
      certificate-authority-data: $CA
contexts:
  - name: webservices
    context: {cluster: webservices, user: oidc}
current-context: webservices
users:
  - name: oidc
    user:
      exec:
        apiVersion: client.authentication.k8s.io/v1beta1
        command: kubectl
        args:
          - oidc-login
          - get-token
          - --oidc-issuer-url=https://dex.$HOST
          - --oidc-client-id=kubectl
          - --oidc-extra-scope=openid
          - --oidc-extra-scope=profile
          - --oidc-extra-scope=email
          - --oidc-extra-scope=groups
          - --oidc-extra-scope=offline_access
          - --skip-open-browser
        interactiveMode: IfAvailable
EOF
```

> **Keep `--skip-open-browser`.** Without it the plugin tries to launch a browser
> itself, which fails where there is no graphical environment (WSL). It still
> needs a browser — it prints the URL instead of opening it.

Generating it here is fine — the server address and CA come from the running
cluster. **It cannot be tested yet:** it authenticates through Dex, which is
wave 2 and does not exist until §10, and it needs `dex.$HOST` to resolve, which
needs the DNS from §11. Verification is in §11.

> **`--oidc-client-id=kubectl` must be in the JWTAuthenticator's `audiences`.**
> `dex.json` lists both `headlamp` and `kubectl`; if `kubectl` is missing there,
> Headlamp works and `kubectl` fails with `Unauthorized` — the token is valid but
> its audience is not accepted. After changing audiences, run
> `kubectl oidc-login clean` to drop the cached (rejected) token.

> The plugin is [int128/kubelogin][kubelogin-install], **not** Azure's `kubelogin`
> — different tools, same name. Developers install it themselves (onboarding.md
> section B).

[kubelogin-install]: https://github.com/int128/kubelogin

Project developers are *not* granted here — they get per-namespace RoleBindings
through the normal onboarding flow (see [onboarding.md](onboarding.md) section B).

**Commit the kubeconfig.** It is how developers get it — `k8s/access/README.md`
points them at the repo copy. It holds the API server address, the cluster's
public CA and an `exec` block, and **no token or secret**, so it is safe in a
public repo. It is also cluster-specific, so a rebuild replaces it:

```bash
git add k8s/access/oidc-kubeconfig
git commit -m "Update the shared developer kubeconfig"   # first install or rebuild
```

> Despite the name, this file is **not** ignored by `.gitignore`, and that is
> deliberate — the patterns there (`kubeconfig`, `*.kubeconfig`) target the
> *admin* kubeconfig, which does carry credentials and must never be committed.

## 9. Fill the manifest placeholders, then commit + push

Fill the `<...>` placeholders in the manifests. These are hostnames and Azure
identifiers, not secrets — safe to commit.

### 9a. `<HOST>`, `<ZONE>`, `<APP_DOMAIN>`, `<CLUSTER>` — fill these mechanically

All four are already set from §0, so none needs a lookup and none should be
edited by hand: `<HOST>` alone appears 13 times across four files (15 in the
text — two sit in comments, which the checker ignores).

```bash
# Every occurrence, in one pass. Run from the repo root.
grep -rlZ -e '<HOST>' -e '<ZONE>' -e '<APP_DOMAIN>' -e '<CLUSTER>' k8s/ \
  | xargs -0 sed -i -e "s#<HOST>#$HOST#g" -e "s#<ZONE>#$ZONE#g" \
                    -e "s#<APP_DOMAIN>#$APP_DOMAIN#g" -e "s#<CLUSTER>#$CLUSTER#g"

git diff --stat    # expect: dex, headlamp x2, kube-prometheus-stack, alloy,
                   # cluster-infra/admissionpolicy/reserved-hostnames
```

`<HOST>` becomes the ingress host, the TLS host, Grafana's `root_url`, Dex's
issuer and both OIDC callback URLs. `<ZONE>` and `<APP_DOMAIN>` are the reserved
zone and project territory, and appear only in the admission policy that keeps
them apart. `<CLUSTER>` becomes the Loki `cluster` label in **both** Alloy
pipelines — pod logs and Kubernetes events. The one `<HOST>`
this misses is `infra/jwtauthenticator/dex.json`, filled in §11 where it is
used — it cannot be filled sooner, because Azure rejects an issuer that is not
yet reachable.

> These two were committed literals until 2026-09-12. A copy of the repo then
> served the *original* cluster's hostnames while its operator pointed DNS and
> certificates at a different one: certificates fail HTTP-01, every URL 404s, and
> Dex issues tokens under an issuer nothing validates against. The runbook also
> claimed the hostname derived from `$HOST`, and it did not.

### 9b. The rest — read back from Azure, then edit

```bash
# Read the three values only the running cluster / identities can give us.
ESO_CLIENT_ID=$(az identity show -g $INFRA_RG -n $ESO_IDENTITY --query clientId -o tsv)
VELERO_CLIENT_ID=$(az identity show -g $INFRA_RG -n $VELERO_IDENTITY --query clientId -o tsv)
NODE_RESOURCE_GROUP=$(az aks show -g $CLUSTER_RG -n $CLUSTER --query nodeResourceGroup -o tsv)

# Printed in the SAME ORDER as the edits below, one per line, so you can work
# straight down the list.
echo "ESO_CLIENT_ID=$ESO_CLIENT_ID"
echo "GRAFANA_GITHUB_CLIENT_ID=$GRAFANA_GITHUB_CLIENT_ID"
echo "DEX_GITHUB_CLIENT_ID=$DEX_GITHUB_CLIENT_ID"
echo "VELERO_CLIENT_ID=$VELERO_CLIENT_ID"
echo "BACKUP_STORAGE_ACCOUNT=$BACKUP_STORAGE_ACCOUNT"
echo "INFRA_RG=$INFRA_RG"
echo "SUBSCRIPTION_ID=$SUBSCRIPTION_ID"
echo "NODE_RESOURCE_GROUP=$NODE_RESOURCE_GROUP"
echo "KEY_VAULT_NAME=$KEY_VAULT_NAME"
```

Every placeholder is named for exactly one variable, so the rule is always
**`<NAME>` takes `$NAME`**. Work down the list in the order printed above:

| # | File | Placeholder(s) to replace |
|---|---|---|
| 1 | `k8s/argocd/infra-apps/external-secrets.yaml` | `<ESO_CLIENT_ID>` |
| 2 | `k8s/infra-manifest/monitoring/kube-prometheus-stack-values.yaml` | `<GRAFANA_GITHUB_CLIENT_ID>` |
| 3 | `k8s/infra-manifest/dex/values.yaml` | `<DEX_GITHUB_CLIENT_ID>` |
| 4 | `k8s/argocd/infra-apps/velero.yaml` | `<VELERO_CLIENT_ID>`, `<BACKUP_STORAGE_ACCOUNT>`, `<INFRA_RG>`, `<SUBSCRIPTION_ID>` (**twice**), `<NODE_RESOURCE_GROUP>` |
| 5 | `k8s/infra-manifest/external-secrets/clustersecretstore.yaml` | `<KEY_VAULT_NAME>` (inside `vaultUrl`) |
| 6 | `k8s/infra-manifest/postgres/cluster.yaml` | `<BACKUP_STORAGE_ACCOUNT>` (**twice** — the ExternalSecret template and the ObjectStore `destinationPath`) |

> The two GitHub client ids (rows 2 and 3) are **different values from different
> OAuth apps** — mixing them up breaks that login. That is why neither is called
> just `GITHUB_CLIENT_ID`.

> **Alloy's two `cluster` labels must agree**, and §9a is what makes them. If you
> ever edit them by hand instead, change both or neither: a mismatch silently
> splits logs and events across two `cluster` values, and the event panels in
> Grafana read as empty rather than erroring.

> **Velero's two `resourceGroup` values are different on purpose** (row 4): the
> backup storage location takes `$BACKUP_STORAGE_ACCOUNT`'s resource group
> (`$INFRA_RG`), while the volume snapshot location takes `$NODE_RESOURCE_GROUP`
> — that is where the cluster's disks live. Swapping them breaks backups.

Check nothing was missed before committing:

```bash
scripts/check-placeholders.sh --expect-filled
```

**Then commit and push.** ArgoCD syncs from the Git repo, not your working tree —
an unpushed edit has no effect. Push before applying the root app (§10), and again
whenever you change a filled-in value later:

```bash
# Stage exactly the files 9a and 9b touched — never `git add -A`/`-u`, which
# would sweep up anything else you happen to have modified.
git add k8s/argocd/infra-apps/external-secrets.yaml \
        k8s/infra-manifest/monitoring/kube-prometheus-stack-values.yaml \
        k8s/infra-manifest/dex/values.yaml \
        k8s/infra-manifest/cluster-infra/admissionpolicy/reserved-hostnames.yaml \
        k8s/argocd/infra-apps/velero.yaml \
        k8s/infra-manifest/external-secrets/clustersecretstore.yaml \
        k8s/infra-manifest/postgres/cluster.yaml \
        k8s/infra-manifest/headlamp/deployment.yaml \
        k8s/infra-manifest/headlamp/ingress.yaml \
        k8s/infra-manifest/monitoring/alloy-values.yaml

git diff --cached          # review: only the placeholders you filled should appear
git status --short         # anything still unstaged is intentionally left out

git commit -m "Fill infra hostnames / client-ids / vault URL"
git push
```

> **Don't miss the `clustersecretstore.yaml` `vaultUrl`.** It's a separate file
> from the client-ids and easy to skip — a left-over `<KEY_VAULT_NAME>` there is
> the most common cause of a stalled bring-up (see Troubleshooting).

---

# Part 4 — Bootstrap ArgoCD

## 10. Install ArgoCD and apply the root app

**Last chance to catch an unfilled placeholder.** From here on ArgoCD syncs
whatever is in Git, and a `<PLACEHOLDER>` reaches Helm as a literal string —
Velero authenticates as a client-id called `<VELERO_CLIENT_ID>` and fails at
**runtime, not at sync**, so the app still reports `Synced`/`Healthy`.

Check **the pushed commit**, not your working tree — that is what ArgoCD reads:

```bash
git fetch origin
scripts/check-placeholders.sh --expect-filled origin/$(git branch --show-current)
```

Anything listed sends you back to §9: fill it, commit, push, re-run.

> This is the reverse of the check CI runs. Upstream `main` is the **template**,
> where the placeholders are supposed to still be there (CI runs
> `--expect-template` and fails if a real value is committed over one). Your
> install branch is the filled-in copy. Both checks use the same script.

```bash
kubectl create namespace argocd
# --server-side is REQUIRED: the applicationsets CRD exceeds the client-side
# last-applied-configuration annotation size limit and a plain apply fails on it.
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.4.5/manifests/install.yaml

# Wait for ArgoCD to be ready before applying the root app. The
# application-controller (a StatefulSet) is what reconciles the root app, so wait
# for it too — not just the server. Each command blocks until its rollout is done.
kubectl -n argocd rollout status deploy/argocd-server
kubectl -n argocd rollout status deploy/argocd-repo-server
kubectl -n argocd rollout status statefulset/argocd-application-controller

kubectl apply -f k8s/argocd/projects/              # infra + project-infra (+ per-project)
kubectl apply -f k8s/argocd/infra-root-app.yaml    # app-of-apps; recurses infra-apps/ by sync-wave
kubectl apply -f k8s/argocd/projects-root/         # both ApplicationSets (see below)
```

**These three applies are the only hand-applied surface, and they happen once —
here, during installation.** `kubectl` is fine while installing; it is not a
normal-operations tool. Everything after this — a new common service, a new
project, a handed-over workload, even an edit to an AppProject — reaches the
cluster by pushing to Git.

The AppProjects are applied by hand here only because of a bootstrap ordering
problem: `infra-root` cannot sync an Application whose `project:` does not exist
yet. Immediately afterwards the wave `-1` app `argocd-projects` **adopts** the
objects in `k8s/argocd/projects/` and owns them from then on, so later edits are
a commit. Confirm the adoption took:

```bash
kubectl get app -n argocd argocd-projects   # expect: Synced / Healthy
```

Two ApplicationSets make project onboarding work, one per route. Without them a
project can be committed correctly and **nothing happens**, with no error
anywhere. Confirm both exist:

```bash
kubectl get applicationset -n argocd     # expect: project-infra AND project-gitops
```

- **`project-infra`** watches `k8s/projects/*/infra/` and generates the
  infra-owned Application per project (namespaces, developer RBAC, database).
- **`project-gitops`** reads each `k8s/projects/*/gitops.yaml` and generates the
  AppProject + Applications for a project that runs its **own** GitOps repo
  (see [onboarding.md](onboarding.md)). It produces nothing until a project
  declares one, so an empty result from `kubectl get appproject` is normal.

After you apply the root app it takes a minute or two for ArgoCD to discover the
child apps and start syncing them wave by wave — `get applications` showing
nothing (or apps briefly `Missing`/`OutOfSync`) at first is normal.

The root app brings up every common service in dependency order:

| Wave | Services |
|---|---|
| -1 | argocd-projects (adopts the AppProjects applied above, so later edits are a commit) |
| 0 | cluster-infra (StorageClasses + ClusterIssuers), cert-manager, external-secrets (ESO operator), gateway-api-crds |
| 1 | traefik, telemetry-store, telemetry-store-buckets, cloudnative-pg, external-secrets-config (ClusterSecretStore + ExternalSecrets), barman-cloud-plugin, sealed-secrets-key (durable sealing key ExternalSecret) |
| 2 | monitoring (kube-prometheus-stack + Loki + Alloy), dex, sealed-secrets (controller — after its key), postgres (the shared PostgreSQL server) |
| 3 | thanos, headlamp, postgres-databases (per-project databases on the shared server) |
| 4 | governance (alerts + dashboard), velero |

> **`external-secrets` will go `Degraded` on a first install — this is expected.**
> Its ServiceMonitor cannot be created until the CRD arrives with monitoring in
> wave 2, and ArgoCD's retry budget (5 attempts) is normally spent before then.
> Once monitoring is `Synced`, re-sync ESO — a **refresh is not enough**, because
> it only re-reads Git and does not restart a stalled operation:
> ```bash
> kubectl patch app -n argocd external-secrets --type merge \
>   -p '{"operation":{"initiatedBy":{"username":"admin"},"sync":{"revision":"main"}}}'
> ```
> If monitoring itself is stuck at `Unknown`, that is a render failure, not a
> sync failure — one bad source fails the whole multi-source app. Check with
> `kubectl -n argocd get app monitoring -o jsonpath='{.status.conditions}'`.

## 11. Verify + DNS

```bash
kubectl -n argocd get applications                  # sync/health of every service
kubectl -n traefik get svc traefik                  # note EXTERNAL-IP (TWO IPs — v4 and v6)
kubectl -n velero get backupstoragelocation default # -> Available
```

Give it a few minutes and re-run `get applications` — apps should progress to
`Synced`/`Healthy` wave by wave. Then point the infra-app DNS (`*.$HOST`) at the
Traefik LoadBalancer.

If some apps don't come up, see **Troubleshooting** below — the most common cause
is an unfilled placeholder from §9.

### The Sealed Secrets controller adopted the DURABLE key

**Check this on every rebuild — it is a race, and losing it is invisible.** The
controller adopts an existing sealing key if it finds one at startup, and mints
its own if it does not. Sync waves order when apps *start syncing*, not when
their resources are *ready*, so the wave-1 `ExternalSecret` can materialize
seconds after the wave-2 controller has already looked. Observed on a real
install: the controller found no keys 8s after starting, minted its own, and
ESO's key landed 41s later.

A controller running on a self-minted key is **fully healthy in every view** —
and every `SealedSecret` committed against the durable key silently fails to
decrypt, including after the next rebuild.

```bash
kubectl -n sealed-secrets logs deploy/sealed-secrets-controller --tail=50 | grep -i 'private key'
```

Expect `registered private key` with **`secretname=sealed-secrets-key`**. If the
only name logged is a generated one like `sealed-secrets-keyXXXXX`, the controller
won the race against ESO and made its own key. The fix is a restart, once the
durable key exists:

```bash
kubectl -n sealed-secrets rollout restart deploy/sealed-secrets-controller
```

**After a repair both names appear in the log, and that is correct** — the
controller keeps every key it finds, so anything sealed with the old one stays
decryptable. What matters is which key it *seals* with, which is the newest it
holds. Ask the controller instead of reading the log:

```bash
kubectl -n sealed-secrets port-forward svc/sealed-secrets-controller 18080:8080 &
sleep 3
curl -sS http://127.0.0.1:18080/v1/cert.pem | openssl x509 -noout -fingerprint -sha256
kill %1

# Must be the same fingerprint as the durable cert in Key Vault:
az keyvault secret show --vault-name $KEY_VAULT_NAME --name sealed-secrets-tls-crt \
  --query value -o tsv | openssl x509 -noout -fingerprint -sha256

# Live cluster: and as the committed copy that projects seal with:
openssl x509 -noout -fingerprint -sha256 -in k8s/access/sealed-secrets.crt
```

If the first two differ, the controller is sealing with a key that is **not** in
Key Vault and the next rebuild cannot decrypt what you seal today. If the
committed copy differs, whatever projects seal with it does not decrypt.

### Backups are actually running

Both backup paths report healthy while doing nothing, so check them explicitly.
`BackupStorageLocation: Available` above covers Velero; the shared Postgres needs
its own check, because a `Cluster` that serves queries perfectly can be archiving
nothing at all:

```bash
kubectl get externalsecret -n postgres          # postgres-backup-storage -> READY True
kubectl get cluster -n postgres shared -o jsonpath='{.status.conditions}' | tr ',' '\n' | grep -i archiv
```

`ContinuousArchiving` must be `True`. If it is not, the cause is upstream in the
install: either the `backup-storage-account-key` secret is missing from Key Vault
(§5) or the `cnpg-shared` container does not exist. Both leave the database up
and unbacked-up, and neither raises an alert.

### IMDS is blocked

`deny-imds-egress` (wave 0, in `cluster-infra`) denies egress to the Azure
Instance Metadata Service from every namespace except `kube-system`, closing the
path where any pod mints tokens for the node's kubelet identity. **`Synced` and
`Healthy` do not mean this policy exists, let alone that it is enforced.** Two
distinct failure shapes look identical from `get applications`:

- The object is **applied but not enforced** — an unenforced policy looks
  identical to an enforced one; the app is `Synced` either way because the
  object exists.
- The object is **missing entirely**, and `cluster-infra` still reports
  `Synced`/`Healthy` — this happens when the app is sitting on a commit behind
  `origin/main` that predates the policy, or when a manual sync dropped it (see
  [argocd.md](argocd.md) "Sync — actually apply"). `Synced` compares against
  the revision the app last recorded, not against the tip of `main`.

Check the revision before probing the object:

```bash
kubectl -n argocd get app cluster-infra   -o jsonpath='{.status.sync.revision}{"\n"}'
git -C "$(git rev-parse --show-toplevel)" rev-parse origin/main
# the two must match — if they don't, the app hasn't seen the commit you expect
```

Then probe the object itself:

```bash
kubectl get crd ciliumclusterwidenetworkpolicies.cilium.io   # CRD present at all
kubectl get ciliumclusterwidenetworkpolicies deny-imds-egress

kubectl run imds-probe --rm -it --restart=Never -n <project-ns> \
  --image=curlimages/curl:latest -- \
  curl -sS -m 5 -H 'Metadata:true' \
  'http://169.254.169.254/metadata/instance?api-version=2021-02-01'
```

The probe must exit **28** (timeout). Anything else is **not** a pass: a JSON
document means the policy is not being enforced — check the CRD exists and that
`cluster-infra` synced it — and any other failure means the probe never ran.

Then confirm the Azure-authenticating components still work, since they must be
using Workload Identity rather than the node identity:

```bash
kubectl get externalsecrets -A                  # READY True, still refreshing
kubectl -n velero get backupstoragelocation default   # -> Available
```

If an `ExternalSecret` starts failing only *after* this policy applies, it was
silently falling back to the node identity through IMDS — fix the federated
credential (§8), don't widen the policy.

### Telemetry store is closed

Same trap as the IMDS policy: `telemetry-store` reports Synced whether or not
Cilium enforces `telemetry-store-ingress`. Probe from both sides:

```bash
# From a project namespace: must exit 28 (timeout)
kubectl run store-probe --rm -it --restart=Never -n <project-ns> \
  --image=curlimages/curl:latest -- \
  curl -sS -m 5 -o /dev/null -w '%{http_code}\n' \
  http://telemetry-store.telemetry-store.svc.cluster.local:9000/minio/health/live

# From monitoring: must print 200
kubectl run store-probe --rm -it --restart=Never -n monitoring \
  --image=curlimages/curl:latest -- \
  curl -sS -m 5 -o /dev/null -w '%{http_code}\n' \
  http://telemetry-store.telemetry-store.svc.cluster.local:9000/minio/health/live
```

A `200` from the project namespace means the policy is not enforced. A timeout
from `monitoring` means it is too tight, and Loki and Thanos are about to fail
([security.md](security.md) §4). Any other failure means the probe never ran —
in a `restricted` namespace, Pod Security rejects the curl pod; use a `baseline` one.

### Monitoring is closed

The `governance` app reports Synced whether or not the policies in
`networkpolicy-ingress.yaml` are enforced, and two of the three allowed paths
fail silently. Check all of them:

```bash
# 1. From a project namespace, every monitoring API must time out (exit 28)
kubectl run mon-probe --restart=Never -n <project-ns> --image=curlimages/curl:latest \
  --command -- sh -c 'for u in http://loki.monitoring:3100/ready \
    http://kps-kube-prometheus-stack-prometheus.monitoring:9090/-/ready \
    http://kps-kube-prometheus-stack-alertmanager.monitoring:9093/-/ready; do
    curl -sS -m 5 -o /dev/null "$u"; echo "$u exit=$?"; done'
kubectl -n <project-ns> wait --for=jsonpath='{.status.phase}'=Succeeded pod/mon-probe --timeout=60s
kubectl -n <project-ns> logs mon-probe; kubectl -n <project-ns> delete pod mon-probe

# 2. Grafana through Traefik: must print 200
curl -s -o /dev/null -w '%{http_code}\n' https://grafana.$HOST/api/health

# 3. The admission webhook is reachable: an invalid rule must be REJECTED, fast.
#    Accepted after ~10s means the webhook was blocked and silently skipped.
cat <<'EOF' | kubectl apply --dry-run=server -f -
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata: {name: webhook-probe, namespace: monitoring}
spec: {groups: [{name: probe, rules: [{alert: Probe, expr: "not promql("}]}]}
EOF
```

The HTTP-01 solver path cannot be probed until a renewal: check `grafana-tls`
is still `Ready` after its next renewal (`kubectl -n monitoring get certificate`),
or prove it early with a `letsencrypt-staging` Certificate for the same host
([security.md](security.md) §5).

### Sealed Secrets controller is closed

Two paths lead to the controller's API, and each has its own control
([security.md](security.md) §6). Check both, and that the scrape still works:

```bash
# 1. Through the API server's proxy: `no` for a project team and for a pod's token
for g in 'aks:jwt:Scouterna:<Team Display Name>' system:serviceaccounts; do
  for v in get create; do
    kubectl auth can-i $v services/sealed-secrets-controller --subresource=proxy \
      -n sealed-secrets --as=probe --as-group="$g" --as-group=system:authenticated
  done
done

# 2. Over the pod network, from a project namespace: both must exit 28 (timeout)
kubectl run seal-probe --restart=Never -n <project-ns> --image=curlimages/curl:latest \
  --command -- sh -c 'for u in http://sealed-secrets-controller.sealed-secrets:8080/v1/cert.pem \
    http://sealed-secrets-controller-metrics.sealed-secrets:8081/metrics; do
    curl -sS -m 5 -o /dev/null "$u"; echo "$u exit=$?"; done'
kubectl -n <project-ns> wait --for=jsonpath='{.status.phase}'=Succeeded pod/seal-probe --timeout=60s
kubectl -n <project-ns> logs seal-probe; kubectl -n <project-ns> delete pod seal-probe

# 3. Infra still gets through: prints the certificate
kubeseal --controller-namespace sealed-secrets --fetch-cert | openssl x509 -noout -fingerprint -sha256
```

4. In Grafana, `up{namespace="sealed-secrets"}` must still be `1`. `0` means the
   policy blocks the scrape.

### Audit logs are actually arriving

The diagnostic setting existing is not the same as events landing — a wrong
workspace, a hit daily cap, or a category that emits nothing all look identical
from the cluster side. Query the workspace, which is the only thing that proves it:

```bash
# `[]`, not `value[]`: az returns the settings as a bare list. `value[]` matches
# nothing and prints an empty result, which reads as "no diagnostic setting" —
# a false negative on the one step that is supposed to prove there is one.
az monitor diagnostic-settings list --resource "$(az aks show -g $CLUSTER_RG -n $CLUSTER --query id -o tsv)" \
  --query "[].{name:name, table:logAnalyticsDestinationType, categories:logs[?enabled].category}" -o json

WORKSPACE_GUID=$(az monitor log-analytics workspace show -g $INFRA_RG -n $LOG_WORKSPACE --query customerId -o tsv)
az monitor log-analytics query --workspace "$WORKSPACE_GUID" \
  --analytics-query "AKSAuditAdmin | summarize events=count(), latest=max(TimeGenerated)" -o table
```

`events` must be non-zero and `latest` within the last few minutes. Anything you
have done with `kubectl` in §11 should appear. Expect a **lag of up to ~15 minutes**
on the first events after the setting is created — an empty result immediately after
§7a is normal, an empty result an hour later is not.

If it stays empty, check the cap has not been hit — a capped workspace reports
healthy and silently drops everything. The control plane answers this directly,
without needing the data plane to be working:

```bash
az monitor log-analytics workspace show -g $INFRA_RG -n $LOG_WORKSPACE \
  --query workspaceCapping.dataIngestionStatus -o tsv   # RespectQuota | ApproachingQuota | OverQuota
```

**Once rows are arriving, set the archive.** The `AKSAuditAdmin` table only exists
after the diagnostic setting has created it, which is why this is here and not in
§5b. 30 days stay interactive; the rest of the year is archived, because an incident
here will surface late and 30 days would usually have expired by then
([decisions.md](decisions.md) entry 9):

```bash
az monitor log-analytics workspace table update -g $INFRA_RG \
  --workspace-name $LOG_WORKSPACE -n AKSAuditAdmin \
  --retention-time 30 --total-retention-time 365

az monitor log-analytics workspace table show -g $INFRA_RG \
  --workspace-name $LOG_WORKSPACE -n AKSAuditAdmin \
  --query '{interactive:retentionInDays, total:totalRetentionInDays}' -o table
```

Do not defer this. Retention is **not retroactive**, so rows that age out before the
archive is set are gone for good — each day skipped on a running cluster is a day of
history quietly lost.

Expect `30` and `365`. A `TableNotFound` error means no audit row has landed yet —
go back to the query above; the table is created by the first event, not by §5b.
Archived rows need a search job or restore to query, not a plain `query` call.

**Then switch on the noise filter.** §5b deployed without it. Without it, an idle
cluster runs into the 1 GB daily cap within days ([decisions.md](decisions.md)
entry 9):

```bash
az deployment group create -g $INFRA_RG -f infra/loganalytics.bicep \
  -p workspaceName=$LOG_WORKSPACE

az monitor log-analytics workspace show -g $INFRA_RG -n $LOG_WORKSPACE \
  --query defaultDataCollectionRuleResourceId -o tsv   # must end in /$LOG_WORKSPACE-transform
```

The proof that it is working is the next day's volume. That should be well under
half a GB:

```bash
az monitor log-analytics query --workspace "$WORKSPACE_GUID" \
  --analytics-query "Usage | where TimeGenerated > ago(3d) and IsBillable | summarize GB=sum(Quantity)/1024 by bin(TimeGenerated, 1d)" -o table
```

**Once rows are arriving, settle one open question:** whether audit records carry
Secret contents. `AKSAuditAdmin` has a `RequestObject` column and this category
logs the `create`/`update` verbs External Secrets uses, so the sealing key and
every project credential may be in the workspace in plaintext.

```bash
az monitor log-analytics query --workspace "$WORKSPACE_GUID" --analytics-query \
  'AKSAuditAdmin
   | where ObjectRef.resource == "secrets" and Verb in ("create","update","patch")
   | project TimeGenerated, Verb, Level, RequestObject
   | take 5' -o json
```

If `RequestObject` is populated with the Secret's `data`, the workspace holds
credentials and its RBAC must match the vault's — record the answer in
[decisions.md](decisions.md) entry 9 either way, and see the mitigation there.
An empty result means only that no Secret has been written since the diagnostic
setting was created; re-run it after §10 has materialised the infra secrets.

### Alerts actually reach Slack

Alertmanager reports healthy whether or not delivery works, and a wrong webhook
fails silently at post time. Prove it end to end rather than inferring it:

```bash
# 1. the webhook secret arrived and is mounted
kubectl -n monitoring get externalsecret alertmanager-slack   # READY True
kubectl -n monitoring exec sts/alertmanager-kps-kube-prometheus-stack-alertmanager -c alertmanager   -- ls /etc/alertmanager/secrets/alertmanager-slack/          # expect: projects-webhook-url  webhook-url

# 2a. Alertmanager resolved the receivers. Use /api/v2/receivers, NOT
#     /api/v2/status: status embeds the config as one escaped YAML string, where
#     the receiver reads `name: slack`, so a JSON-shaped pattern never matches
#     however correct the config is.
kubectl -n monitoring exec sts/alertmanager-kps-kube-prometheus-stack-alertmanager -c alertmanager   -- wget -qO- localhost:9093/api/v2/receivers | grep -oE '"name":"slack(-projects)?"'   # both

# 2b. ...and that receiver is wired to the MOUNTED webhook file. 2a only proves
#     the name exists; a receiver with no slack_configs also answers to it.
kubectl -n monitoring exec sts/alertmanager-kps-kube-prometheus-stack-alertmanager -c alertmanager   -- wget -qO- localhost:9093/api/v2/status   | grep -o 'api_url_file: /etc/alertmanager/secrets/alertmanager-slack/webhook-url'

# 3. delivery works — fire a synthetic alert per channel and watch for them in Slack
kubectl -n monitoring exec sts/alertmanager-kps-kube-prometheus-stack-alertmanager -c alertmanager   -- wget -qO- --post-data='[{"labels":{"alertname":"SlackPipelineTest","severity":"critical"}},{"labels":{"alertname":"SlackProjectPipelineTest","severity":"warning","namespace":"proj-pipeline-test"}}]'      --header='Content-Type: application/json' localhost:9093/api/v2/alerts
```

**The pass criterion is `SlackPipelineTest` in `$SLACK_ALERT_CHANNEL` and
`SlackProjectPipelineTest` in `$SLACK_PROJECT_ALERT_CHANNEL`** — not the absence of
an error from the commands above. A 4xx from Slack is logged and discarded, so check
the container log if nothing arrives:

```bash
kubectl -n monitoring logs sts/alertmanager-kps-kube-prometheus-stack-alertmanager -c alertmanager | grep -i slack
```

The test alert self-resolves once you stop posting it (`send_resolved: true` means
you get a resolved message too, which also confirms the return path).

### The platform-health rules have targets

Five of the eight rules query metrics the committed dashboards already use, so they
are known-good. Three are exceptions, for different reasons. `ArgoCDAppNotSynced` —
ArgoCD ships metrics Services but no ServiceMonitor, so this install adds one.
`VeleroBackupValidationFailing` — `velero_backup_validation_failure_total` is on
no committed dashboard; the Velero board carries only the *restore* equivalent,
`velero_restore_validation_failed_total`. It was confirmed present in the live
TSDB for both schedules instead. `PostgresNoRecentBaseBackup` — the dashboard uses
CNPG's own backup metric, which is always 0 with the Barman plugin; the plugin's
metric was confirmed live instead. A rule with no target never fires and looks
identical to a healthy cluster:

```bash
# expect argocd-metrics UP, and a non-empty result for the metric the rule uses
kubectl -n monitoring get servicemonitor argocd-metrics

# The Prometheus container has no shell and no wget — query it over a port-forward.
kubectl -n monitoring port-forward svc/kps-kube-prometheus-stack-prometheus 9090:9090 &
curl -s 'localhost:9090/api/v1/query?query=argocd_app_info' | head -c 300
kill %1
```

An empty `result` array means the scrape is not working — check the ServiceMonitor
selector still matches ArgoCD's `argocd-metrics` Service labels, which the upstream
manifest owns and can change on an ArgoCD upgrade.

Two of the fourteen rules exist to catch exactly that: `ArgoCDMetricsAbsent` and
`VeleroBackupMetricsAbsent` fire when the metric they depend on has gone missing, so
a broken scrape reports itself instead of looking like a healthy cluster.
`PostgresDown` does the same for the Postgres metrics, because it treats a missing
series as down, and `LokiRulerNotDelivering` for the log-based alerts
([decisions.md entry 35](decisions.md#35-project-exceptions-alert-from-logs-when-they-persist)).

**`PostgresNoRecentBaseBackup` fires on a new install** until the first base backup,
at 02:30. That is correct. Either wait for the night, or take one now with the `Backup`
in [postgres.md](postgres.md#restore-drill--do-this-once-on-a-test-cluster).

**`VeleroBackupMetricsAbsent` will not warn you during the install.** It is
`absent()` with `for: 48h`, so it sits `pending` from the first evaluation and only
fires if no scheduled backup has succeeded 48 hours later
([decisions.md](decisions.md) entry 11). On a fresh cluster, nothing alerts you if
Velero is broken for the first two days. **Check the first 02:00 backup by hand**
the morning after install:

```bash
kubectl -n velero get backups.velero.io -l velero.io/schedule-name=daily-projects \
  -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,ERRORS:.status.errors
# expect PHASE Completed, ERRORS <none>
```

The `-o custom-columns` is required. The Backup CRD has no status columns, so a
plain `get` lists a `FailedValidation` backup exactly like a good one.

`FailedValidation` means the BackupStorageLocation was unavailable when the backup
ran (`kubectl -n velero get backupstoragelocation default`, as above). No backup at
all means the Schedule never fired.

```bash
kubectl -n monitoring port-forward svc/kps-kube-prometheus-stack-prometheus 9090:9090 &
curl -s 'localhost:9090/api/v1/rules' | grep -o '"name":"[A-Za-z]*Absent"'
kill %1
```

Expect both names. If a rule is missing entirely, the PrometheusRule was not picked
up — check it carries `release: kps`.

### Dual-stack DNS

The cluster is dual-stack, so the Traefik LoadBalancer has **both** an IPv4 and an
IPv6 public IP. `*.$HOST` needs an **A** record and an **AAAA** record — publishing
only the A record leaves the cluster reachable over IPv4 only, regardless of the
cluster's IPv6 support.

Grab them separately (order within `.status` is not guaranteed, so select by family
rather than by index):

```bash
LB_IPS=$(kubectl -n traefik get svc traefik \
  -o jsonpath='{.status.loadBalancer.ingress[*].ip}' | tr ' ' '\n')
LB_V4=$(echo "$LB_IPS" | grep -v ':' | head -1)
LB_V6=$(echo "$LB_IPS" | grep ':'    | head -1)
echo "A    *.$HOST -> $LB_V4"
echo "AAAA *.$HOST -> $LB_V6"
```

One wildcard record set covers every infra host, because they all sit under
`$HOST`. It is named **relative to `$DNS_ZONE`**, the delegated zone from §0 —
not relative to `$ZONE`, which for a test install is a reserved suffix with no
zone of its own:

```bash
RECORD="*.${HOST%.$DNS_ZONE}"      # production -> *.infra    test -> *.infra.test
echo "$RECORD"                     # read it before writing to a live zone

az network dns record-set a create -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" --ttl 300
az network dns record-set a add-record -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" \
  --ipv4-address "$LB_V4"

# add-record APPENDS. On a rebuild the LB address changes, so a stale entry can
# survive and half of all clients would reach a dead IP. This must print exactly
# one address, the current one:
az network dns record-set a show -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" \
  --query "ARecords[].ipv4Address" -o tsv

# If anything else is listed, drop it (repeat per stale address):
# az network dns record-set a remove-record -g $INFRA_RG -z $DNS_ZONE \
#   -n "$RECORD" --ipv4-address <stale-ip> --keep-empty-record-set

dig +short A grafana.$HOST @8.8.8.8      # expect $LB_V4
```

**The AAAA record is published further down**, after the IPv6 checks — publishing it before v6 is known good stops every certificate on the cluster from issuing.

Both records must exist before cert-manager can complete HTTP-01 challenges from
IPv6-only validation paths.

> **One delegated zone serves every install.** `$DNS_ZONE` carries one wildcard
> per cluster, so `add-record` is right and anything that rewrites the zone
> wholesale is not. A test install therefore writes into the same zone — and the
> same resource group — as production, which is a deliberate exception to
> "touch nothing without `test` in the name"; removing those records belongs to
> tearing that install down.

> **IPv6 is fixed at cluster creation.** `ipFamilies` in `infra/aks.bicep` is
> immutable — an existing IPv4-only cluster cannot be converted to dual-stack in
> place. If you inherit a single-stack cluster, it must be rebuilt.

> **`externalTrafficPolicy: Local` is REQUIRED for IPv6 to work.** AKS documents
> that on **Azure Linux** node pools (which this cluster uses) "service objects are
> only supported with `externalTrafficPolicy: Local`". With the default `Cluster`,
> the **IPv6 load-balancer health probe fails and the v6 address silently
> blackholes all inbound traffic** — while IPv4 keeps working, so it looks like a
> broken IPv6 feature rather than a misconfiguration. It is set in
> `k8s/infra-manifest/traefik/values.yaml` under `service.spec`; don't remove it.
> Symptom if it regresses: `curl -6` to the LB times out, `ping6` gets 100% loss,
> and LB `DipAvailability` sits around 50% (one frontend healthy, one not).

> **Verify IPv6 BEFORE publishing the AAAA record.** Let's Encrypt *prefers* IPv6
> when an AAAA exists, so if v6 is unreachable the HTTP-01 challenge fails and
> **no certificate on the cluster will issue** — even though IPv4 is perfectly
> healthy. The failure reads as "certs won't issue", not as an IPv6 problem.
>
> This must run **from a host that has working IPv6** — many workstations and
> Azure Cloud Shell do not. Check the host first; if it has no IPv6, run the
> curl over SSH on one that does:
> ```bash
> # 1. Does THIS host have IPv6 at all?
> curl -6 -sS --max-time 10 https://ipv6.icanhazip.com || echo "no IPv6 here — use a host that has it"
>
> # 2. Then test the LB's v6 address (expects 404/301/200 — anything but a timeout).
> #    $LB_V6 comes from the block above; re-run it if this shell is new.
> curl -sS --max-time 10 -o /dev/null -w '%{http_code}\n' "http://[$LB_V6]/"
>
> # From another host, pass the literal address (variables do not cross ssh):
> ssh <ipv6-capable-host> "curl -sS --max-time 10 -o /dev/null -w '%{http_code}\n' 'http://[$LB_V6]/'"
> ```
> An empty `$LB_V6` produces `curl: (3) URL using bad/illegal format or missing
> URL` — that means the assignment block above did not run in this shell (or
> `KUBECONFIG` was not set), not that IPv6 is broken.

**Now publish the AAAA**, with the v6 address confirmed reachable above:

```bash
# Re-derived, not inherited: $RECORD was set in the A block, and the checks above
# assume you may be in a different shell by now. An empty $LB_V6 fails loudly;
# an empty $RECORD would be an az call with no record-set name, against a live zone.
RECORD="*.${HOST%.$DNS_ZONE}"; echo "$RECORD"

az network dns record-set aaaa create -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" --ttl 300
az network dns record-set aaaa add-record -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" \
  --ipv6-address "$LB_V6"

# add-record appends here too — exactly one address, the current one:
az network dns record-set aaaa show -g $INFRA_RG -z $DNS_ZONE -n "$RECORD" \
  --query "AAAARecords[].ipv6Address" -o tsv

# az network dns record-set aaaa remove-record -g $INFRA_RG -z $DNS_ZONE \
#   -n "$RECORD" --ipv6-address <stale-ip> --keep-empty-record-set

dig +short AAAA grafana.$HOST @8.8.8.8   # expect $LB_V6
```

---

## What you can now reach

Once DNS resolves and certificates have issued, the cluster exposes three web
endpoints. Confirm each one before calling the install done:

```bash
for u in grafana headlamp dex; do
  curl -sS --max-time 10 -o /dev/null -w "%{http_code}  https://$u.$HOST\n" "https://$u.$HOST"
done
kubectl get ingress -A          # the authoritative list of what is published
```

| Endpoint | Expected | What it is | Login |
|---|---|---|---|
| `https://grafana.$HOST` | `302` → login | Dashboards, metrics, logs | GitHub OAuth (§2a); break-glass admin in Key Vault |
| `https://headlamp.$HOST` | `200` | Kubernetes UI | GitHub SSO via Dex (§2b) |
| `https://dex.$HOST` | `200` on `/.well-known/openid-configuration` | OIDC provider — not a UI | n/a; it backs Headlamp + `kubectl` |

A `302` from Grafana and `200` from Headlamp mean the ingress, TLS and routing all
work — that is the install-level check. Whether the **login** then succeeds is a
separate, GitHub-side question:

> **Serving correctly but login rejected?** Dex only admits members of the org
> named in `orgs:` in `k8s/infra-manifest/dex/values.yaml` (`Scouterna`). That is
> independent of which org *owns* the OAuth App — an app registered under a
> different org still authenticates you, then Dex rejects you with **"user not in
> required orgs or teams"**. Either join the required org, or point `orgs:` at the
> org your testers actually belong to. Same applies to Grafana's
> `role_attribute_path` team slugs (§2a).

### Register the Dex issuer with the API server

Until this exists, Dex issues valid tokens and the API server rejects every one:
the GitHub login succeeds and **bounces straight back to the login screen**. (A
login that succeeds and shows an *empty* UI is a different fault — that is RBAC,
§8c or Headlamp's own role.)

**This cannot be done earlier.** `az aks jwtauthenticator add` fetches the
issuer's OIDC discovery document and refuses an issuer it cannot reach, so it
needs all three of: Dex running (wave 2, §10), DNS published (above), and a
certificate issued. The preview feature it depends on was enabled in §8b.

`infra/jwtauthenticator/dex.json` carries the claim mappings and holds a `<HOST>`
placeholder. It is the one placeholder `--expect-filled` cannot see — the checker
scans YAML under `k8s/`, and this is JSON under `infra/` — so fill and assert it
by hand:

```bash
# Fill it. Matches both the <HOST> placeholder and an already-filled hostname,
# so this is safe to re-run and safe on a copied tree.
sed -i "s#\"url\": \"https://dex\.[^\"]*\"#\"url\": \"https://dex.$HOST\"#" \
  infra/jwtauthenticator/dex.json

# Then assert. -F: $HOST contains dots, which are regex wildcards unquoted.
grep -qF "\"url\": \"https://dex.$HOST\"" infra/jwtauthenticator/dex.json \
  && echo "issuer OK: https://dex.$HOST" \
  || echo "MISMATCH — currently: $(grep -o 'https://dex\.[^"]*' infra/jwtauthenticator/dex.json)"

# Prove Azure will accept the issuer BEFORE asking Azure for it — this is the
# exact thing it checks, and a local failure here is far easier to read.
curl -sS --max-time 10 -o /dev/null -w '%{http_code}\n' \
  "https://dex.$HOST/.well-known/openid-configuration"     # expect 200

az aks jwtauthenticator add -g $CLUSTER_RG --cluster-name $CLUSTER \
  --name dex --config-file infra/jwtauthenticator/dex.json
# use `update` instead of `add` if one already exists
```

> **Reachable is not the same as correct.** Azure checks that the issuer answers,
> not that it is *this* cluster's Dex. An issuer pointing at some other live Dex
> is accepted happily, and every login then fails token validation — which reads
> as a broken Dex rather than a stale URL.

This maps a Dex token to a cluster identity: the user becomes
`aks:jwt:<github-login>`, and each GitHub team becomes
`aks:jwt:<org>:<Team Display Name>` — the **display name verbatim, spaces
included**, not the slug.

**Assert it landed.** This step leaves no cluster-visible artifact — no pod, no
CR, nothing `kubectl` can show — so a failed one stays invisible until someone
tries to log in, just below:

```bash
az aks jwtauthenticator list -g $CLUSTER_RG --cluster-name $CLUSTER \
  --query "[].name" -o tsv        # expect: dex
```

Empty output means it was never applied. Re-run the `add` above.

Then commit the filled `dex.json`. Nothing reads it from git — `az` took it from
your working tree — but it is the only record of which issuer this cluster was
told to trust, and §9 could not stage it because it was not filled yet:

```bash
git add infra/jwtauthenticator/dex.json
git commit -m "Point the JWTAuthenticator at this cluster's Dex"
```


### Headlamp: log in and actually list something

**The `200` above proves nothing about Headlamp working.** That curl hits `/`,
the static frontend, which serves fine no matter what the backend can do. The
probes are slightly stricter — they hit `/config`, a backend route — but that
still answers 200 when the Kubernetes API is unreachable, because Headlamp
returns an empty cluster list rather than an error (and v0.41.0 exposes no
`/healthz`). Headlamp's ServiceAccount is deliberately **not** `cluster-admin`
(see `k8s/infra-manifest/headlamp/service-rbac.yaml`), so if that role is missing
something the pod stays **Running/Ready**, ArgoCD stays **Synced/Healthy**, and
the only symptom is a UI that shows nothing. Nothing alerts.

So verify by using it, once, by hand:

1. Open `https://headlamp.$HOST` and sign in with GitHub via Dex.
2. **List resources** — open a namespace and view its Pods, then open one Pod.
3. Confirm you see the namespaces your team's RBAC grants, and no others.

**Three different faults all read as "SSO is broken" — the symptom tells them
apart, so identify it before digging:**

| Symptom | Cause | Where |
|---|---|---|
| Login **bounces back to the login screen** | API server does not trust Dex's token | **§11** — assert the JWTAuthenticator exists |
| GitHub rejects you at Dex ("user not in required orgs or teams") | org/team gate | §2b, `orgs:` in dex values |
| Login **succeeds, UI shows nothing** | RBAC | §8c group string, or Headlamp's own role below |

The bounce-back case is the easiest to misread as a permissions problem, because
the login itself works. Check §11 first — it leaves no cluster-visible artifact,
so it is also the easiest step to have skipped:

```bash
az aks jwtauthenticator list -g $CLUSTER_RG --cluster-name $CLUSTER --query "[].name" -o tsv
```

If you are **in** but the UI is blank or errors, then it is RBAC — check the
backend rather than the frontend:

```bash
kubectl logs -n headlamp deploy/headlamp --tail=50 | grep -i -E 'forbidden|error'
kubectl auth can-i --list --as=system:serviceaccount:headlamp:headlamp | head
```

`forbidden` in the logs names the missing verb/resource — add exactly that rule
to the `headlamp-discovery` ClusterRole and commit. Do **not** reach for
`cluster-admin`: that is what this design removed, and it would put a full
cluster-admin token in an internet-facing pod.

### Confirm the group string §8c guessed

That first Headlamp login is the first real token Dex has issued, so it is the
first chance to check the group string bound to `cluster-admin` in §8c. Dex logs
the groups it actually emitted:

```bash
kubectl -n dex logs deploy/dex | grep -i "login successful" | tail -1
```

Prefix each group with `aks:jwt:` to get the RBAC string, and compare against
what was bound:

```bash
kubectl get clusterrolebinding webservices-infra-admin -o jsonpath='{.subjects}'
```

They must match **exactly** — display name, not slug, spaces included. If they
differ, delete the binding and recreate it with the string from the log. The
symptom of a mismatch is not an error: an infra-team member logs in successfully
and sees nothing.

### Verify the developer kubeconfig

The shared kubeconfig written in §8c could not be tested there — Dex did not
exist. Now it does, and DNS resolves:

```bash
kubectl --kubeconfig k8s/access/oidc-kubeconfig get nodes
```

This prints a URL to open for GitHub login the first time (the kubeconfig sets
`--skip-open-browser`). Success proves the whole developer path: Dex issues the
token, the API server's JWTAuthenticator accepts its audience, and RBAC grants
the access. `Unauthorized` here usually means `kubectl` is missing from the
JWTAuthenticator's `audiences` (§11) — run `kubectl oidc-login clean` after
fixing it, to drop the cached rejected token.

There is deliberately **no ArgoCD endpoint** — see the next section.

## 12. Retire the admin kubeconfig

`.kube-webservices` (§7b) is the **cluster admin credential** — a static
certificate that bypasses Dex, ignores RBAC, and cannot be revoked short of
rotating the cluster's CA. It exists only to bootstrap a cluster that has no
working SSO yet. Once Dex does work, it is pure liability, so delete it:

```bash
# Prove SSO works BEFORE deleting the fallback — this must print nodes.
kubectl --kubeconfig k8s/access/oidc-kubeconfig get nodes

# Only then:
unset KUBECONFIG
rm -f .kube-webservices
```

> **Deleting the file does not remove the capability, and on this cluster it
> cannot be removed.** `disableLocalAccounts` is the property that would, and AKS
> only accepts it on an Entra-integrated cluster — which this one deliberately is
> not, because developers authenticate as their GitHub identity. So anyone with
> the Azure rights to run the §7b command can re-mint this credential at any time.
>
> That makes the **Azure role assignments the actual control**, not an
> afterthought: `Azure Kubernetes Service Cluster Admin Role` (and `Contributor`
> on the cluster RG) should go to as few people as possible, PIM-eligible rather
> than standing. See [cluster-access.md](cluster-access.md) for the full reasoning
> and what use of the certificate does and does not leave behind.

From here on, use the shared OIDC kubeconfig — your own GitHub identity, subject
to the RBAC from §8c:

```bash
export KUBECONFIG=$PWD/k8s/access/oidc-kubeconfig
kubectl get applications -n argocd
```

> **Do not delete it earlier.** Steps 9–11 and Troubleshooting below run against
> a cluster that may not be healthy yet, and some of that debugging is exactly
> what you would need if Dex itself were broken. Admin is the fallback for that
> case, so it has to outlive the checks that prove SSO works.

`.kube-*` is gitignored, so it was never committed; deleting it removes the copy
on your workstation. Anyone with the file has full cluster control regardless of
GitHub org membership, team, or RBAC. The file goes; the capability behind it
stays, which is why the Azure rights above are the thing to keep short.

> **Deleting is not revocation.** The certificate stays valid whether or not a
> copy of it exists, and it cannot be disabled on this cluster. Only rotating the
> cluster CA (`az aks rotate-certs`, disruptive) invalidates it, so treat a leaked
> `.kube-webservices` as a reason to rotate rather than merely to delete.

## ArgoCD access — pure GitOps, no exposed GUI

ArgoCD is operated **declaratively**: all config is in Git, changes happen by
commit → auto-sync. There is deliberately **no ArgoCD ingress and no GUI login** —
smaller attack surface, matches the "everything in Git" model.

- **Observe, refresh and sync** with `kubectl` against the `Application` CRs — no
  ArgoCD login, no port-forward, and the action is attributable to you rather
  than to the shared `admin`. See **[argocd.md](argocd.md)** for the full
  lathund; the short version:
  ```bash
  kubectl get app -n argocd                                    # state of everything
  kubectl annotate app -n argocd <app> \
    argocd.argoproj.io/refresh=hard --overwrite                # re-read Git now
  # sync — syncOptions must be carried over explicitly, see argocd.md
  OPTS=$(kubectl get app -n argocd <app> -o jsonpath='{.spec.syncPolicy.syncOptions}')
  kubectl patch app -n argocd <app> --type merge \
    -p '{"operation":{"initiatedBy":{"username":"'"$USER"'"},"sync":{"syncOptions":'"${OPTS:-[]}"'}}}'
  ```
- **Debug** a stuck sync via a temporary
  `kubectl -n argocd port-forward svc/argocd-server 8080:443`, logging in with the
  break-glass admin (`kubectl -n argocd get secret argocd-initial-admin-secret
  -o jsonpath='{.data.password}' | base64 -d`). Not for daily use — the kubectl
  path above needs no shared credential.

**Projects see their own sync status without any of this** — a Role in `argocd`
scoped to their own Applications, described in
[onboarding.md](onboarding.md#d-see-your-own-argocd-sync-status-optional) and
[decisions.md entry 14](decisions.md#14-projects-read-their-own-argocd-status-via-kubernetes-rbac-not-an-argocd-ui).

If a shared dashboard is ever wanted anyway, expose `argocd-server` via Traefik
and point ArgoCD's `oidc.config` at the **standalone Dex this cluster already
runs** (§2b) — not ArgoCD's bundled Dex, which would be a second identity
provider for the same GitHub org. Note that until then, `argocd-rbac-cm` is empty
and the break-glass `admin` is unrestricted: exposing the UI without first
setting a default policy of `role:''` would be a real escalation, not a small
one. One more reason it is not for daily use.

> **A sync overwrites hand edits.** An app left on manual sync (no `automated:`)
> lets a project change the release in the cluster and keeps that drift — but the
> next sync reapplies Git wholesale and discards it. Capture the live state with
> `helm get values <release> -n <namespace>` and fold it into the values file
> *before* syncing. This is the handover step in
> [onboarding.md](onboarding.md) §C.

**Other infra UIs:** Headlamp uses **GitHub SSO via Dex** (§2b) — a developer logs
in as their GitHub identity and sees only the namespaces their RBAC allows; the
same Dex client also issues `kubectl` credentials. There are no ServiceAccount
tokens to hand out (AKS caps them at 24h, which is why this model was adopted).
See [onboarding.md](onboarding.md) section B. Grafana uses its own **GitHub
OAuth** app (§2a).

---

## Troubleshooting (from real bring-ups)

- **Unfilled placeholder = stalled bring-up.** If apps don't reach
  `Synced`/`Healthy`, first check every §9 placeholder was filled, in the right
  file, with the right value — every file §9 lists. It's easy to fill the client-ids
  and miss the `vaultUrl` in `clustersecretstore.yaml`:
  ```bash
  scripts/check-placeholders.sh --expect-filled            # your working tree
  scripts/check-placeholders.sh --expect-filled origin/main  # what ArgoCD reads
  ```
- **Store `Ready` but ExternalSecrets `SecretSyncedError`.** A misleading symptom:
  the `ClusterSecretStore` can report `Ready`/`store validated` while still
  pointing at a placeholder vault — Workload-Identity validation doesn't do a live
  fetch — so the `ExternalSecret`s fail with `SecretSyncedError` ("could not get
  secret data from provider") even though the store looks healthy. Check it:
  ```bash
  kubectl get clustersecretstore azure-kv -o jsonpath='{.spec.provider.azurekv.vaultUrl}{"\n"}'
  kubectl get externalsecrets -A     # READY should become True once the URL is real
  ```
  After correcting a value, commit + push, then let ArgoCD re-sync (or
  `kubectl -n external-secrets rollout restart deploy/external-secrets` to force
  ESO to re-evaluate the store immediately).
- **Public repo needs no credential.** For a *private* repo, register an ArgoCD
  repository credential whose `url` scheme **matches** the Application `repoURL`
  (an `https://` repoURL needs an HTTPS/token credential, not an SSH deploy key),
  else `authentication required: Repository not found`.
- **Expected non-"Synced/Healthy" that are fine:** `cloudnative-pg` shows
  `Degraded` when no Postgres `Cluster` CRs exist yet (operator idle);
  `cert-manager`, `thanos`, `external-secrets-config` can sit `OutOfSync/Healthy`
  on benign Helm/CRD field drift. Pods are Running.
- **CRD name clash:** both Velero and CloudNativePG define a `backups` CRD — use
  the fully-qualified `backups.velero.io` / `backups.postgresql.cnpg.io`.
