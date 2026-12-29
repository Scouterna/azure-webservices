# Decisions

Choices that shape this cluster, why they were made, and what was rejected. The
point of the "rejected" column is to stop settled questions being reopened every
few months — if an entry says **settled**, it is not a to-do.

Add an entry when a choice is made that a later reader would otherwise mistake for
an oversight. Amend an entry when the reasoning changes; mark it **superseded** and
say why rather than deleting it.

| # | Decision | Status |
|---|---|---|
| [1](#1-developers-authenticate-as-their-github-identity) | Developers authenticate as their GitHub identity, not Entra | settled |
| [2](#2-the-static-cluster-admin-certificate-stays) | The static cluster-admin certificate stays | settled, follows from 1 |
| [3](#3-project-namespaces-enforce-baseline-not-restricted) | Project namespaces enforce `baseline`, not `restricted` | current, revisitable |
| [4](#4-pod-security-enforce-version-is-pinned) | Pod Security `enforce-version` is pinned | current |
| [5](#5-imds-egress-is-denied-with-a-deny-rule-not-an-allow-list) | IMDS egress denied with a deny rule, not an allow-list | current |
| [6](#6-external-secrets-write-access-is-not-in-admin-and-the-store-is-scoped) | ESO write access is not in `admin`; the store is scoped | current |
| [7](#7-the-vault-has-no-per-key-scoping) | The vault has no per-key scoping | accepted limit |
| [8](#8-a-namespace-is-a-security-boundary-the-appproject-is-not-the-only-one) | A namespace is a security boundary; the AppProject bounds only GitOps | current |
| [9](#9-audit-logging-is-kube-audit-admin-only-capped-and-off-cluster) | Audit logging is `kube-audit-admin` only, capped, and off-cluster | current |
| [10](#10-the-template-declares-the-outbound-ip-counts) | The template declares the outbound IP counts | current |
| [11](#11-alerts-go-to-slack-and-info-level-is-dropped) | Alerts go to Slack, and info-level is dropped | current |
| [12](#12-gitops-is-argocd-not-flux) | GitOps is ArgoCD, not Flux | settled |
| [13](#13-the-default-appproject-is-emptied) | The `default` AppProject is emptied | current |
| [14](#14-projects-read-their-own-argocd-status-via-kubernetes-rbac-not-an-argocd-ui) | Projects read their own ArgoCD status via RBAC, not an ArgoCD UI | current |
| [15](#15-the-node-pool-is-pinned-to-one-availability-zone) | The node pool is pinned to one availability zone | current |
| [16](#16-node-image-upgrades-stay-automatic-and-the-shared-postgres-has-no-pdb) | Node-image upgrades stay automatic; the shared Postgres has no PDB | current |
| [17](#17-the-telemetry-store-is-named-for-its-job-and-minio-is-reserved) | The telemetry store is named for its job, and "MinIO" is reserved | current |
| [18](#18-persistent-state-has-four-tiers-and-a-disk-is-the-last-one) | Persistent state has four tiers, and a disk is the last one | current |
| [19](#19-metric-retention-is-sized-from-a-measured-rate-and-0-is-not-unlimited) | Metric retention is sized from a measured rate, and `0` is not unlimited | current |
| [20](#20-a-test-cluster-that-outlives-its-install-gets-its-own-durable-resources) | A test cluster that outlives its install gets its own durable resources | current |
| [21](#21-a-project-may-commit-its-own-sealedsecrets-plain-secret-stays-out) | A project may commit its own `SealedSecret`s; plain `Secret` stays out | current |
| [22](#22-reserved-hostnames-are-enforced-at-admission) | Reserved hostnames are enforced at admission | current, amends 8 |
| [23](#23-the-files-shared-account-key-is-kept-out-of-tenant-namespaces) | The `files-shared` account key is kept out of tenant namespaces | current |
| [24](#24-the-shared-postgres-runs-on-premium-ssd-v2-everything-else-stays-on-standard-ssd) | The shared Postgres runs on Premium SSD v2; everything else stays on Standard SSD | current |
| [25](#25-dashboards-read-old-data-from-the-bucket-not-from-prometheus) | Dashboards read old data from the bucket, not from Prometheus | current |
| [26](#26-a-private-project-repo-is-read-with-a-per-repo-deploy-key) | A private project repo is read with a per-repo deploy key | current |
| [27](#27-dev-environments-may-follow-a-moving-image-tag-through-argocd-image-updater) | Dev environments may follow a moving image tag through ArgoCD Image Updater | current |
| [28](#28-onboarding-needs-no-azure-account-shared-project-credentials-are-sealed) | Onboarding needs no Azure account: shared project credentials are sealed | current |
| [29](#29-a-project-ships-its-dashboards-from-its-own-repo-into-a-folder-named-for-its-namespace) | A project ships its dashboards from its own repo, into a folder named for its namespace | current |
| [30](#30-files-shared-volumes-are-backed-up-by-file-copy) | `files-shared` volumes are backed up by file copy | current, amends 23 |
| [31](#31-commit-titles-are-conventional-commits-checked-on-the-pr-title) | Commit titles are Conventional Commits, checked on the PR title | current |
| [32](#32-dev-and-staging-may-run-on-one-spot-node-and-wait-out-an-eviction) | Dev and staging may run on one spot node, and wait out an eviction | current, first version |
| [33](#33-prometheus-scrapes-the-control-plane-with-its-own-rotating-token-not-a-token-secret) | Prometheus scrapes the control plane with its own rotating token, not a token Secret | current |
| [34](#34-the-sealing-certificate-is-published-and-only-infra-reaches-the-controller) | The sealing certificate is published, and only infra reaches the controller | current |
| [35](#35-project-exceptions-alert-from-logs-when-they-persist) | Project exceptions alert from logs, when they persist | current, first version |
| [36](#36-a-project-routes-its-own-alerts-the-platform-channel-is-for-the-platform) | A project routes its own alerts; the platform channel is for the platform | current, first version |

---

## 1. Developers authenticate as their GitHub identity

**Settled.** Dex federates to GitHub, and the API server trusts Dex through a
JWTAuthenticator. A developer *is* their GitHub login; a team is a GitHub team.
There are no ServiceAccount tokens to distribute.

**Why.** Project developers are volunteers. Most are not in Scouterna's Entra
tenant and should not have to be, and GitHub is where they already are. It also
keeps RBAC portable: bindings name GitHub teams rather than tenant-specific object
IDs.

**Rejected: managed Entra integration (`aadProfile`) with Azure RBAC.** It would
require every developer to exist as a user or guest in the tenant, and would tie
RBAC to Entra object IDs against the portability goal. Secondary objections:
enabling it cannot be undone on an existing cluster, and its interaction with the
JWTAuthenticator is untested. **This is not pending a test** — the identity model
is the reason, and a test cannot change it.

**Cost, accepted.** The JWTAuthenticator is an AKS preview feature applied
out-of-band with `az` ([install.md](install.md) §11), so the developer path depends
on a preview capability. Revocation is removing someone from the GitHub team, which
takes effect on their next login; an already-issued token stays valid until it
expires (`idTokens: 24h`).

See [cluster-access.md](cluster-access.md).

## 2. The static cluster-admin certificate stays

**Settled, as a consequence of 1.** `az aks get-credentials --admin` remains
available. [install.md](install.md) §12 deletes the file after bootstrap, but the
capability cannot be removed.

**Why.** `disableLocalAccounts` is the property that would remove it, and AKS
rejects it on a cluster without Entra integration — in ARM preflight, not at the
Bicep type level: *"Since kubernetes version 1.25, disableLocalAccounts can only be
set on Azure AD integration enabled cluster."* Confirmed 2026-07-21 and again
2026-08-18 against API `2026-03-01` on Kubernetes 1.36. Entra is ruled out by 1, so
the precondition is permanently unavailable.

**Superseded: setting `disableLocalAccounts: true` in Bicep.** Attempted, and
reverted — it fails preflight, which would have broken the `nodeCount`
bump-and-redeploy workflow on first use. Worth recording *why* it looked fine: the
property is valid, so `bicep build` accepted it and a CI check confirmed it reached
the resource. Both verify the type system; the constraint lives in AKS preflight.
`az deployment group validate` is the check that catches this class.

**The control instead.** The Azure rights permitting `az aks get-credentials
--admin` are the only route to cluster-admin outside SSO, so they are the real
mitigation: `Azure Kubernetes Service Cluster Admin Role` and RG `Contributor` to
as few people as possible, PIM-eligible rather than standing.

## 3. Project namespaces enforce `baseline`, not `restricted`

**Current, deliberately revisitable.** Both namespace templates set
`pod-security.kubernetes.io/enforce: baseline`, with `restricted` as `warn` and
`audit`.

**Why.** `baseline` rejects the class of pod that reaches the node — privileged,
host namespaces, `hostPath`, `hostPort`, added capabilities — which is what makes
namespace `admin` safe on a single-node cluster. `restricted` additionally forbids
running as root in the container, which breaks a large share of upstream images
without closing anything `baseline` leaves open.

**Rejected for now: `enforce: restricted`.** Setting it as `warn`/`audit` shows
projects what a tightening would require while nothing breaks, which is the path to
adopting it later. Tightening is a real option, not a formality — it just needs the
warnings to be clean first.

**Not available: a cluster-wide default.** A managed AKS cluster does not accept an
`--admission-control-config-file`, so an unlabelled namespace cannot be made to
default to `restricted`. The labels are the whole mechanism, which is why CI asserts
they are present.

See [security.md](security.md) §2.

## 4. Pod Security `enforce-version` is pinned

**Current.** Project namespaces pin `enforce-version` to the cluster's minor
(`v1.36`); `warn` and `audit` are deliberately left unpinned.

**Why.** Admission behaviour should not change under running workloads because the
control plane moved — the same "pin everything, upgrade deliberately" rule the rest
of the platform follows. Leaving `warn`/`audit` unpinned means the newer level's
findings are visible before it is enforced.

**Cost, accepted.** The pin does not follow an AKS upgrade: after moving to 1.37 the
namespaces still enforce 1.36 semantics, silently. Bumping it is a separate commit
after the cluster upgrade — recorded under AKS upgrades in
[maintenance.md](maintenance.md).

**Rejected: `enforce-version: latest`.** It tracks the control plane, which is the
thing the pin exists to prevent. CI rejects it, because it is a valid PSA value and
would otherwise pass unnoticed.

## 5. IMDS egress is denied with a deny rule, not an allow-list

**Current.** A `CiliumClusterwideNetworkPolicy` denies egress to
`169.254.169.254/32` from every namespace except `kube-system`, with
`enableDefaultDeny: {egress: false, ingress: false}`.

**Why a deny rule.** In Cilium, an endpoint selected by any *allow* egress rule
flips to default-deny egress. A cluster-wide allow-list would have to enumerate
every legitimate destination of every pod, and one omission is an outage. A deny
rule cannot break traffic it does not mention.

**Why `NotIn [kube-system]`** rather than naming project namespaces: a namespace
created later is denied by default, so a new infra component that needs the node
identity fails visibly at deploy time instead of a new project quietly inheriting
the escalation path.

**Not done: a default-deny NetworkPolicy baseline.** Pod-to-pod traffic is still
unrestricted. Projects *may* ship their own `NetworkPolicy` (their AppProject
whitelists the kind); a platform-wide baseline needs a real project to test
against. Also not covered: the WireServer at `168.63.129.16`, which serves platform
DNS and health probes and so needs its own analysis.

See [security.md](security.md) §1.

## 6. External Secrets write access is not in `admin`, and the store is scoped

**Current.** `rbac.aggregateToAdmin` and `rbac.aggregateToEdit` are false, so the
operator's write permissions are not folded into the built-in roles. The
`ClusterSecretStore` carries `spec.conditions` naming the six infra namespaces that
use it, plus a `scouterna.se/keyvault-access: "true"` selector for project
namespaces.

**Why both.** The RBAC half is load-bearing: project namespaces must remain
eligible for the store, because a project with a database reads its password from
the vault, so scoping alone would not have closed the path. Turning off the
aggregation removes the capability instead of narrowing where it applies.

`rbac.aggregateToView` stays **on**: read-only access lets a developer see whether
their own secret synced, exposing the key name but never the value.

**Worth knowing before re-enabling either flag.** The aggregated role covered 23
resources, not just `externalsecrets` — including `PushSecret`/`ClusterPushSecret`,
which write *into* the vault, and the generator kinds, one of which (`Webhook`)
makes the controller issue an arbitrary HTTP request and capture the response into
a Secret. `aggregateToView` is the flag for granting read.

See [security.md](security.md) §3.

## 7. The vault has no per-key scoping

**Accepted limit.** Membership of the store's `conditions` grants read access to
the *whole* vault. The limit is which namespaces may use the store, not which keys
they may read.

**Why accepted.** Real per-project scoping needs a separate managed identity per
project, Azure RBAC assigned at **secret** scope, and a `SecretStore` per project to
use it — per-project Azure work on every onboarding. Not justified while the
projects are few and infra-run.

**What follows.** Treat presence in `conditions` as "trusted with every secret in
the vault", keep the vault's own role assignments minimal, and put only what a
namespace needs into it. Revisit when the first project the infra group does not run
needs vault access.

## 8. A namespace is a security boundary; the AppProject is not the only one

**Current.** With `baseline` Pod Security and the IMDS deny in place, a project
namespace is a boundary rather than a convenience.

**Why this needs stating.** The AppProject whitelist is labelled the security
boundary, and for the GitOps path it is one. But the platform deliberately allows
projects to deploy **by hand** with `kubectl`, which never passes through ArgoCD —
so for that route the boundary is Kubernetes RBAC plus Pod Security, and the two do
not match exactly. `admin` permits `RoleBinding`, `Role`, `ServiceAccount` and
`Secret` in its own namespaces even though the AppProject excludes them.

**What follows.** The excluded-kinds table in [onboarding.md](onboarding.md) is a
statement of ownership, not purely a technical fence: creating those by hand is out
of bounds and gets reverted. Closing *that* gap technically would need a
`ValidatingAdmissionPolicy`, and none is deployed for those kinds — for a
`RoleBinding` or `Secret` created by hand, RBAC plus review is still the boundary.
One `ValidatingAdmissionPolicy` **is** now deployed, for a narrower and
higher-severity gap: reserving the infra hostnames (entry 22).

## 9. Audit logging is `kube-audit-admin` only, capped, and off-cluster

**Current.** A diagnostic setting on the cluster ships the `kube-audit-admin`
category to a Log Analytics workspace in the durable infra RG, capped at 1 GB/day
with 30-day retention. A workspace transformation drops platform lease renewals
before they count against the cap.

**Why off-cluster, in the durable RG.** An audit log exists to answer "what
happened", including when what happened is the cluster being destroyed. Storing it
inside the cluster, or in the cluster's own resource group, means the one event
you most need it for takes it with it.

**Why `kube-audit-admin` and not `kube-audit`.** `kube-audit-admin` drops
non-mutating reads. `kube-audit` is the full firehose — several GB/day on an idle
cluster — which on a metered workspace is the entire budget.

Be clear about what that costs, because it is not merely noise: **reads are not
recorded.** `kubectl get secrets -A -o yaml` — which retrieves the Sealed Secrets
sealing key and every project credential — is a `get`/`list`, so it leaves no
trace. Nor does a developer probing across a namespace boundary, whose 403s are
also reads. So this records **who changed what**, and not who read what, nor who
shelled into a pod (below). Recovering the read side means auditing Key Vault, not
raising this category — see "What this does not give".

**Shells and port-forwards are reads too.** `kubectl` 1.31 and later opens `exec`,
`attach` and `portforward` over WebSockets. A WebSocket starts as an HTTP GET, so
the API server audits these as `get`, and this category drops them. Older `kubectl`
used SPDY over a POST, which is a `create` and was recorded; this entry used to say
so. Checked on 2026-12-08: 30 days of `AKSAuditAdmin` held no `exec`, `attach` or
`portforward` row at all, although port-forwards had been run that morning.
`TokenRequest` is still a `create` and is still recorded. AKS does not let us set
the audit policy, so the only way to get these back is the `kube-audit` firehose
rejected above. **Revisit if** AKS offers a custom audit policy: one rule logging
`get` on `pods/exec`, `pods/attach` and `pods/portforward` would restore this at
almost no volume.

**Why not `guard`.** That category audits managed **Entra ID** authentication and
Azure RBAC decisions. This cluster deliberately uses neither (decision 1), so it
would emit nothing. Worth stating because `guard` is the standard recommendation
and appears in most AKS hardening guides — it is simply not applicable here.

**The cap loses data, deliberately.** At 1 GB/day, ingestion **stops** for the rest
of the UTC day once the cap is hit, and the workspace keeps reporting healthy. That
is an audit gap precisely when something is generating unusual API traffic — the
moment you would most want the log. The alternative is an uncapped metered resource
on a cluster with no spend alerting, which for a volunteer-run NGO is the worse
failure. Raise `dailyQuotaGb` if that judgement is wrong; the trade is explicit
rather than hidden.

**It is also cheap to abuse, and that needs no Azure rights.** A developer with
`admin` in one namespace can loop a mutating call — every request is logged — and
fill 1 GB in minutes, after which everything they do is unrecorded until the UTC
day rolls over. The flood itself is visible in the rows ingested before the cap,
but only to someone looking. The Azure-side cap alert below is what makes it
noticed rather than merely recorded.

**Lease renewals are dropped at ingestion, not paid for.** The 1 GB/day guess
turned out wrong in practice: an idle cluster ingested 0.97 GB/day on its first
full day and 1.10 GB/day two weeks later, and the cap first cut ingestion on
2026-10-04. About 60% of it was leader-election `update`s on `leases` — `aksService`
(the managed control plane) alone renews ~3 per second, and every operator with
leader election adds ~40k a day. They record nothing an investigation needs.

`loganalytics.bicep` therefore carries a workspace transformation DCR that drops a
row only when all of these hold: verb `update`, resource `leases`, the lease in a
platform namespace (`kube-system`, `kube-node-lease`, `argocd`, `cnpg-system`,
`postgres`), and the caller `aksService` or `system:*`. The namespace condition is
what keeps this from becoming a hiding place: a tenant can write leases only in its
own namespace, and a human identity (`aks:jwt:*`, `masterclient`) is never
`system:*`. Lease `create`/`delete` stays, as does everything else. Measured on a
real day: 877 MB → 355 MB.

- **Why not raise the cap.** It doubles a recurring bill to store noise, and the
  noise grows with every operator added.
- **Why not drop all `leases`.** A tenant's own leases are in its namespace and
  stay recorded, so the flood case above still lands before the cap.
- **What it costs.** The daily cap counts data *after* the transformation, which
  is the point. Azure bills a processing charge on whatever is dropped beyond 50%
  of incoming — about 10% of a GB a day here, i.e. cents a month.
- **A new platform namespace** with a leader-elected operator is *not* covered until
  it is added to the list. Its renewals are logged and cost money, which is the
  safe failure.
- **The rule needs the table, presumably.** Like the archive setting below, the DCR
  targets `AKSAuditAdmin`, which does not exist until the diagnostic setting has
  created it. Whether Azure rejects the rule before then has not been tested, so a
  first install deploys with `filterAuditNoise=false` and re-runs in
  [install.md](install.md) §11. The default is `true` on purpose: a redeploy that
  omits the link would silently unhook the filter.

**Revisit if** the filtered volume climbs back towards the cap. That is an alert on
`audit-ingestion-capped` again, and the answer is a fresh look at what dominates —
not reflexively a bigger cap.

**30 days interactive, one year archived.** Log Analytics includes 31 days of
interactive retention at no extra cost, so 30 is the longest queryable window with
no per-GB-month charge. Beyond that the rows move to **archive** for a total of 365
days: an incident here will surface incidentally and late (see below), and archive
storage is a fraction of ingestion cost, so a year of recoverable history is cheap
insurance. Searching the archive needs a search job or restore rather than a plain
query — slower, but it exists.

This is applied as a step in [install.md](install.md) §11 rather than in
`loganalytics.bicep`, because the resource-specific `AKSAuditAdmin` table does not
exist until the cluster's diagnostic setting has created it — and §5b runs before
the cluster does. It could move into Bicep if the table turns out to be
pre-configurable; nobody has established that.

**Retention is not retroactive, which makes that step matter more than it looks.**
Raising retention later does not recover rows that have already aged out — they are
gone. So the §11 step is not tidying-up to be done eventually: every day it is
deferred on a running cluster silently spends a day of history the archive was
supposed to keep. On a rebuild it is durable, since the workspace outlives the
cluster and the table setting persists with it.

**What this does not give.** Attribution for the local admin certificate is still
Azure-side only — requests arrive as `masterclient` whatever the audit log records
(see [cluster-access.md](cluster-access.md)).

**Key Vault reads are audited in the same workspace.** Because this category
cannot record Kubernetes reads, the vault records its own: `infra/keyvault.bicep` carries a
diagnostic setting that ships `AuditEvent` to this workspace's `AZKVAuditLogs` table.
That records who read which secret from the cluster's root of trust, and with which
API version. The second part is what Microsoft's API-retirement notices ask you to
find. The volume is negligible, because External Secrets refreshes every 24h. The
parameter is optional only because a first install creates the vault (§3) before
the workspace (§5b).

**Alerting for this workspace is Azure-side.**
In-cluster alerting now exists (entry 11), but this workspace never depended on it
and still should not — these rules must fire when the cluster is the problem:
`infra/alerts.bicep` carries an action group with an email receiver and three
rules, deployed outside the cluster so they still fire when the cluster is the
problem.

- **`audit-diagnostic-setting-deleted`** and **`audit-workspace-deleted`** —
  Activity Log alerts on `Microsoft.Insights/diagnosticSettings/delete` and
  `Microsoft.OperationalInsights/workspaces/delete`. This is the tamper case:
  deleting either stops collection silently, and the Activity Log is the only place
  it is recorded. Scoped to the subscription, because the point is to catch a delete
  wherever it happens.

  **Why two rules and not one.** A subscription-scope alert with
  `category: Administrative` is rejected unless it carries an additional
  *top-level* condition, and `operationName` only counts there as a plain
  `equals` — it cannot match a list. A nested `anyOf` of two operations fails
  deploy with `UnsupportedCondition`; hoisting it to a top-level `containsAny`
  fails with `ConditionFieldIsNull`, because the provider reads `equals` and
  finds nothing. One rule per operation is the shape Azure accepts. **Neither
  failure is caught by `az deployment group validate`, which reports Succeeded
  for both broken shapes** — only a real deploy tells you.
- **`audit-ingestion-capped`** — a log query rule on `_LogOperation`, firing when the
  daily cap stops ingestion. Without it the cap is invisible: the workspace keeps
  reporting healthy while dropping everything, which is what makes the cap abusable
  rather than merely inconvenient.

**Cost, stated precisely rather than as "free".** The action group and the Activity
Log alert cost nothing. The cap rule is an Azure Monitor **log** alert and is billed
per rule per month — small, but not zero. If that is unwanted, delete the rule and
rely on the quarterly `dataIngestionStatus` check in
[maintenance.md](maintenance.md) instead; the trade is detection latency measured in
months rather than minutes.

**The workspace may contain secret material, and is treated as though it does.**
`AKSAuditAdmin` has `RequestObject` and `ResponseObject` columns — "Kubernetes API
object from the request in object format" — and a `Level` column whose values
include `RequestResponse`. This category records `create`, `update` and `patch`,
which are exactly the verbs External Secrets uses to materialise a Secret. If AKS
populates those columns for `secrets`, then the Sealed Secrets private key, the
telemetry store's root credentials and every project's PostgreSQL password are in
this workspace in plaintext — base64 is an encoding, not encryption — and read
access to it is equivalent to read access to every secret in the cluster.

**Whether it actually does is unverified**, and deliberately recorded as open
rather than assumed either way. The columns and the audit level are documented;
what AKS's managed audit policy emits for `secrets` on this cluster is not, and
there is no workspace yet to query. Settle it once §5b has run:

```kusto
AKSAuditAdmin
| where ObjectRef.resource == "secrets" and Verb in ("create","update","patch")
| project TimeGenerated, Verb, ObjectRef, Level, RequestObject
| take 5
```

If `RequestObject` carries the Secret's `data`, either drop it at ingestion with a
workspace transformation — `AKSAuditAdmin` supports DCR transformations, so the
column can be redacted for `ObjectRef.resource == "secrets"` before it is
stored — or accept it and say so here, in which case the workspace is a
secret-tier resource and its RBAC has to match the vault's. Amend this entry with
the answer rather than leaving the question implicit.

**Reading the audit log is a separate grant.** `enableLogAccessUsingOnlyResourcePermissions`
is `false`, so querying requires a role on the workspace itself — not merely `Reader`
on the cluster. That matters because the same Azure rights that mint the admin
certificate would otherwise also read the record of what it did — and, given the
paragraph above, possibly the secrets themselves. Until the query settles that,
this setting is load-bearing rather than merely conservative, and should not be
relaxed to `true` for query convenience.

Follow that through when granting access: **treat read on this workspace as read on
every secret in the cluster**, and hand it out on that basis — the same bar as a
role on the Key Vault, not the bar for a monitoring dashboard. A year of archived
rows widens that, not narrows it.

**Why a year and not 30 days.** With no detection in place, an incident will
surface incidentally — a project reports something odd, a bill looks wrong, a
credential turns up somewhere — which is routinely months, not weeks. A 30-day
window would mean that in the most likely timeline the answer to "who did this" had
already been deleted, while the control still read as present. It would also be
shorter than the 90-day Azure Activity Log it exists to be correlated with. The
archive closes both gaps for a small fraction of the ingestion cost.

**This workspace is audit-dedicated.** Anything else pointed at it — Defender for
Containers especially — would compete for the same 1 GB and could blind the audit
log as a side effect of adding a security control. Give it its own workspace or
recalculate the cap first.

## 10. The template declares the outbound IP counts

**Current.** `aks.bicep` sets `networkProfile.loadBalancerProfile.managedOutboundIPs`
to `count: 1` and `countIPv6: 1`, matching what the cluster is actually running.

**Why it has to be declared.** The cluster is dual-stack, and ARM's default for
`countIPv6` is **0** — outbound IPv6 is opt-in, unlike `count`, which defaults to
1. Azure allocated the v6 outbound IP when the cluster was created, but the
template never mentioned it. An incremental redeploy therefore reset it to the
default: `what-if` against the live test cluster showed
`managedOutboundIPs.countIPv6: 1 → 0`, which drops the cluster's IPv6 outbound
address and IPv6 egress with it, while AAAA records still resolve to the cluster.

**Why that mattered more than it looks.** The redeploy path is routine, not
exceptional — `aks.bicep`'s own `nodeCount` description calls bumping it and
redeploying *the* way to add a node (autoscaling is deliberately off on the core pool; the spot exception is entry 32), and
enabling the audit diagnostic setting on an existing cluster needs the same
redeploy. So the trap sat on the ordinary
scaling path, and would have been discovered as broken IPv6 egress some time after
an unrelated change.

**The general rule this is an instance of.** *A property Azure defaults and the
template does not declare is not stable — it is whatever the last write said.*
`what-if` is what surfaces it, and only against a **live** cluster; `bicep build`
cannot, since nothing is syntactically wrong. Worth running before any redeploy of
an existing cluster, and worth reading past the noise: read-only computed fields
like `effectiveOutboundIPs` always show as `Delete` and mean nothing, while a
`Modify` with a concrete before/after is real.

**Not addressed here:** the other properties in the same `what-if` output
(`nodeResourceGroup`, `storageProfile`, `windowsProfile`, `identityProfile` and
similar) also appear as `Delete`. Those are Azure-defaulted and left alone by an
incremental deploy — verified by the same what-if run, which reported no change to
them once `countIPv6` was declared. If a future what-if shows one of them as a
`Modify`, treat it the way this one was treated.

## 11. Alerts go to Slack, and info-level is dropped

**Current.** Alertmanager posts to `#webservice-monitor-alerts` via a Slack webhook.
The webhook URL comes from Key Vault through an `ExternalSecret` and is read from a
file, so it never appears in the values file or in the rendered config Secret.
Project alerts go to a channel of their own (entry 36).

**Why there was nothing before.** The chart's default config routes every alert to
a receiver named `"null"`. With 155 chart-shipped rules plus the governance ones,
roughly 158 alert rules were firing into it — the platform looked instrumented and
delivered nothing.

**`info` is dropped, deliberately.** On a single-node cluster the info-level rules
are mostly steady-state noise, and the fastest way to make a new alerting channel
useless is to fill it on day one. `critical` gets its own route with a 1h repeat;
`warning` groups on the 12h default. `Watchdog` goes to `"null"` — it fires
constantly by design and only matters if you are checking that the pipeline itself
works. So does `InfoInhibitor`: it carries `severity: none`, so neither the `info`
route nor the chart's inhibit rule that targets `InfoInhibitor` stops it, and it
fell through to the Slack default. Raising `info` back up is a one-line change
once the channel is quiet.

**The API-server SLO rule groups are disabled, all three.** AKS runs the API
server, so these rules are written for operators of a self-managed control plane.
They are also the most expensive rules the chart ships, and on a small cluster
they fail in a way that reads as a platform fault rather than a monitoring one.
`kubeApiserverBurnrate` evaluated for 57s against a 30s interval on an 11-hour-old
cluster, re-reading the whole TSDB continuously: the disk is provisioned for 500
IOPS and 100 MB/s, and the rules demanded 1560 IOPS and 331 MB/s, which surfaced
as `NodeDiskIOSaturation`. `kubeApiserverSlos` went with it because its
`KubeAPIErrorBudgetBurn` alerts read the burn-rate recordings and would otherwise
be alerts that can never fire. `kubeApiserverAvailability` followed on 2026-09-14
for the same reason, one step later: its `increase30d` rules over the apiserver
SLI **histogram buckets** grew from 0.1s to 150s over two days as the TSDB filled,
crossed Prometheus's 2-minute default query timeout, and produced
`PrometheusRuleFailures` (13 failures, all one rule,
`cluster_verb_scope_le:apiserver_request_sli_duration_seconds_bucket:increase30d`)
alongside a second round of `NodeDiskIOSaturation`. A 30-day window assumes a
cluster that can afford to keep and re-scan 30 days of high-cardinality apiserver
histograms; this is one node with a 500 IOPS disk.

**`KubeClientErrors` is disabled too, on 2026-10-10.** It watches only the API
server's own outgoing calls (`job="apiserver"`), and on AKS that scrape target is
one address in front of several API-server replicas. Successive scrapes land on
different replicas (the process start time changed 55 times in an hour), so when
two replicas' counters differ, every switch looks like a counter reset and
`rate()` counts the whole counter as new errors. When it fired for five hours, the
500 counter had sat at 39 on one replica and 41 on the other all day: zero real
errors, a 3.9% error rate on paper. A higher threshold would only move the line
the artifact has to cross, and the Standard control-plane tier would not help.
`KubeAPITerminatedRequests` reads the same target the same way and stays enabled
until it misfires.

**`KubeAggregatedAPIErrors` followed on 2026-12-29, for the same reason.** Its error
counter for the metrics API stood still at 11 on one replica and 14 on the other,
and the alert was pending in about half of the samples over 24 hours. It needs 10
unbroken minutes, so it had not been seen firing in 30 days, but would by chance.
`KubeAggregatedAPIDown` stays and still catches a real outage: it reads a gauge of
whether the API is available now, which has no resets to misread.

**`KubeCPUOvercommit` and `KubeMemoryOvercommit` are disabled too, on
2026-11-22.** The spot pool made them fire; the reasoning is in entry 32.

**Setting `config` replaces the chart default wholesale**, so the four inhibit
rules are carried over by hand rather than inherited. They are what stops one
critical alert dragging its warning and info siblings along. Dropping them would
not error — it would just get noisy.

## What the rules actually watch

A receiver alone would have delivered 155 generic Kubernetes alerts and still
nothing about this platform's own controls, all of which fail quietly:
`governance/platform-health.yaml` adds eight rules for exactly those.

| Alert | The quiet failure it catches |
|---|---|
| `ExternalSecretNotReady` | The Secret keeps serving its last synced value, so the workload runs fine until a rotation or rebuild |
| `VeleroBackupFailing` | Backups erroring; only matters when a restore is needed |
| `VeleroBackupValidationFailing` | Backups *rejected before they start* — a different counter, so the rule above cannot see it |
| `VeleroNoRecentBackup` | Worse — not failing, just not running |
| `PostgresWALArchivingFailing` | The database serves queries perfectly while archiving nothing |
| `PostgresNoRecentBaseBackup` | The nightly base backup stopped while WAL archiving carries on, so the rule above stays quiet |
| `PostgresDown` | The shared database has not come back, and nothing pages: ArgoCD stays Synced, and a short weekly restart is expected ([entry 16](#16-node-image-upgrades-stay-automatic-and-the-shared-postgres-has-no-pdb)) |
| `ArgoCDAppNotSynced` | GitOps stopped converging, so every control in this repo quietly stops being enforced. A project's own app is `ProjectAppNotSynced`, which goes to the project ([entry 36](#36-a-project-routes-its-own-alerts-the-platform-channel-is-for-the-platform)) |

**A rejected backup is not a failed backup.** Velero counts a `FailedValidation`
in `velero_backup_validation_failure_total`, a *different* series from the
`velero_backup_failure_total` that `VeleroBackupFailing` watches. On 2026-09-18
the `default` BackupStorageLocation went `Unavailable`, `daily-projects` was
refused before it started, and nothing alerted: no failure counter moved,
`VeleroNoRecentBackup` needs 36h, and the only rule firing was
`VeleroBackupMetricsAbsent` — which this entry tells you to ignore on a young
cluster. A real outage was camouflaged as the known-benign install-time alert.
`VeleroBackupValidationFailing` closes that gap at the same 6h cadence as its
sibling.

**Metric names were cross-checked against the committed dashboards**, not written
from memory. That caught one: the archiver metric is `cnpg_pg_stat_archiver_*`, not
`cnpg_collector_pg_stat_archiver_*` — a plausible-looking name that would never
match, giving a rule that looks healthy and never fires.

**`PostgresDown` alerts on absence, and waits 10 minutes.** It was agreed when
the Postgres PDB went (entry 16): with upgrades automatic, the shared database
restarts about weekly, and nothing said so if it did not come back. Down has two
shapes. A dead Postgres process inside a running pod reports
`cnpg_collector_up 0`, but a pod that is gone or stuck `Pending` (a disk that will
not attach) has no scrape target, so there is no series at all. A `== 0` rule
misses the second case, so the rule is `absent(cnpg_collector_up{…} == 1)`. A
lost scrape fires it too, which is exactly when `PostgresWALArchivingFailing` goes
blind. `for: 10m`
rides out a node upgrade, which takes Postgres down for about 5 minutes twice
(2026-10-29). At the group's 5-minute interval it fires 10–15 minutes into an
outage. **It cannot see a whole-node outage**: Prometheus and Alertmanager run on
the same node and go down with everything else. It catches the database not
coming back once monitoring has.

**`PostgresNoRecentBaseBackup` reads the Barman plugin's metric, and fires on
absence too** (2026-12-29). CNPG's own `cnpg_collector_last_available_backup_timestamp`
is always 0 with the plugin, so a rule on it would fire forever. The rule is
`absent(timestamp > time() - 36h)`, which covers a stale backup, no backup at all
(the metric is 0) and a renamed or lost metric in one expression. 36h is the same
allowance as `VeleroNoRecentBackup`: the first 91 nightly backups were never more than
24.01 hours apart, so it fires the afternoon after one missed night. It is a `warning`
because older backups plus the WAL still restore to any moment. A new install fires it
after 30 minutes, until the first base backup is done.

**Every Velero rule is scoped to `schedule!=""`.** Velero exports its backup
metrics once per schedule *and* once with an empty `schedule` label, covering
backups created by hand. That extra series is a trap for `VeleroNoRecentBackup`:
nothing ever re-runs an ad-hoc backup, so its timestamp freezes the moment it
completes, crosses 36h a day and a half later, and the alert fires and never
resolves. It happened on 2026-09-20, and the backup that tripped it was the one
taken two days earlier to *verify* a repaired `BackupStorageLocation` — the
empty label showed up in the page as `No successful Velero backup for  in 36h`.
The same series also silences `VeleroBackupMetricsAbsent`, which is supposed to
report exactly the case where the schedules have stopped emitting.

**`VeleroNoRecentBackup` carries one threshold per cadence, not one for all.** A
single 36h threshold is right for `daily-projects` and nonsense for
`weekly-full`, whose cron is `0 3 * * 0`: the series refreshes every 168h, so the
rule goes true 36h after each Sunday run and stays true until the next one —
`critical`, for 5.5 days out of every 7. The rule was written that way from the
start and never fired, because the first `weekly-full` backup on this cluster did
not exist until 2026-09-20; it would have paged for the first time the following
afternoon. Found in review of the ad-hoc scoping change, which neither caused it
nor fixed it.

The default arm stays deliberately broad — `schedule!=""` minus the one
exception, rather than an allow-list of known schedules. A schedule added later
inherits the 36h allowance, so if that is wrong for it the rule is *noisy*, which
gets noticed and corrected. An allow-list would leave it silently unwatched,
which is the failure this whole rule group exists to prevent.

**A rule goes silent when its exporter does, and that is not obvious.** Every rule
above needs its series to *exist*: `== 1`, `increase()` and `time() - metric` all
return nothing when the metric is absent, so the alert cannot fire at the moment the
component it watches disappears. `VeleroNoRecentBackup` was the clearest case —
Velero uninstalled, crashed, or never having completed a backup all produced no
series and therefore no alert.

The chart's `TargetDown` is the generic net, but it is `warning`-severity, needs
more than 10% of a job's targets down, and cannot fire at all if the ServiceMonitor
itself is gone. So the two cases where *absence is itself the failure* get an
explicit companion:

- **`VeleroBackupMetricsAbsent`** — `absent(...)` with `for: 48h`. It fires when
  no scheduled backup series has existed for 48h: Velero is gone, its scrape is
  broken, or nothing has succeeded since it started. Until 2026-09-22 it was
  `absent_over_time(...[48h])` with `for: 1h`, which also fired about an hour into
  a fresh install; why that changed, and what it cost, is below.
- **`ArgoCDMetricsAbsent`** — the more useful of the two, because it also catches
  the scrape breaking rather than ArgoCD breaking. That ServiceMonitor selects on
  labels the *upstream* ArgoCD manifest owns, which can change on an upgrade.

**The group evaluates every 5 minutes, not every 30 seconds** (`interval: 5m` on
`platform-controls`), added 2026-09-19 after `NodeDiskIOSaturation` fired twice in
one day on the Prometheus TSDB volume. This is the same failure the API-server SLO
rules produced above, with one difference worth keeping: the expensive rule was
**ours**.

`VeleroBackupMetricsAbsent` cost **0.754s per evaluation at rest and 27s at peak —
roughly 50x the next most expensive rule in the instance**, which is 0.014s. The
`prometheus` container read **1.5 TB in 24 hours** from a 1.7 GB TSDB, peaking at
940 read IOPS and 196 MB/s against a disk provisioned for 500 and 100.

**The cost is block count, not data.** The selector matches two series and 5,439
samples; scanning that is free. But the Thanos sidecar means Prometheus does no
higher-level compaction, so the TSDB is a flat pile of ~57 MB two-hour blocks, and
a 48h range selector opens roughly **24 separate block indexes** — every 30
seconds. The second episode began when the TSDB turned 48h old and the window
filled with its maximum block count: TSDB growth again, not load, exactly as with
the API-server rules. Nothing had changed; the rule was untouched since install.

Shortening the window was the alternative and was rejected: the 48h is doing real
work, and the reasoning above for why it is 48h and not longer still holds. The
interval is the free variable — nothing here is faster than `for: 5m`, so 30s
resolution was buying nothing. `VeleroBackupFailing` now needs two evaluations to
fire and so is reported within ~10 minutes rather than ~5; that is acceptable for
a backup failure and is the only detection delay this adds.

**Superseded 2026-09-22: the range scan is gone.** The 5-minute interval bought
about 10x, and the TSDB growing back into the 48h window took most of it back.
`0.0033` was measured the evening of the fix, on series only hours old. Once both
series filled the window, a scheduled measurement at 04:30Z on 09-22 found
`VeleroBackupMetricsAbsent` at **8.7s per evaluation, 98.5% of the group**, and the
group's sustained duty at **0.0293**: 85% of the 0.0346 that caused round three.
Prometheus was back to reading ~1.5 TB a day, the same volume as the incident,
though without its 196 MB/s peaks.

The rule is now `absent(m{schedule!=""})` with `for: 48h`. Measured on the live
TSDB: **10,026 ms and 11,520 samples per evaluation before, 0.10 ms and 2
samples after.** The 48h is still doing the same job, just in the rule engine's
pending state instead of in a range selector.

- **A series that vanished is caught just as fast.** The range form fired 48h
  after the last sample plus `for: 1h`, so about 49h. `absent()` goes true once
  the series is stale, about 5 minutes after the last sample, then waits
  `for: 48h`. The earlier objection to a long `for:` was that stacking it *on top
  of* the range would delay a real outage by another 26h. Replacing the range
  adds no delay, so that objection does not apply.
- **A fresh install now waits 48h, not 1h.** A series that has never existed used
  to be reported from the first evaluation. Now it sits `pending`. This is the one
  real regression, and it is accepted because an install is attended: someone is
  there to check the first 02:00 backup by hand, and install.md now tells them
  to. A month-old outage has nobody watching, and that case is unchanged.
- **Pending state survives a restart only if the outage is short.** Prometheus
  writes `for:` progress to `ALERTS_FOR_STATE` and restores it if it was down for
  less than `rules.alert.for-outage-tolerance`. That flag is **1h** here (verified
  live), and `for-grace-period` is 10m. A shorter outage, such as a node-image
  upgrade that drains cleanly, keeps the clock. A longer one restarts the 48h.

**What should have caught it — `PrometheusRuleGroupExpensive`.** All three rounds
were found by an alert firing and being investigated by hand, so
`governance/platform-health.yaml` now watches the rule engine's own cost.

**The obvious form of that rule does not work, and this entry said otherwise
until it was measured.** Comparing duration to interval and alerting near 1.0
catches rounds one and two (ratios 1.9 and 0.83) and **misses round three
entirely**: over the 14h before the fix, `platform-controls` had a median ratio
of **0.024** and never once exceeded **0.35**. A threshold at 0.5 would have sat
silent through the whole incident. The peak of 27s was a symptom of the saturated
disk, not the signal — by then the alert had already fired.

What separates the states is the **sustained** duty cycle, `avg_over_time` of the
duration over an hour divided by the interval — the fraction of wall-clock the
group spends evaluating, which is what actually drives disk reads:

| | sustained duty cycle |
|---|---|
| `platform-controls`, round three (30s interval) | **0.0346** |
| `platform-controls`, 5m interval, 48h window full (2026-09-22 04:30Z) | **0.0293** |
| `platform-controls`, range scan removed (2026-09-22 07:45Z) | 0.00025 |
| other groups, uncontended median, 4 days | 0.0002–0.002 |

So the threshold is **0.01**: about 3x under both measured broken states, and at
least 5x over the busiest healthy group's uncontended median. Rounds one and two
clear it by 80-190x. Verified by evaluating the expression at a timestamp before
the interval fix, where it returns exactly one series and names the right group.
(The `0.0033` this entry once gave for "after the fix" was measured on series
only hours old; see the superseded note above.)

**`for: 2h`, because duration measures the disk as much as the group.** On
2026-09-22 between 06:33 and 06:41Z, the ad-hoc range queries run to calibrate
this rule saturated the Prometheus disk. Every group slowed 100-2000x:
`node-exporter` went from 0.01s to **20.8s** per evaluation, and even
`platform-controls`, by then at 0.01s, reached 1.9s. Eight minutes pushed
`node-exporter`'s 1h average to about **0.027**. It stays above 0.01 for most of
the next hour, so with the original `for: 30m` this rule would have fired a
warning naming an innocent group, for a problem caused by someone looking at
Prometheus. The history shows the same pattern on 09-20 at 06:41–07:41Z and
20:41Z. A contention episode lasts minutes, and the 1h average can only stay
raised for about an hour after it ends, so it cannot satisfy `for: 2h`. A group
that is really expensive stays expensive: `platform-controls` sat above 0.01 for
more than two days, and each incident round lasted hours. If several groups do
fire together, look for what is holding the disk before blaming the highest.

It is deliberately **not** a peak alert. The chart's
`PrometheusMissingRuleEvaluations` already covers a group overrunning far enough
to skip an iteration, and `PrometheusRuleFailures` covers one timing out — the
acute cases. Neither fired during round three: iterations missed and evaluation
failures were both **zero** for the whole incident, because a group can dominate
the disk for hours without ever missing its schedule. That gap is the whole
reason this rule exists.

The second clause is a staleness guard: a group that stopped being evaluated
keeps its last duration sample, and
`time() - prometheus_rule_group_last_evaluation_timestamp_seconds` is what
distinguishes that from a group still running. Reading the duration without it
once turned a stale 89s sample into a false conclusion.

The rule costs about 0.9 ms (3,813 samples) per evaluation, against the 8.7s per evaluation it
would have found at the 2026-09-22 plateau.

**`VeleroBackupMetricsAbsent` stays `critical`, but does not repeat hourly.** It
used to fire on every fresh install. That was correct, since no backup had
succeeded and the backup path really was blind, but the `critical` route repeats
every hour, so a worst-case install-to-first-backup window produced around 26 Slack
posts for an expected condition. That is how a channel gets muted, and a muted
channel looks exactly like coverage. Since 2026-09-22 a healthy install never
reaches `for: 48h`, so this rule no longer fires there at all. The route stays:
a genuine absence is still a standing condition.

Downgrading to `warning` was the alternative and was rejected: on a cluster that has
been up for weeks, a blind backup path is not a warning, and there is no other
signal for it. So the severity stays honest and the *notification* is what changes —
an explicit route ahead of the critical one gives both absence alerts a 12h repeat.

The distinction that justifies it: these describe a **standing condition**, not an
incident. Hourly re-notification tells you nothing new whether the cause is an
install an hour old or an outage a month old. Anything else `critical` keeps the 1h
repeat.

Read these as "the rule above has gone blind", not as the underlying fault. They
deliberately do not suppress their siblings: the chart's inhibit rules match on
`alertname`, so a firing `VeleroBackupMetricsAbsent` still lets
`VeleroBackupFailing` through if it can fire at all.

**ESO and CNPG deliberately do not get one.** Their failures surface elsewhere — a
workload breaks on the next rotation, and `TargetDown` covers the endpoint — so a
companion each would add noise for little signal. The CNPG case is the weaker
argument of the two: archiving could fail while the exporter is also down. The
better fix there is a staleness rule on
`cnpg_pg_stat_archiver_seconds_since_last_archival` (a metric the dashboards
already use), which detects the actual bad state rather than the monitoring gap —
but it needs to know whether `archive_timeout` is set, or an idle database will
false-alarm. Left open rather than guessed.

`argocd_app_info` is the exception with no corroboration in the repo, because
**ArgoCD was not being scraped at all** — it ships metrics Services and no
ServiceMonitor, so `governance/servicemonitor-argocd.yaml` adds one. Confirm that
rule has a target before trusting it (install.md §11).

## Round four was not a rule group

**On 2026-09-26 `NodeDiskIOSaturation` fired again, and
`PrometheusRuleGroupExpensive` stayed quiet — correctly.** That silence is what
established within a minute that the rule engine was not the cause this time, so
the rule earned its place by not firing.

**Two things about the alert itself pointed the wrong way.** The device was
`nvme0n1`, the node's **128 GB OS disk, not a data disk at all**. And every
device name had shifted, because the node had been rebuilt 31 hours earlier:
`nvme0n6`, the Prometheus TSDB in round three, was now Loki. **Only
`/dev/disk/azure/data/by-lun` survives a node rebuild** — a device name written
down in a runbook, or earlier in this file, does not.

The reader was `thanos-compact`, at **203 MB/s and 890 read IOPS against 0.15
MB/s of writes**, agreed by node-exporter, cAdvisor and `/proc/<pid>/io`. Its
`--data-dir` is an `emptyDir`, so compaction scratch lands on the OS disk, which
no disk budget here covers.

**The cause was its own memory limit, by way of the page cache.** Page cache is
charged to the cgroup, so a `512Mi` limit also caps how much of its working set
the compactor may keep:

| | |
|---|---|
| `memory.max` vs `memory.current` | 512 MiB, at **99.91%** |
| of which anonymous / page cache | 239 MB / **266 MB** |
| source blocks in the planned group | 6 blocks, **882 MB** |
| plus the output chunk segment | 512 MiB, preallocated |
| `workingset_refault_file` per 15 s | **+745,204 pages = 3.05 GB** |
| disk reads over the same 15 s | **2.89 GB** — the refaults *are* the reads |
| `memory.events` max vs `oom_kill` | 482 vs **0** |

It cannot hold 1.4 GB of files in 266 MB, so every read evicts a page it is about
to want again, and `pgsteal` tracked the read rate exactly. Output advanced **8
MiB per 75 s** while reading 192 MB/s; the run reached **1.4 TB read to merge 882
MB**, roughly 1750x amplification, with node-wide IO pressure at `full
avg300=69%`. The control case sits eleven seconds earlier in the same log: a
4-block, 228 MB group compacted in **3.6 s**. This is a cache-size cliff, and the
compaction ladder (2h, 8h, 2d) guaranteed reaching it once six 8h blocks existed.

**Each of the three things that hid it is worth naming, because each one argues
for a hypothesis that is wrong:**

- **It looks idle.** Prometheus reads chunks with positional `pread`, so every
  source file descriptor sits at offset 0 and there were **9 major faults per 15
  s**. Page-cache thrashing with no major faults is not the `mmap` kind, and the
  absence of faults is not evidence against thrashing.
- **The node had 11 GB free.** Node-level memory is beside the point; the cgroup
  is the constraint. CPU read **0.08 cores** for the same reason — a process
  waiting on IO is not on the CPU, so low CPU is not evidence against heavy IO.
- **`oom_kill` stayed 0, and so did `thanos_compact_halted`.** A container pinned
  at its limit and refaulting is a steady state, not a crash. Nothing in the chart
  or in this file covered it.

**Raising the limit to `4Gi` is the fix; moving the scratch to a PVC is not.** The
PVC is the obvious change and the wrong one: it spends one of the node's 12 disk
attachments, of which the platform already holds 6 (entry 18), and it relocates
the thrash instead of ending it. Given cache to work in, a compaction reads its
sources once — about 900 MB, briefly — and an `emptyDir` is the right home for it.

**`ContainerDiskReadSustained` names the container, because
`NodeDiskIOSaturation` names only a device.** That translation cost real time in
both rounds anyone investigated, and this time the device name had moved
underneath it. Reads only, because the signature of this failure is heavy reads
against almost no writes.

**It does not use `container_fs_reads_bytes_total`, which is wrong on this
cluster.** That was the first choice, and it would have shipped an alert naming
an innocent container. While the compactor was thrashing, that metric reported
the Prometheus container reading **97.6 MB/s from `nvme0n4`** — a device that
node-exporter put at **1.98 MB/s**, and that `/proc/<pid>/io` put at zero. A
container cannot read 50x more from a disk than the disk delivers. It was right
about the compactor (202.44 against node-exporter's 202.60) and invented the rest.
`container_blkio_device_usage_total{operation="Read"}` agrees with the device on
both at once — 195.8 against 202.6 for the compactor, 1.88 against 1.98 for
Prometheus — so that is what the rule uses. **Two sources are the minimum for a
per-container IO claim here**, and node-exporter is the one that arbitrates.

The threshold is **50 MB/s** with **`for: 2h`**, and the long `for:` is doing most
of the work. Sampled back over four hours with the metric above, the baseline is
**0.00 for every container** whenever nobody is querying. The incident sat flat
between **196 and 203** the whole time. But *looking at* the cluster reaches the
same range: Prometheus hit **122 MB/s**, its disk's ceiling, twice that morning,
both times while a Grafana dashboard was open (see the Prometheus section below).
Level alone cannot separate the two; duration can. A dashboard session lasts tens
of minutes, while this compaction held 200 MB/s flat for over three hours, so
`for: 2h` fires on one and not the other. The threshold then only has to sit clear
of zero.

It deliberately does **not** catch round three's sustained floor of about 17 MB/s.
That case belongs to `PrometheusRuleGroupExpensive`, and reaching down to 17 here
would put the threshold under the level a person reaches just by looking at
Prometheus.

**Changed 2026-11-04: a 2-hour window, not a 2-hour `for:`.** In round five
(below) the telemetry store thrashed in bursts of 50-200 MB/s with near-idle gaps
between them. The 15-minute rate dipped under 50 between bursts, so the rule went
pending and reset all day, while `NodeDiskIOSaturation` fired after six hours.
Averaging over the window instead adds the bursts up. Sampled on that day, the
2h rate read 45 MB/s at 07:30Z, 54-61 from 08:00 to 12:00, and 88 by 14:00:
`> 40e6` with `for: 30m` fires around 08:00, and on round four's flat 200 MB/s
after about an hour instead of 2h15m.

The cost is the margin against someone looking, measured 2026-10-30. With nobody
looking, no container's 2h average went above **4.6 MB/s** in the 15 days before
(1.1-2.4 on a normal day). A deliberate 15-minute Grafana session read **3.5 GB**
from Prometheus in five minutes at 12h, and **45.5 GB** in nine minutes at 7d,
about 84 MB/s: **6.8 MB/s** on the 2h average. 12h cannot reach 40 even if left
open. A 7d dashboard left open reaches it after about an hour and fires half an
hour later. Sweeping the rule's expression over those 15 days, in 6h chunks,
peaked at 121 MB/s for two minutes, about 2 MB/s on the 2h average. The 2h window
costs about 0.1 s per evaluation against 1.3 ms for the 15-minute one, 0.03% of
the five-minute group interval.

**7d stays expensive through Thanos, and that is accepted.** Repeated 2026-11-04
with every dashboard on Thanos: no direct queries, yet 7d still read about
**5 GB a minute**, all of it the sidecar serving its last two days. Those are
about 1.35 GB of blocks against roughly 0.9 GB of page cache left in
Prometheus's `2Gi`, so every refresh reads them again, and a cluster-wide panel
can time out. Not fixed: more memory on a one-node cluster costs more than a slow
7d view, which nobody opens by accident. The free lever, if it ever matters, is
the sidecar's `minTime: -1d`, at the price of half entry 25's upload margin.

**The obvious memory alert does not work, and was not added.** Working set over
limit read **0.83** during the thrash, nowhere near the >0.95 such a rule needs,
because refaulted cache counts as `inactive_file` and working set excludes it.
`container_spec_memory_limit_bytes` is not exposed on this cluster at all; the
limits come from `kube_pod_container_resource_limits`. The honest signal is the
refault rate, which cAdvisor does not export, leaving the disk read as the proxy.

**A four-day sweep was abandoned rather than trusted.** With the disk already
saturated, instant queries measured at 1.5 ms were taking tens of seconds and
loading it further. Sampling the same expression at a handful of past timestamps
cost almost nothing and answered the question, which is the technique to reach for
first on a disk that is already in trouble. This section first blamed that sweep
for Prometheus's 122 MB/s; a Grafana dashboard was open over the same minutes, and
the same plateau came back an hour later with no sweep running. On a one-node
cluster, whoever is looking is part of the load.

## Prometheus had the same limit

**A normal dashboard saturated the Prometheus disk, because Prometheus had the
same page-cache limit as the compactor.** Its container was limited to `600Mi`
with about 520 MB resident, leaving about **70 MB** of page cache for a 5.7 GB
TSDB.

On 2026-09-26 between 08:53 and 09:14Z it read a flat **122 MB/s**, the disk's
ceiling, from its own volume (node-exporter and blkio agree). In those 21 minutes
it served **437 `query_range` requests**, against none in a quiet window of the
same length, and spent about 14,000 query-seconds on them: roughly eleven queries
in flight at once. Rule evaluations timed out (`KubePersistentVolumeFillingUp`:
"query timed out in expression evaluation"), and the 09:00 head compaction took
**14m29s** against 1-2 s for every other cycle in 36 hours. It started only after
the reads did, so it was a casualty, not the cause.

The load was one browser tab: **Kubernetes / Compute Resources / Cluster** at a
12h range. That dashboard ships with **`refresh: 10s`** and **44 queries**.
Grafana logged every panel failing (989 `400`s at about 10 s, and 47 `500`s at
30 s on the `cluster` variable lookup). Grafana abandons a query at that point;
Prometheus keeps evaluating it for up to its 2-minute `--query.timeout`, and the
next refresh stacks another set on top. Where Grafana's ~10 s cutoff comes from
was not found — the datasource sets no timeout.

**The cost is the limit, not the query.** Two of that dashboard's panels, run one
at a time against an otherwise idle Prometheus, 12h at a 60 s step:

| panel | time | read from disk, run 1 / run 2 |
|---|---|---|
| memory RSS by namespace | 6-7 s | 732 / 827 MB |
| network receive rate by namespace | 7-9 s | 1,057 / 902 MB |

Twelve hours of blocks occupy about **310 MB** (six 2h blocks averaging 52 MB),
plus 94 MB of head chunks. One query read more than twice that, and the second run
was no cheaper: it evicts its own pages before it has finished with them. Every
byte of it was a refault.

**It is not a cycle.** The first suspicion was that the head's growth toward each
2h cut squeezed the cache on its own. The 11:00Z cut was watched at 20 s
resolution and was clean: 1.69 s, one 20-second refault burst, then idle. Without
someone querying, nothing happens.

**`2Gi` limit, `1Gi` request.** Resident memory plus a cached 12h window (~410
MB) is about 0.93 GB, which the request now reserves. The limit leaves about 1.6
GB for cache, roughly two days of blocks; longer ranges still read from disk.
Node memory requests go from 36% to 42%.

**It stays unalerted, deliberately.** An episode lasts as long as a dashboard
stays open, so it satisfies neither `PrometheusRuleGroupExpensive`'s `for: 2h`
nor `NodeDiskIOSaturation`'s 30 minutes. `ContainerDiskReadSustained` now averages
over 2h, which a long session could reach (see its section above). That is
the intended trade — nobody is paged because someone is looking — so the fix is to
make looking cheap, not to alert on it.

**Verified after the change: up to two days is fixed, seven days is not.** With
`2Gi`, the same two 12h panels took **0.15-0.20 s and read nothing from disk**.
Opening the dashboard at 12h and 2d was fast. At **7d** the old failure came back
at once: 116 MB/s off the disk, every byte a refault, the limit hit ~240 times a
second, node IO pressure `full` ~73%. Seven days is about 84 blocks, ~4.4 GB,
against ~1.5 GB of cache. A sweep larger than the cache, repeated on every
refresh, finds each page gone before it comes round again, so no limit this node
can afford changes it. Caching the full 15-day retention would take ~10 GB.

**Narrowing the query to one pod does not rescue it either.** Run alone over 7d:

| query | time | read from disk, run 1 / run 2 |
|---|---|---|
| CPU of one pod (`loki-0`), 2 series | 25 / 43 s | 3.0 / 5.3 GB |
| throttling of one pod, no data at all | 5.6 / 0.4 s | 728 / 91 MB |
| cluster-wide memory by namespace | timed out at 2m | 17.7 GB |

A query that finds nothing still read 728 MB cold, just from opening 84 blocks'
indexes. At this range **block count is the cost, not series count** — the same
mechanism as round three. Prometheus here never compacts past 2h blocks because the
Thanos sidecar owns compaction, while the compactor merges the same data in the
bucket into 8h and then 2-day blocks (it built one on 2026-09-26). The two-series figure also includes what the
eviction cost the rule evaluations running alongside, so it is an upper bound, not
the query's own cost.

**So long ranges are a routing question, and the cheap part is two guards.**
Grafana's `min_refresh_interval` is `1m`: the bundled dashboards ship with
`refresh: 10s` against a 30s scrape, so two refreshes in three fetched nothing new.
Prometheus's `query.timeout` is `1m`, down from the 2m default, so a query cannot
outlive the refresh after it and stack under the next one. The pod query above
still completes; the cluster-wide 7d panel fails in one minute instead of two,
having never been able to finish. The timeout also bounds rule evaluations, which
take milliseconds when the disk is not contended. Neither guard makes seven days
fast. Reading long ranges from the bucket instead is entry 25: through Thanos they
take about a second, once the sidecar stops serving Prometheus's own copy of them.

## Round five: the telemetry store

**On 2026-10-12 `NodeDiskIOSaturation` fired on `nvme0n1`, the OS disk, at
12:31Z.** It had been pending on and off since 06:05Z, with queue depth spiking
to 50-108 roughly every hour. Rule groups were cheap (worst 0.027 s), so the
rule engine was out at once.

The reader was the telemetry store's server container: **1,386 GB off the OS
disk in seven hours**, against 1,418 GB for the whole device (blkio and
node-exporter agree). The day before it read 11 GB. Its data lives on its own
PVC, so OS-disk reads can only be its image.

**Its own executable, paged back in from the image.** Process `read_bytes` went
from about 3 to 50-90 MB/s at onset while `rchar` stayed flat at 0.4 MB/s, and
major faults went from zero to 1-4 a second. The IO did not come through
`read()`; it came through page faults on file-backed mappings. S3 request rates,
scanner rate, goroutines and resident memory were all flat across the onset, so
no client asked for more.

**Kernel slab took half the limit.** The cgroup's `memory.stat`, read at 15:13Z:

| | |
|---|---|
| `memory.max` vs `memory.current` | 1 GiB, at **99.98%** |
| `anon` | 416 MB |
| `slab_reclaimable` | **528 MB** |
| `file` / of which `file_mapped` | **125 MB / 13 MB** |
| `memory.events` max vs `oom_kill` | 20,527 vs **0** |
| objects in the store | ~175,000, growing ~8,000 a day |

The slab is inodes and dentries for the store's on-disk tree, which grows with
object count. It is reclaimable, but direct reclaim takes file pages first, so
the binary's mapped pages were squeezed to 13 MB and kept being re-read.

**Every byte read was a page it had already had.** Lifetime totals since the pod
started on 2026-10-03: `workingset_refault_file` **3,392 GB**, process
`read_bytes` **3,544 GB**, `rchar` 378 GB. Refaults are 96% of what it read
from disk. The cliff is the same as round four's; only the thing evicted
differs, the binary rather than data. By 14:28Z the bursts reached **204 MB/s**,
the VM's uncached cap for all its disks combined.

**`2Gi` limit, `1Gi` request.** The request covers what it already used at rest;
the limit leaves about a gigabyte of headroom. At ~8,000 objects a day, slab
growth will eat into it; `memory.stat` is the place to look when this recurs. Node memory requests go from 72% to
76%.

**The Deployment now uses `Recreate`.** The chart's default `RollingUpdate`
(`maxSurge: 100%`, `maxUnavailable: 0`) starts the new server before stopping the
old one, and on a single node an RWO volume lets both mount the same drive. The
2026-09-25 image change dodged it only because the old pod was already failing
to pull; a resource change like this one would not. Cost: Loki and Thanos lose the store for
the seconds a restart takes, which they already tolerate.

**`ContainerDiskReadSustained` went pending and never fired.** The reads came in
bursts, so the 15-minute rate dropped below 50 MB/s between them and reset the
2-hour `for:` each time. That is a gap in the rule, left for its own change.

## 12. GitOps is ArgoCD, not Flux

**Settled.** Evaluated on 2026-08-12 and re-checked on 2026-08-22 against the
running cluster. Flux is a good tool; it is not the right one for *this* design.
**Why.** The multi-tenancy model is the whole argument. An `AppProject` expresses,
in one file a reviewer reads top to bottom, that a project may deploy **only these
kinds**, **only into its own namespaces**, **only from its own repo** — and names
the escalation paths it excludes. That file is labelled the security boundary
because it is: projects run their own GitOps repos that nobody on the infra side
reviews, so the whitelist is the only thing between a commit in their repo and the
cluster.

Flux isolates differently: a `Kustomization` impersonates a ServiceAccount and
RBAC does the rest. Reaching the same result means per-project ServiceAccounts and
Roles enumerating allowed verbs and kinds, and depending on
`spec.serviceAccountName` being set correctly on every `Kustomization`. Two
consequences:

- **Kind allowlisting through RBAC is scattered and easier to get subtly wrong.**
  "No `ExternalSecret`, no `SealedSecret`, no `RoleBinding`" stops being one
  reviewable list.
- **The source-repo restriction largely disappears.** RBAC constrains *what* is
  applied, not *where it came from*. The `sourceRepos` pin has no Flux
  counterpart; you would rely on only infra committing the `GitRepository`.

That second point is the sharper one, and worth conceding openly if challenged:
this design deliberately keeps repo-origin and applied-kinds as two independent
controls, and Flux collapses them into one.

The same reasoning covers `project-infra`, the privileged lane, whose own comment
warns that its RoleBinding + `namespace: '*'` combination is the escalation path
in this cluster. Under Flux both lanes are `Kustomization` objects separated only
by which ServiceAccount they impersonate — a less legible separation for exactly
the object that can mint RoleBindings anywhere.

**Where Flux would have been fine or better**, stated because conceding it
strengthens the rest:

- **ApplicationSet is genuinely awkward.** `gitops-appset.yaml` needs a matrix
  generator, `elementsYaml` and a `templatePatch` purely because
  `syncPolicy.automated` is presence-based and cannot be conditionally templated.
  Flux's per-project `Kustomization` files would be plainer, at the cost of one
  file per project-environment instead of one generator.
- **Helm handling.** Flux's `HelmRelease` performs a real `helm install/upgrade`;
  ArgoCD renders and applies. The handover story in
  [argocd.md](argocd.md) — capture hand edits with `helm get values` — would be
  slightly more natural under Flux.

**One argument that has since reversed.** The 2026-08-12 assessment noted that
running ArgoCD with no GUI forfeits its main advantage. That changed when project
teams asked to see their own sync status: ArgoCD has a first-party UI that
integrates with the existing Dex, and Flux has none (Weave GitOps is third-party
and lost its corporate backing). What was a point against ArgoCD is now a point
for it.

**Migration cost, if it is ever asked.** `Application` and `ApplicationSet`
objects would be mechanical to convert. The `AppProject`s would need a from-scratch
RBAC redesign. Stating that plainly is better than claiming there is no lock-in.

## 13. The `default` AppProject is emptied

**Current.** `k8s/argocd/projects/default.yaml` overrides ArgoCD's built-in
`default` project with empty `sourceRepos`, `destinations`,
`clusterResourceWhitelist` and `namespaceResourceWhitelist`.

**Why.** ArgoCD creates `default` at startup permitting **any repo, any
namespace, and every cluster-scoped kind**, and it *cannot be deleted* — upstream
documents that it may be modified but not removed, and recommends emptying it in
multi-tenant setups. Left alone it is a fully permissive project sitting beside
the AppProject whitelist that entry 12 identifies as the entire security boundary.

**It was not a live escalation when this was written**, and the entry records that
so a future reader does not over-read it: no Application referenced `default` (23
on `infra`, 2 on `project-infra`), and project developers cannot create
Applications at all — verified by impersonation. The point is that "nobody uses
it" is a weaker guarantee than "it cannot be used", and the cost of the stronger
one is a nine-line file.

**Consequence, by design.** Any Application that omits `spec.project`, or names
`default` explicitly, now fails to sync instead of deploying with unrestricted
permissions. That is the intended behaviour: project assignment becomes
deliberate. An Application that suddenly cannot sync after this lands is telling
you it never named a project.


## 14. Projects read their own ArgoCD status via Kubernetes RBAC, not an ArgoCD UI

**Current.** A project that wants to see whether ArgoCD is syncing its manifests
gets a `Role` in the `argocd` namespace scoped with `resourceNames` to its own
`Application` objects, bound to its GitHub team. There is no ArgoCD web UI, and
`argocd-server` is not exposed. The template is
`k8s/projects/_template/infra/argocd-status-rbac.yaml.example`; it is opt-in, and
a project without it sees nothing in `argocd` at all.

**Why this and not the UI.** Projects could already see the *effects* of a sync —
Deployments, Pods and Events in their own namespaces, through Headlamp. What they
could not see is a sync that is **failing**, which is the case that matters: a
stalled sync looks exactly like "nothing has happened yet". Verified by
impersonation before this landed: a project developer got `no` for `get`, `list`
and `watch` on `applications.argoproj.io`.

Exposing the ArgoCD UI behind Dex would also answer it, and `install.md` had
always left that door open. It was not taken because it costs a new public
endpoint, a second authorisation model (`argocd-rbac-cm`, currently empty, with
an unrestricted break-glass `admin` account) and per-project RBAC lines that must
be generated during onboarding or silently drift. The RBAC route reuses the
identity and the tool projects already have.

**The limitation, stated plainly: `kubectl get app -n argocd` is Forbidden.**
Kubernetes RBAC cannot filter a collection, so `resourceNames` does not restrict
`list` — it only permits `get` on named objects. A developer must therefore name
the Application:

```
kubectl get app -n argocd project-infra-<project> \
  -o custom-columns='SYNC:.status.sync.status,HEALTH:.status.health.status'
```

The alternative was granting unscoped `list`, which would expose every project's
Application to every project. A label selector does not help — the filtering is
client-side and the request is refused before it. The same applies in Headlamp,
which lists resources: the Application will not appear in a list view.

**Consequence.** `project-infra` gains `Role` in its
`namespaceResourceWhitelist`, alongside the `RoleBinding` it already had. That
widens the cluster's most privileged AppProject by one kind, which is why the
Role is written per project with explicit `resourceNames` rather than as a shared
ClusterRole: a Role grants no more than the verbs written in it, and only inside
its own namespace. Verbs are `get` and `watch` only — not `patch`, not `delete`,
so a project cannot trigger or abort its own sync. Confirmed by impersonation,
including that another project's team is refused.

**Revisit if** projects ask for the diff view or a self-service sync button.
Those are real arguments for the UI, and the per-project `resourceNames` work
done here is not wasted if it is built.

## 15. The node pool is pinned to one availability zone

**Current.** `infra/aks.bicep` sets `zones: ['1']`. The pool was previously
`['1','2','3']`.

**Why.** Azure managed disks **cannot cross availability zones**. A multi-zone
pool spreads nodes, so a replacement node can land in a different zone from the
one holding the cluster's disks — and every pod with a PVC then becomes
permanently unschedulable, not transiently. `WaitForFirstConsumer` on the
StorageClass is correct and does not prevent this: it places each disk in
whatever zone its pod first landed in, which is right at creation time and
useless once that node is gone.

**Found the hard way, 2026-08-24.** A node-image upgrade replaced the single
zone-1 node with a zone-2 node. All six existing disks (telemetry store, Loki,
Grafana, Prometheus, Alertmanager, the Postgres primary) stayed pinned to zone 1,
and their pods sat `Pending` with *"node(s) didn't match PersistentVolume's node
affinity"* until a second node was added back in zone 1. **Scaling *up* is safe;
scaling *down* is destructive**, because Azure chooses which node to remove and
it may be the one whose zone holds the data.

**What is given up.** Nothing that exists today. Zonal redundancy needs more than
one node to mean anything, so a multi-zone pool on a single-node cluster buys
fragility without buying availability. Revisit when the node count grows enough
for zonal HA to be real — and note that at that point stateful workloads need to
be zone-aware or replicated regardless, because the disk constraint does not go
away.

**Which zone does not matter.** `D4s_v6` is offered in all three zones in
`swedencentral` with no restrictions, and pricing is identical. Zone `1` was
chosen only because the cluster's existing disks are already there.

⚠️ **Logical zone numbers are per-subscription aliases, not physical
datacentres.** For this subscription:

| Logical (Bicep, `kubectl`) | Physical (Azure status page) |
|---|---|
| 1 | `swedencentral-az3` |
| 2 | `swedencentral-az1` |
| 3 | `swedencentral-az2` |

This matters when reading an Azure outage notice, which reports **physical**
zones: a reported problem in `az3` is *this cluster's* zone 1. It would also
matter if resources were ever split across subscriptions — matching zone numbers
would not co-locate them. Re-read the live mapping with
`az rest --method get --uri ".../locations?api-version=2022-12-01"` and look at
`availabilityZoneMappings`.

## 16. Node-image upgrades stay automatic, and the shared Postgres has no PDB

**Current.** `nodeOSUpgradeChannel: 'NodeImage'` in `infra/aks.bicep`, starting
only in a weekly window (Tuesday 03:00–07:00 UTC), and `enablePDB: false` on the
shared CloudNativePG cluster.

**Why automatic, having been burned by it.** On 2026-08-24 an automatic
node-image upgrade left the test cluster's pool in `provisioningState: Failed`,
billing two nodes, and appeared to break SSO. Moving to a manual channel was
implemented and then **rejected**: this platform is maintained by volunteers,
node images ship roughly weekly carrying OS CVE fixes, and a manual step that is
forgotten is worse than an automatic one that occasionally disrupts. **The right
response was to make the disruption survivable, not to move it into a runbook
nobody runs.**

**Why a window, once it was survivable.** The first unattended upgrade on the
live cluster started at 07:05 UTC on a Thursday (2026-10-29). With one node,
AKS's surge upgrade moves every pod **twice**, onto a temporary surge node and
then back onto the reimaged one. Each move is a full outage, because every
workload is a single replica. That morning it took 16 minutes in two parts:
Postgres was down twice, for about 3 and 5 minutes, and Keycloak and the apps
that need it crash-looped until it returned. Everything recovered unattended, so
the fixes below held. What was wrong was the hour, now that ScoutID's production
IdP runs here. `aksManagedNodeOSUpgradeSchedule` and
`aksManagedAutoUpgradeSchedule` now let both channels start only early on
Tuesday mornings, from 03:00 UTC for 4 hours (AKS's minimum). That is after the
nightly backups, which start at 02:00 and 02:30 UTC and finish within minutes. An
upgrade that starts inside the window runs to completion even past its end. A
late-evening window was rejected because that is when volunteers work.

This is still automatic: no one has to be awake for it, and it is not a slot for
people to work in. Both channels share one window so there is only one night to
know about. The window is best-effort. AKS can still break it for urgent
maintenance, and the platform-initiated upgrade of an out-of-support minor
ignores it, which is one more reason to keep the minor supported
([maintenance.md](maintenance.md)).

**Why the drain wedged, and why the PDB goes.** CNPG creates a
`PodDisruptionBudget` selecting `cnpg.io/instanceRole: primary` — it protects
whichever pod is currently primary, always exactly one. At `instances: 1` that
makes `disruptionsAllowed` permanently `0`: **no eviction is ever allowed, and
every node drain blocks forever.** AKS retries rather than forcing, emitting
`Eviction blocked by Too Many Requests (usually a pdb): shared-1` — 67 times over
7 minutes in a controlled reproduction. Setting `enablePDB: false` unblocked the
stuck deletion immediately.

Nothing real is given up. A PDB exists to stop Kubernetes evicting the primary
while a replica catches up; with one instance there is no replica, so the
guarantee was already vacuous — it blocked drains without protecting anything.
Postgres still shuts down gracefully (`terminationGracePeriodSeconds: 1800`),
which is what AKS waits for. Upstream CNPG documents `enablePDB: false` as
advisable for non-production clusters.

**`instances: 2` is the alternative fix, not a complement.** It also makes the
PDB satisfiable, and adds real availability — at the cost of a second attached
disk (one of ~6 remaining) and 1Gi more reserved memory. Measured on the test
cluster: actual usage was ~8m CPU and 217Mi per instance, so the cost is the disk
slot rather than compute. Revisit when the node count or the availability
requirement grows.

**This decision depends on [entry 15](#15-the-node-pool-is-pinned-to-one-availability-zone).** Automatic upgrades are only
survivable because the pool is pinned to one zone; a replacement node in another
zone strands every disk-bound workload permanently, and no PDB setting helps.

**Dex keeps its signing keys, so an upgrade no longer logs everyone out.** With
the previous `storage: type: memory`, every Dex restart generated a new signing
key and **invalidated every issued token** — and the resulting `401` was
indistinguishable from a broken authenticator, which produced two wrong
diagnoses. `storage: type: kubernetes` persists the keys as custom resources in
etcd. Verified on the test cluster: the JWKS `kid` was identical across a full
`rollout restart`.

It costs **no PVC and no attached disk** — the store is etcd, reached through the
API server. The chart already shipped the ServiceAccount, the ClusterRole
(`create` on `customresourcedefinitions`) and the namespace Role
(`dex.coreos.com/*`); those permissions were simply unused. Dex creates its own
ten CRDs at startup.

**What it puts in etcd.** Refresh tokens become `refreshtokens.dex.coreos.com`
objects in the `dex` namespace — real credentials in cluster state. Only the Dex
ServiceAccount can read them; a project developer gets `no` (verified by
impersonation), since project `admin` does not reach the `dex` namespace. It also
makes a second Dex replica possible for the first time, because both would share
auth-code state — not done here, but no longer blocked.

**When a `401` still happens**, compare the token's `kid` against Dex's live JWKS
before suspecting anything else ([maintenance.md](maintenance.md)). Keys now
survive restarts, but a token older than a key *rotation* still fails, and that
check distinguishes it from a real fault in seconds.

## 17. The telemetry store is named for its job, and "MinIO" is reserved

**Current.** The `telemetry-store` namespace holds an object store that exists to
give Loki and Thanos the S3-compatible API they require, and holds only the `loki`
and `thanos` buckets. It is not offered to projects.

**It runs MinIO, but it is not called MinIO — and that is the point.** People read
"there is MinIO in the cluster" as "there is S3 storage I can use", and they are
right to: naming a service after its software is an offer of that software.
Stating the scope next to the name did not prevent the misreading: the name is
read, the sentence after it is skimmed. So the service is named for its *job*
instead, and the name **MinIO is deliberately kept free** for a project-facing
object store, to be built when a project first needs one — see *Revisit when*
below. The software is still MinIO-lineage and the chart and upstream labels
still say so; what changed is that the platform no longer *offers* something
called MinIO that nobody may use. Since 2026-09-25 the image is **PGSTY Silo**, a
community fork, because MinIO Inc. deleted its public images
([maintenance.md, "Upstream withdrawal"](maintenance.md#upstream-withdrawal)).
The name made that swap a values change, not a rename.

**A project-facing object store will simply be called `minio`** — the same way the
shared database is called PostgreSQL rather than something abstract. A product
name is the right name for a thing projects may actually use: it tells them what
API to expect and what documentation to read. The rule is not "avoid product
names", it is **name a service after the software only when projects can use it**.
That is exactly why the telemetry store is not called MinIO, and why a project
store would be.

**The reason it is closed to projects is the backup assumption, not the disk
space.** Everything in the store today is *derived* — metrics and logs Prometheus
and Loki have already flushed.
That is what justifies excluding the namespace from the daily Velero schedule.
Project state is not derived, so putting it there would make an accepted risk
wrong **without anything reporting that it had changed** — and the failure mode
is that the data sits in no backup path at all: not Velero (namespace excluded),
not Barman (Postgres only).

Two further blockers, either of which would need solving first: there is no
per-project credential (the install writes a single root user/password to Key
Vault), and the store is a single replica on one PVC that Loki, Thanos and the
backup flow all already depend on.

**Revisit when** a project genuinely needs object-storage semantics — an S3 SDK,
blobs, versioning — rather than somewhere to keep a few KB. That is two pieces of
work, not one: per-project credentials **and** a backup story this store does not
have today. The trap is building it *because MinIO is already installed*; that
reasoning is what would put project data on the observability volume. A second,
separate instance is the honest answer, not converting this one — and it is the
one that gets to be called `minio`.

**What building it would take**, so this does not need investigating again. The
deployment itself is the easy half — copy the shape of `telemetry-store.yaml` and
`k8s/infra-manifest/telemetry-store/`, which is one Application, a values file and a
bucket-creation Job. Sizing follows the disk-tier rule: an exact E-tier PVC on
`disk-standardssd`, and it **costs one of the ~6 remaining attached disks**
unless it is put on `files-shared` instead. Two traps are already solved in the
existing install and must be carried over, not rediscovered: the chart's built-in
`buckets:` provisioning uses a Helm post-install hook that ArgoCD skips when the
first sync is not clean, so buckets silently never appear — use a standalone
idempotent Job; and the chart's own `metrics.serviceMonitor` hardcodes
`release: <release-name>`, which our Prometheus ignores, so the ServiceMonitor
must be a plain manifest.

The work that does **not** exist yet, and is the real cost:

- **Per-project users and bucket policies.** Today the install writes a single
  root credential to Key Vault; there is no per-tenant identity of any kind.
  This needs `mc admin user add` plus a policy per project in the provisioning
  Job, and credential delivery through ExternalSecret or SealedSecret with the
  same opt-in discipline the Key Vault store uses.
- **Deciding the backup posture deliberately.** The daily Velero schedule is
  `includedNamespaces: "*"` **minus an exclusion list**, so a new namespace is
  backed up by default — the opposite of the `telemetry-store` namespace's
  situation, which is excluded by name. That default is right here, but it must
  be a decision rather than an accident, and PVC snapshots of project blobs are
  not free.
- **An ingress, if projects need presigned URLs or browser uploads.** The store is
  in-cluster only today (no ingress by choice). Adding one is a Traefik
  IngressRoute plus a certificate, and it makes the store publicly reachable —
  which is a different security question from anything the store answers today.

**The strongest argument for building it is the billing model, not the API.**
Its cost is the PVC underneath it — fixed, and paid once by the platform. S3
calls against it are in-cluster traffic and cost nothing per operation, whereas
`files-shared` bills every write and list
([entry 18](#18-persistent-state-has-four-tiers-and-a-disk-is-the-last-one)).
For a write-heavy project on a centrally-paid cluster that difference is the
whole decision: a workload that would cost tens of euros a month on
`files-shared` costs nothing extra here beyond the disk already provisioned. It
also puts a single reviewable number on the shared bill instead of a per-project
variable one nobody is watching.

**Where it sits in the four tiers ([entry 18](#18-persistent-state-has-four-tiers-and-a-disk-is-the-last-one)): it is not a fifth tier, it is a
narrower one.** For "somewhere to keep files" the answer stays `files-shared` — it
is already RWX, costs no attached disk, and its contents are backed up by file
copy (entry 30). Before that entry they were not, although until 2026-09-19
this sentence said they were. A project-facing
object store is only the right answer when the application genuinely speaks S3:
an SDK, presigned URLs, versioned objects, or a library that has no filesystem
mode. That is a real requirement when it appears, and it is the *only* case that
justifies the work above.

## 18. Persistent state has four tiers, and a disk is the last one

**Current.** A project needing state that survives pod restarts has four
options. They are ordered by cost, and the smallest need has the cheapest
answer:

| Need | Use | Cost |
|---|---|---|
| A few KB, key-value | ConfigMap or Secret + a scoped ServiceAccount | zero |
| Structured, queryable, transactional | the shared PostgreSQL | zero — already onboarded |
| Files, a few MB to GB | a `files-shared` PVC (RWX) | zero attached disks |
| High-IOPS block storage | a `disk-*` PVC | one of a small, fixed pool |

**Why this needs stating.** `hostPath` was the obvious answer on the previous
platform and is now rejected at admission by baseline Pod Security (decision 3) —
correctly, since a hostPath pod reaches the node. Without a stated alternative
the next reflex is a `disk-*` PVC, and **attached disks are the cluster's
binding scaling limit**, not CPU or memory: a `Standard_D4s_v6` node takes 12,
and the platform's own components already hold 6.

**`files-shared` does not consume that budget.** It is backed by
`file.csi.azure.com` — an SMB share over the network, not a block device attached
to the VM — so the disk ceiling does not apply to it. It is also
`ReadWriteMany`, so unlike `hostPath` it survives the pod moving to another node.

**It is Azure-backed, and that is a real tension with "portable by intent".** The
mitigation is the same one the `disk-*` classes already use: the platform owns
the StorageClass and gives it a **neutral name**, so a project's PVC says
`files-shared` and never `azurefile-csi`. Moving to another platform is then a
change to one StorageClass object rather than an edit to every project's repo,
and it joins the short list in [Portability](../README.md#portability) instead of
spreading through `k8s/`.

**That is a mitigation, not an escape, so the tier is offered rather than
pushed.** A shared filesystem on another platform is a different implementation
with different semantics, not a drop-in — the class name survives a move, the
performance and locking behaviour may not. Reach for it when files are genuinely
the right shape for the data; prefer the shared PostgreSQL, which is already
portable by construction, whenever the data would fit there.

**Cost is a shared concern, not the project's.** Almost every project on this
cluster is paid centrally, so a project cannot feel the price of its own storage
choice — the guidance here has to carry the weight the invoice does not. Two of
the four tiers bill in a way that a project would not predict:

| Tier | How it bills |
|---|---|
| ConfigMap / PostgreSQL | no marginal cost — already provisioned |
| `files-shared` | **per GB used *and per operation*** |
| `disk-*` | fixed per E-tier (`disk-standardssd`) or per GiB (`disk-premium`), regardless of use; transactions negligible |

**`files-shared` is the cheap tier for storage and the expensive one for
traffic**, and the crossover is lower than it looks. Storage is roughly a tenth
of a `disk-*` PVC's price and bills only what is used rather than the whole
provisioned tier. But writes and lists are billed per 10k operations, so a
fixed 32Gi `disk-*` PVC costs the same as about **370,000 `files-shared`
operations a month** — around 0.14 writes a second, sustained. Below that, files
is much cheaper; above it, the disk is.

In practice that means state-shaped access is fine and request-shaped access is
not. A checkpoint written every 30 seconds is cents a month. Session state
written once per request at 5 req/s is roughly **$85 a month** against $2.40 for
the disk it replaced — and nothing warns anyone, because it appears only on a
central invoice nobody reads per project. **Ask how often it is written, not just
how big it is.**

**Limits worth knowing before choosing:**

- A ConfigMap or Secret is capped at **1 MiB** by the API server, and every write
  goes through etcd and rewrites the whole object. Suits small state written
  occasionally; not a write-per-request store. Stay well under the cap rather
  than approaching it, and use a Secret rather than a ConfigMap when the content
  is sensitive.
- `files-shared` is SMB: higher latency, weaker file locking, no `O_DIRECT`. Fine
  for state and config files. **Do not put a SQLite database on it** — that
  combination corrupts under lock contention. Use the shared PostgreSQL instead.
- **Nothing warns you when the disk pool runs out.** The node does not publish
  `attachable-volumes-azure-disk` in `Allocatable`, so the limit is enforced by
  Azure at attach time, not by the scheduler. It surfaces as a pod stuck
  starting, not as a scheduling failure.

**ServiceAccount, Role and RoleBinding stay infra-granted.** The ConfigMap tier
needs them, and they are excluded from the project GitOps whitelist deliberately
— a ServiceAccount mints an identity (decision 8). Infra commits them under
`k8s/projects/PROJECT/infra/`, the same Layer 1 route as a database. The Role
should name the object with `resourceNames`, so the app can write its own state
and nothing else.

**There is no object-storage tier, and that is deliberate.** For files, the
`files-shared` row above is the answer. A project-facing S3 store would be a
narrower tier than that one, not an extra option beside it — only right when an
application genuinely speaks S3 rather than wanting somewhere to keep files.
[Entry 17](#17-the-telemetry-store-is-named-for-its-job-and-minio-is-reserved)
records what standing one up would cost.

See [onboarding.md](onboarding.md) for the recipes.

## 19. Metric retention is sized from a measured rate, and `0` is not unlimited

**Current.** Thanos keeps raw blocks 10 days, 5-minute downsamples 90 days and
1-hour downsamples 180 days. The telemetry store's PVC is 64Gi (E6). The
`weekly-full` Velero schedule keeps backups 90 days.

**The numbers come from a measurement, not a guess.** Taken from the live J26
cluster on 2026-09-05 — a single-node AKS cluster running the same
Prometheus/Loki stack:

| | Measured |
|---|---|
| Active series | 109 165 |
| Prometheus TSDB on disk | 14.8 GiB |
| Covering | 16 days |
| **Rate** | **≈0.93 GiB/day** |

At that rate the previous settings did not fit. Raw retention of 30 days is
~28 GiB on its own, against a 32Gi bucket that must also hold the 5m tier, the
1h tier and Loki's chunks. **A full bucket stops accepting writes, and metric
ingestion then stops silently** — so the sizing has to be deliberate rather than
optimistic.

**Treat 0.93 GiB/day as a floor.** It was measured after the event, with the
cluster quiet; during the camp it was certainly higher. Re-measure before a
large event rather than trusting this row.

**Raw resolution is the expensive tier and the least useful one.** Cutting it
from 30d to 10d frees ~18 GiB. What survives a late discovery is the 5-minute
tier, which is why that one keeps the full 90 days.

### The trap this entry exists to prevent

`0` means opposite things in the two halves of this stack:

| Setting | `0` means |
|---|---|
| Prometheus `retention.time` | use the default — **15 days** |
| Prometheus `retention.size` | unlimited |
| Thanos `--retention.resolution-*` | keep forever |

"0 means unlimited" is right for two of these and destructive for the third —
and the first two sit in the same config block, one line apart.

**This is not hypothetical.** On the J26 cluster `retention.time=0d` was set
intending "keep everything". It resolved to the 15-day default, and because it
was applied 15 days after the camp ended, every metric from the event was
deleted. The disk was 24% full: nothing ran out, and nothing alerted. The loss
was found a month later, by which point the data was long gone.

**Why this cluster would have survived it.** Prometheus retention governs only
the local window here — the Thanos sidecar has already uploaded the blocks to
object storage, and the compactor's retention is a separate setting that the
change would not have touched. A month after the event the 5-minute tier would
still have held the whole camp.

### Retention is not an archive

The longest tier is 180 days. A project whose metrics must outlive that needs a
deliberate export when the project ends. **Do not solve it by raising
retention**: the tiers are sized to the bucket, and an unbounded tier fills it
and stops ingestion for every project on the cluster.

**Backups are sized to discovery latency, not to RPO.** `weekly-full` went from
35 to 90 days because the loss of an infra PVC is typically noticed weeks after
it happens, and a 35-day window can expire before anyone looks. The J26 loss was
found after a month — inside 90 days, outside 35.

## 20. A test cluster that outlives its install gets its own durable resources

**Current.** A test cluster kept running alongside the real one is given its own
durable resource group — its own Key Vault, backup storage account and audit
workspace. It shares nothing with production but the subscription.

**Why: three things collide, and two of them destroy data.**

- **Postgres backups land in the same path.** Both clusters run a CNPG `Cluster`
  named `shared` writing to the `cnpg-shared` container under the same
  `serverName`. Two different PostgreSQL instances, one Barman path, different
  system identifiers. The `serverName` set in entry 19's wake protects a
  *rebuild*; it does nothing for two clusters running at once.
- **Velero expires backups it did not create.** The `BackupStorageLocation` has
  no `prefix`, so both clusters write to the root of the `velero` container —
  and each one syncs that location and deletes whatever is past its TTL. The
  test cluster would delete the real cluster's backups.
- **The GitHub OAuth secrets are per-hostname.** One OAuth app has one callback
  URL, so test and production need different apps. Sharing a vault means the
  production install writes its client secret over the key the test cluster
  reads, and the test cluster's SSO stops working.

Sharing the vault would also hand both clusters the **same Sealed Secrets private
key**, so a `SealedSecret` committed for one decrypts in the other.

**Why separate resources rather than separate names.** Every durable value is
already an install-time input, in one of three forms:

| Form | Values |
|---|---|
| Runbook variables (`install.md` §0) | `$INFRA_RG`, `$KEY_VAULT_NAME`, `$BACKUP_STORAGE_ACCOUNT`, `$LOG_WORKSPACE` |
| Manifest placeholders, filled in §9 | `<KEY_VAULT_NAME>`, `<BACKUP_STORAGE_ACCOUNT>`, `<INFRA_RG>` |
| Bicep params, overridden on the CLI | `auditWorkspaceName`, `auditWorkspaceResourceGroup` |

The third row is the one that catches people: the audit workspace is pinned in
`webservices.bicepparam`, not templated, so a test cluster must override both of
its params alongside `clusterName` — which is why §7a says three, not one.

Pointing a test cluster at its own resources therefore costs no code change, and
the production install stays exactly as documented.

**Rejected: one shared vault with `-test` suffixed keys.** That plus a Velero
prefix plus a distinct `serverName` is three separate patches rather than one
boundary, and each can be undone later by an operator writing to the wrong key.

**Rejected: sharing the durable RG and being careful.** "Careful" is not a
control. The failure mode is silent in all three cases — a backup that overwrites
another, a deletion that looks like retention, a secret that is simply the wrong
value.

**Cost, accepted.** One extra storage account and one extra vault for as long as
the test cluster lives. Both are deleted with its resource group.

**Authentication is not a reason to share.** A managed identity accepts many
federated credentials, so one identity could serve both clusters. That makes
sharing *possible*, not advisable.

## 21. A project may commit its own `SealedSecret`s; plain `Secret` stays out

**Current.** The per-project GitOps AppProject permits `bitnami.com/SealedSecret`
in the project's own namespaces. `Secret` remains excluded, as do
`ExternalSecret`, `ServiceAccount`, `RoleBinding`/`Role`, ArgoCD `Application`
and the CNPG kinds.

**Why the rule was narrower than its own reasoning.** The excluded list is
justified by one sentence covering both kinds at once: credentials stay
infra-granted, and plaintext stays out of the project's Git. Run each excluded
kind against the ownership principle — a project owns its namespaces as long as
it does not risk other projects or the infra structure — and they do not all
answer the same way. `ExternalSecret` reaches every key in a cluster-wide vault.
`ServiceAccount` reaches infra's Azure identities. An `Application` with
`project: infra` is cluster-admin in one file. A CNPG `Database` lands on the
server every project shares. Those four protect someone else.

`SealedSecret` protects nobody. Its ciphertext is bound to this cluster's key
*and* to its own namespace and name, which is the property that makes sealed
secrets safe to commit to a public repo at all. `project-infra.yaml` already
cited exactly that property as the reason to permit it, while the project-GitOps
template cited the same mechanism as a reason to forbid it, calling it "minting
Secrets indirectly" — which is only a restatement that the project can create a
secret for itself, in its own namespace.

**What it cost.** Because the sealed route ran only through
`k8s/projects/<project>/infra/`, which only infra can commit, every secret a
project added or rotated after onboarding needed a commit to a repo infra owns.
Not once at onboarding — for the life of the project, for something carrying no
cross-project risk. The infra team is a small volunteer group whose model is to
onboard a project and then leave it alone, and this worked directly against that.

**Why plain `Secret` still stays out.** Not because it reaches anyone else — it
does not, and [entry 8](#8-a-namespace-is-a-security-boundary-the-appproject-is-not-the-only-one)
notes that plain `admin` RBAC already permits it on the by-hand route, so the
AppProject only closes the GitOps half. It stays excluded because committing
plaintext credentials should be a deliberate act, not something that arrives
through the same sync as everything else. Blocking it costs infra nothing
ongoing, because `SealedSecret` is the mechanism a project would actually use.

**Still open.** Developer RBAC additions have the same recurring-commit shape and
were not changed here. `RoleBinding` is the one excluded kind that can hand a
project's access to another person's identity, which is a stronger reason to keep
infra in that loop — but it is worth deciding deliberately rather than by
inheriting this one.

## 22. Reserved hostnames are enforced at admission

**Current.** A `ValidatingAdmissionPolicy` (`reserved-hostnames`,
`k8s/infra-manifest/cluster-infra/admissionpolicy/`) governs every `Ingress`,
Traefik `IngressRoute`, Gateway API `HTTPRoute` and `Gateway` created **in a
project namespace**. Its binding selects only namespaces carrying
`scouterna.se/project`, so infra's own routes are never evaluated. Two rules,
both fail-closed:

1. **A project route must name a host.** A route that names none matches *every*
   host on the shared entrypoint, which is the same hijack by another route.
2. **Inside the reserved zone (`<ZONE>`), only project territory
   (`<APP_DOMAIN>`) may be claimed.** A project's own domains (`wsjdev.se`,
   `scoutid.se`, …) are never in scope.

The reserved zone and project territory are **two independent inputs**, not one
derived from the other, because infra and projects publish as siblings: infra
under `infra.<ZONE>`, projects under `app.<ZONE>`. That is what lets the policy
reserve the *whole* zone — including the apex and any infra host added later,
before anyone remembers to extend a list — while leaving project territory
untouched.

`IngressRoute` is the exception: its `match` is a free-form Traefik expression,
not a structured host field, so the rule cannot reason about it host-by-host and
is stricter instead. A project route must carry exactly one `Host()`, with no
`||`, no `!` and no `HostRegexp`, and every backtick-quoted value that falls
inside the reserved zone must be project territory. A project needing several
hosts writes several routes. Two Traefik-specific catch-alls are refused by
spelling rather than by hostname, because neither names the zone: a **trailing
dot** (``Host(`dex.infra.<ZONE>.`)`` — the matcher retries with the dot stripped,
so it routes the real host) and a **bare `*`** (``Host(`*`)`` returns true for
every request, an explicit special case in Traefik's matcher). A wildcard *inside*
project territory, ``Host(`*.app.<ZONE>`)``, is still allowed. Alternation and
negation are refused rather than parsed: ``Host(`shop.app.<ZONE>`) || PathPrefix(`/keys`)`` names a legitimate
host *and* matches every other one, so any check that is satisfied by the
presence of a good host is bypassable by appending it.

**Why: the shadow reaches the token-validation path, not just a victim's
browser.** Traefik routes by `Host` across every namespace on one shared
entrypoint, and router priority is by rule length — both tenant-settable
([traefik/values.yaml](../k8s/infra-manifest/traefik/values.yaml),
[the tenant AppProject](../k8s/argocd/projects/_project-gitops.yaml.example)
whitelists `Ingress` and `IngressRoute`). A tenant route for
``Host(`dex.<HOST>`) && PathPrefix(`/keys`)`` outranks Dex's `/` route, and TLS
needs no attacker certificate because the `websecure` entrypoint terminates TLS
itself (`--entryPoints.websecure.http.tls=true`) and picks the real `dex-tls`
from its store by SNI. The API server fetches
`https://dex.<HOST>/.well-known/openid-configuration` and then
`https://dex.<HOST>/keys` to validate every Dex token
([jwtauthenticator/dex.json](../infra/jwtauthenticator/dex.json)), so a hijacked
`/keys` lets a tenant serve its own JWKS and mint a self-signed token with
`groups: ["Scouterna:Webservices Infra"]` — the group bound to cluster-admin.
That is a tenant→cluster-admin escalation with **no victim and no GitOps**. The
same shadow also intercepts a real admin's `id_token` at
`headlamp.<HOST>`/`grafana.<HOST>` (the originally identified risk).

The by-hand path runs through `Ingress` specifically: `ClusterRole/admin`, which
a project's developers hold in their own namespaces, grants `create` on
`ingresses` but nothing on `traefik.io`. `IngressRoute` is reachable through a
project's own GitOps repo, which the project also controls. Both paths are
covered here because both end at the same router table.

**Why a route must name a host at all.** Reserving hostnames only constrains
routes that *name* one. Traefik's default priority is the rule's length, an
explicit priority overrides it, and the higher value wins — so
``PathPrefix(`/keys`)`` with `priority: 100000`, naming no host, outranks Dex's
router for every host including `dex.<HOST>` while naming nothing reserved. The
`Ingress` equivalent is a rule with no `host` plus
`traefik.ingress.kubernetes.io/router.priority`. A catch-all router on a shared
entrypoint has no legitimate tenant use, so requiring a named host closes the
class rather than the instance — and once a host is named, priority stops
mattering, because a router can only win requests its rule already matches.

`spec.defaultBackend` is refused outright rather than checked, because it has no
host to check: Traefik routes it as "all unmatched requests", and its own
documentation warns that its priority may need lowering so it does not satisfy
requests meant for other ingresses. It is therefore rejected even when the same
`Ingress` carries a perfectly legitimate host rule alongside it.

**Why in-cluster admission, and not the guardrail first agreed.** The agreed
mitigation was a reserved-hostname check shipped in a future project
starter-template, running in each project's own repo CI. That does not defend the
by-hand `kubectl apply` path, and this repo's CI cannot see project routes at all
(projects deploy from their own GitOps repos or by hand). Only in-cluster
admission enforces on every path. This **amends entry 8**, which recorded that no
`ValidatingAdmissionPolicy` was deployed and that the by-hand gap rested on RBAC
and review; for hostnames it now rests on admission.

**Rejected.** *Dropping the routing kinds from the tenant AppProject so infra
provisions every route* — too much standing load on a volunteer infra team, and
it does not stop a by-hand apply either. *Nesting project territory inside the
infra hostnames* (infra on `<ZONE>` directly, projects on `app.<ZONE>`) — then
every legitimate project hostname contains a reserved hostname as a substring,
which forces the free-form `IngressRoute` rule to choose between rejecting
legitimate project routes and accepting a bypass. Siblings remove the choice.
*A HostRegexp allowance for projects* — a project has no need to match hostnames
by regex, and a regex host can shadow one without ever naming it literally.
*Reserving only the exact current infra hostnames* (`dex`, `headlamp`, `grafana`)
— a new infra app added later would be unprotected until someone remembered to
extend the list.

**Not covered, deliberately.** `IngressRouteTCP` and `IngressRouteUDP` match on
`HostSNI` and are **not** in this policy. They are unreachable today because the
tenant AppProject omits them and `admin` does not cover `traefik.io` — RBAC, not
admission, is what stops them. Whoever adds either to the tenant AppProject must
extend this policy in the same change.

**Cost, accepted.** The first admission policy in the cluster. It is CEL only, no
webhook and no controller to run or keep alive, so it adds no failure mode of its
own beyond `failurePolicy: Fail` on the four route kinds in project namespaces —
which is the intended behaviour. Projects also lose Traefik's more expressive
match syntax (alternation, negation, regexp hosts) on `IngressRoute`; one route
per host is the supported shape.

## 23. The `files-shared` account key is kept out of tenant namespaces

**Current.** The `files-shared` StorageClass
([`storageclass/files-shared.yaml`](../k8s/infra-manifest/cluster-infra/storageclass/files-shared.yaml))
sets `secretNamespace: kube-system`, so the Azure Files account key the CSI driver
writes for each provisioned share lands in `kube-system`, not in the PVC's own
namespace.

**Why.** Without it, `file.csi.azure.com` writes the key to a Secret named
`azure-storage-account-<name>-secret` **in the PVC's namespace** (the driver's
default), where a project's `admin` can read it. That key is **account-wide** and
bypasses Azure RBAC, and the driver reuses one storage account for every
`files-shared` PVC in the resource group ([entry 18](#18-persistent-state-has-four-tiers-and-a-disk-is-the-last-one)
is the tier). So one project could read the key from its own namespace and reach,
overwrite or delete **every other project's** share over the Files data plane —
the tier's neutral-name portability was fine, its isolation was not. Moving the key
to `kube-system` removes that read path: a namespace `admin` has no access there,
and the CSI node plugin mounts as a cluster component, so shares still mount.

**Residual, accepted.** One account-wide key still exists, in `kube-system`, and
the shared account is reachable over its public endpoint. Reaching the key now
requires `kube-system` (i.e. the node), and on a single-node cluster node access is
already total compromise — the same premise [security.md](security.md) §1 sets out,
not a new exposure. The account is created in the node resource group by default,
so the share itself does **not** survive a cluster teardown; its contents come
back from Velero's file-copy backup in the durable backup account (entry 30).

**Rejected: per-project storage accounts.** Would need one StorageClass per project
(the class pins at most one `storageAccount`, which must pre-exist) or a per-project
`storageAccount` threaded through the project template plus a Bicep-created account
each — real standing machinery on a volunteer infra team, for a tier no project uses
yet. Deferred until a project needs it.

**Rejected for now: no key at all.** `storeAccountKey: false` (the node's kubelet
identity fetches the key at mount) or full Azure Files Workload Identity
(`Storage File Data SMB Share` role, no key Secret anywhere) removes the standing
credential entirely. Both need a role grant to the node/workload identity and
test-cluster verification; this is the right closure **when the tier gets real
use**, and is the escalation from this entry rather than a competing choice.

**Upgrading a cluster that already has `files-shared`: delete the class once.**
StorageClass `parameters` are immutable, so ArgoCD cannot apply this change to an
existing class. The `cluster-infra` sync fails on that one resource with
`parameters: ... field is immutable` and keeps retrying, while the app shows only
`OutOfSync` and a sync that stays `Running`. After the change is on the branch
ArgoCD reads:

```bash
kubectl delete storageclass files-shared    # ArgoCD recreates it within seconds
kubectl get storageclass files-shared -o jsonpath='{.parameters}'   # expect secretNamespace
```

Deleting a StorageClass does not touch existing PVs or PVCs. It also does **not**
move their keys: the driver writes the secret's namespace into each volume's ID at
provisioning time, so a volume created before this change keeps its key in the
tenant's namespace until it is re-provisioned. A fresh install needs none of this.
The same applies to any later change to any StorageClass's `parameters`.

**Verified live on the test cluster (2026-09-17, driver v1.35.6).** The immutable
failure and the delete-and-recreate above were both observed. One `files-shared`
PVC each in `proj-wsj27-dev` and `proj-wsj27-staging` shared a **single** storage
account, confirming the premise. The one key Secret existed only in `kube-system`,
and neither project namespace held one. Both PVs recorded `kube-system` as their
secret namespace, and each pod read and wrote its own share. `kubectl auth can-i`
as the project's group returned `no` for the key Secret, for listing secrets
cluster-wide, and for reading PVs. To re-verify, repeat that and check
`kubectl get secret -A | grep azure-storage-account` lists `kube-system` only.

## 24. The shared Postgres runs on Premium SSD v2; everything else stays on Standard SSD

**Current.** `disk-premium`
([`storageclass/disk-premium.yaml`](../k8s/infra-manifest/cluster-infra/storageclass/disk-premium.yaml))
is `PremiumV2_LRS` at 3,000 IOPS / 125 MB/s, the baseline included in the price.
The shared Postgres uses it. Every other disk PVC stays on `disk-standardssd`.

**Why Postgres.** A database waits on one WAL flush per commit, so write
latency, not read throughput, is what makes it feel fast. Measured on fresh
32 GiB disks on the live node (2026-09-26):

| | `disk-standardssd` (E4) | `disk-premium` (v2) |
|---|---|---|
| 8 kB write + `fdatasync`, mean / p99 / p99.9 | 1.64 / 11.1 / 26.6 ms | 0.72 / 1.6 / 4.2 ms |
| random 8 kB write, 16 deep | 610 IOPS | 3,105 IOPS |
| pgbench TPC-B, 1 / 16 clients | 392 / 816 tps | 584 / 1,437 tps |
| random 8 kB read, 16 deep | **14,271 IOPS** (host cache) | 3,563 IOPS |

The price is about the same. v2 is billed per GiB rather than rounded up to a
tier: 32 GiB is ~24 SEK/month at list price against 22.85 for an E4.

**Why not everything.** Standard SSD PVCs get the VM's ReadOnly host cache,
while v2 has none, so v2 loses cached random reads by 4x (last row). Prometheus,
Loki, the telemetry store, Grafana and Alertmanager are read-heavy and their data
is derived, so they would give up the one thing they use.

**Rejected: Premium SSD v1**, which this class used to be. v1 performance scales
with size: at 32 GiB (P4) it is 120 IOPS / 25 MB/s, a quarter of the E4 it would
have replaced, and 200 MB/s takes a 1 TiB P30.

**Not a reason either way: Standard SSD operation charges.** They look large on
paper, but the bill for 17–25 September 2026 showed ~3 SEK/month across all six
data disks, because the host cache absorbs most operations.

**Also examined: the OS disk** (P10, 206 SEK/month, the largest disk line). AKS
exposes no OS-disk SKU, only `Managed`/`Ephemeral` and a size. Ephemeral needs
`Standard_D4ds_v6`, which costs 354 SEK/month more to remove a 206 SEK disk. It
stays.

**Backups: v2 snapshots are slow but Velero waits for them.** A v2 snapshot
copies in the background, and snapshots of one disk are copied one at a time.
At 32 GiB it took ~16 minutes to reach `readyToUse`, against seconds for
Standard SSD. Velero waits for that under `itemOperationTimeout` (4 h), not the
10-minute `csiSnapshotTimeout`, so the weekly backup just runs longer. Restoring
a v2 snapshot gives a disk that mounts at once and is slower until it has
hydrated.

**Upgrading a cluster where `disk-premium` is still v1: delete the class
before anything uses it.** The parameters are immutable, as in
[entry 23](#23-the-files-shared-account-key-is-kept-out-of-tenant-namespaces), so
run `kubectl delete storageclass disk-premium` and check the recreated class shows
`PremiumV2_LRS`. **Order matters:** a PVC created while the old class exists is
provisioned as v1 and stays v1. Move the Postgres onto the class only after
that check.

**Verified live (2026-09-26, AKS 1.36, Velero 1.18.1).** The numbers above, plus a
Velero `Backup` of a namespace holding an E4 and a v2 PVC: `Completed`, 2/2
snapshots, no errors, in 12 minutes. A PVC restored from the v2 snapshot mounted
in 34 s with its data intact. To re-verify, run `pg_test_fsync` inside the
Postgres pod. It should report about 0.7 ms for `fdatasync`; a result near
1.6 ms means the volume is not v2.

## 25. Dashboards read old data from the bucket, not from Prometheus

**Grafana's default datasource is Thanos, and the Prometheus sidecar serves only
the last two days.** Anything older is read from the bucket, where the compactor
has merged Prometheus's 2h blocks into larger ones.

**Why: at long ranges the cost is the number of blocks.** The sidecar needs
Prometheus to cut 2h blocks and never merge them — the operator sets
`--storage.tsdb.min-block-duration=2h` and `max-block-duration=2h` whenever the
sidecar is on. So seven days is 84 blocks, and a query opens every block's index
before it finds anything: a 7d query that matched no series still read 728 MB
(entry 11). With Prometheus at `2Gi`, a 7d dashboard saturated its disk for as
long as it stayed open, and a cluster-wide panel never finished.

The legacy `webservices` cluster made the cause plain. Its Prometheus runs the
same chart with the same 15d retention, 12 GB cap, 32 GiB Standard SSD and the
same `600Mi` limit entry 11 raised here — but no sidecar, so it merges its own
blocks up to 18h. Measured 2026-09-27, read-only on both:

| | legacy (no sidecar) | this cluster |
|---|---|---|
| blocks overlapping the last 7d | 13 | 84 |
| active series | 46.7k | 115k |
| 7d cluster-wide memory panel | 1.0 s | timed out at 2m after reading 17.7 GB |
| 7d CPU of one pod | 0.5 s | 25-43 s |

Memory is not the difference: the legacy Prometheus has less of it.

**Thanos alone did not fix it.** thanos-query asks every store whose time range
overlaps the query, and the sidecar advertised all 9.6 days Prometheus held. The
same 7d queries through thanos-query, one at a time:

| query | time | read from the Prometheus disk |
|---|---|---|
| one pod, all stores (what the Thanos datasource did) | 49 s | 5.98 GB |
| one pod, bucket only (`storeMatch[]`) | 0.2 s | 0 MB |
| cluster-wide, bucket only | 1.2 s | 0 MB |
| cluster-wide, bucket only, 5m resolution | 0.4 s | 0 MB |

The bucket-only answers matched the full ones except for the most recent hours
(1,902 of 1,924 points), which the bucket does not have yet. That recent part is
what the sidecar still serves.

**So three settings:**

- `prometheusSpec.thanos.minTime: -2d`. The sidecar advertises two days; older
  queries go to the store gateway. Two days read from Prometheus was measured fast
  once entry 11 gave it page cache, and two days also leaves the bucket that much
  margin if uploads stall.

  *No longer fast, 2026-11-04:* two days of blocks have outgrown that page
  cache, and a 7d dashboard through Thanos reads about 5 GB a minute from
  Prometheus's disk. Accepted; see entry 11.
- **Thanos is Grafana's default datasource.** Dashboards pick their datasource
  through a variable that defaults to the default, so all of them move. The
  chart's own `Prometheus` datasource stays for dashboards that pin its uid,
  and selecting it for a long range brings the old behaviour back — bounded by
  entry 11's one-minute guards.

  *Corrected 2026-10-30:* only the chart's dashboards moved. The ones vendored
  into this repo had `Prometheus` saved as their variable's value, and kept
  using it. In a measured 7d session they read about 5 GB a minute from
  Prometheus's disk, each direct query taking ~36 s (entry 11). They now save
  `default` too.
- `thanos-query --query.auto-downsampling`. The bucket keeps raw samples for 10
  days and the 5m and 1h tiers for longer (entry 19); Thanos reads only raw data
  unless a query allows a coarser resolution. This is the one setting whose effect
  could not be measured: the bucket's oldest data was 9.6 days old.

Prometheus's own retention is unchanged, so its alert rules and anyone querying it
directly still see 15 days.

**Rejected:**

- *A shorter Prometheus retention.* It would narrow the sidecar the same way, but
  also every rule and direct query, and reopen entry 19. `minTime` limits only what
  the sidecar serves.
- *Letting Prometheus merge its own blocks.* That is what the sidecar requires off;
  turning it on means giving up the sidecar's uploads.
- *A faster disk.* The VM caps all its disks together at 212 MB/s, against the
  122 MB/s Prometheus's disk reached: at most about 1.7x, and every refresh would
  still re-read everything.
- *More memory.* Caching 15 days of blocks would take about 10 GB of a 16 GB node.

## 26. A private project repo is read with a per-repo deploy key

**Current.** When a project's GitOps repo is private, ArgoCD reads it with a
read-only SSH deploy key on that one repo. Infra generates the key and seals the
private half into a project-scoped ArgoCD repository Secret in `argocd`,
committed as `k8s/projects/<project>/infra/sealedsecret-argocd-repo.yaml`. A repo
admin adds the public half on GitHub. Nobody keeps the private key. The recipe is
in [onboarding.md](onboarding.md#a-private-repo). Proven live 2026-09-29 with
`proj-scoutid` staging.

**Why.** It is the narrowest credential GitHub offers: one repo, read-only,
belonging to no person and never expiring. Revoking it is one click on GitHub.
The `project` field limits it to that project's AppProject, so another project
cannot point an Application at the repo and borrow it. It needs no new mechanism,
because `project-infra` already applies `sealedsecret-*.yaml`. That does mean
`project-infra` now writes into `argocd`, but it can already create RoleBindings
in any namespace, so its reach does not grow.

**Rejected:**

- *An HTTPS personal access token.* It belongs to a person, stops working when
  they leave, and a classic token reads every repo they can.
- *A GitHub App as an org-wide `repo-creds` template.* One credential covers every
  repo it is installed on, and setting it up needs an org owner. **Revisit** once
  several projects have private repos, where one App would replace a key per repo.
- *An `ExternalSecret` from Key Vault.* It would add `argocd` to the `azure-kv`
  store, and store membership grants the whole vault (entry 7).
- *A Secret created by hand.* It is not in Git, so a rebuild loses it.

**Cost, accepted.** The repo's contents stay private, but its URL is written into
this public repo in `gitops.yaml` and the AppProject.

## 27. Dev environments may follow a moving image tag through ArgoCD Image Updater

**Current.** ArgoCD Image Updater runs in `argocd` (`infra-apps/argocd-image-updater.yaml`).
Infra registers a project's **dev** Application in
`infra-manifest/argocd-image-updater/registrations/<project>.yaml`, naming the
Application exactly and the moving tag per image (`:dev`) with the `digest`
strategy. When the tag moves, the updater writes the new digest to the
Application's `spec.source.kustomize.images`; the Application auto-syncs and the
pod rolls. The `project-gitops` ApplicationSet ignores that one field
(`ignoreApplicationDifferences`) so it does not undo the write. First used for
`proj-wsj27-dev`.

**Why.** A project developer asked to push to the app repo and see it running in
dev, touching neither the project's GitOps repo nor any Kubernetes tool. J26 already
worked this way on its own cluster.

**Dev only.** The deployed digest lives on the live Application, not in Git, so Git
no longer says exactly what runs. That is acceptable where the point is "the
latest build"; in prod, a pinned tag in Git stays the record.

**The requirements it puts on an environment.** The path must be a Kustomize
directory — the updater writes to `kustomize.images` and cannot edit plain YAML —
and the environment must be `automated`, or the new digest is recorded and never
rolled out. For a dev that should still keep hand edits, `gitops.yaml` gained an
optional `selfHeal: false`.

**Cost, accepted.** The chart's RBAC lets the controller **patch every Application
in the cluster** and **read every Secret in `argocd`**, including repository
credentials. An Application patch can change its project or source, so the
updater sits inside ArgoCD's own trust boundary. It is an upstream Argo project
component run with its defaults, and the registrations are infra-owned: a project
cannot create an `ImageUpdater`, and each names one Application exactly.

**Rejected:**

- *The app's CI commits the new tag to the project's GitOps repo.* Pure GitOps,
  but the app repo's CI then needs write access to the GitOps repo, which includes
  the prod paths — and the developer asked not to touch that repo at all.
- *Git write-back by the updater.* It needs a write-capable deploy key in the
  cluster, undoing entry 26's read-only key.
- *`:latest` plus `imagePullPolicy: Always` and a restart.* ArgoCD cannot see a
  moving tag move, so nothing restarts without `kubectl`.


## 28. Onboarding needs no Azure account: shared project credentials are sealed

**Current.** A credential that infra and a project must both hold is generated
once and sealed twice, and both halves are committed to this repo: infra's half
beside the service that uses it, the project's half in
`k8s/projects/<project>/infra/`. Two credentials work this way: a database
password (`scripts/new-project-db.sh`) and the client secret of a project's own
Dex client. Key Vault holds only secrets created at install time for the platform
itself. The recipes are in [onboarding.md](onboarding.md).

**Why.** Onboarding a project should need a GitHub account and cluster access,
which the infra team already has through Dex, and nothing in Azure. The vault uses
RBAC authorization, so Owner and Contributor on the subscription do not grant
secret access. Writing a Key Vault secret needs Key Vault Secrets Officer, which
two people hold. Putting both halves in one repo means one PR onboards the project,
and a rotation is one commit, so the two halves cannot drift apart.

**Rejected:**

- *Key Vault + ESO for infra's half.* This was the first ScoutID staging Dex
  client, replaced the same day. It gated onboarding on a Secrets Officer, while
  the project's half was sealed anyway.
- *The project's half in the project's own GitOps repo.* Every rotation then
  needs a commit in two repos, owned by different people, in step.

**Cost, accepted.** The project's namespace admins can read their half. That is
their own client's secret, and it only lets them act as that client. Dex admits
the whole Scouterna GitHub org for every client, because its connector filter is
shared by all of them, so a project's identity provider must check team
membership itself.

## 29. A project ships its dashboards from its own repo, into a folder named for its namespace

**Current.** A project adds a Grafana dashboard as a ConfigMap in its own GitOps
repo, labelled `grafana_dashboard: "1"` and annotated
`grafana_folder: <its namespace>`. The Grafana sidecar already watches every
namespace; it writes each dashboard into a subdirectory named by the annotation,
and Grafana turns each subdirectory into a folder
(`foldersFromFilesStructure`). Infra's dashboards carry no annotation and stay in
General. A `ValidatingAdmissionPolicy` (`project-dashboard-folder`,
`k8s/infra-manifest/cluster-infra/admissionpolicy/`) rejects a labelled ConfigMap
in a project namespace unless the annotation equals that namespace. Its binding
uses the same `scouterna.se/project` selector as entry 22. The recipe is in
[onboarding.md](onboarding.md).

**Why.** Everyone outside `webservices-infra` is a Grafana Viewer, so a project
cannot save a dashboard in the UI. Without the annotation, every dashboard shares
one flat directory keyed by filename, so two projects using `dashboard.json`
overwrite each other without an error. The annotation must be enforced, not just
agreed, because the sidecar treats it as a path: it uses an absolute value as it
is and joins a relative one, so `../` escapes the base directory. A namespace
name can contain neither.

The sidecar watches ConfigMaps only (`resource: configmap`, previously `both`).
A project may commit SealedSecrets (entry 21), and the controller copies the
template's labels onto the Secret, so a labelled Secret would load a dashboard
that the policy never saw.

**Rejected:**

- *A convention without enforcement.* A project could write into another
  project's folder, or anywhere the sidecar can write.
- *A `MutatingAdmissionPolicy` that stamps the annotation.* Projects would have
  nothing to write, but the live object would differ from Git without anyone
  seeing why, and a project that set its own value would stay OutOfSync forever.
- *One folder per project instead of per namespace.* It needs the project name
  derived from the namespace. `proj-wsj27-prod` and `proj-wsj27-staging` as two
  folders costs nothing.
- *An Editor role for project teams.* Dashboards written in the UI live only in
  Grafana's database, outside review and outside a rebuild.

**Not solved.**

- **A folder is not access control.** Every Viewer sees every folder, and can
  query any namespace's metrics and logs; a dashboard's queries are not checked
  against the viewer. Explore is Editor-only, which narrows the UI, not the data
  (onboarding.md, Grafana). Per-team folder
  permissions need GitHub team sync, a Grafana Enterprise feature.
- **Dashboard `uid`s are global.** A project reusing an infra dashboard's uid
  can shadow it. The policy language has no JSON parser, so a naming rule in
  onboarding.md is the only guard.
- **The Grafana ServiceAccount can still read Secrets in every namespace.** The
  chart hardcodes `secrets` in its ClusterRole whatever `resource` says; dropping
  it needs a committed ClusterRole via `rbac.useExistingClusterRole`.

## 30. `files-shared` volumes are backed up by file copy

**Current.** Velero's node-agent runs (`deployNodeAgent: true`,
[`velero/values.yaml`](../k8s/infra-manifest/velero/values.yaml)), and the
volume policy
([`schedules/volume-policy.yaml`](../k8s/infra-manifest/velero/schedules/volume-policy.yaml))
sends every `file.csi.azure.com` volume to `fs-backup`. Both schedules use it.
Kopia copies the share's files into the same `velero` container in the durable
backup account that already holds the backups. `disk-*` volumes keep their CSI
snapshots.

**Why.** `files-shared` is the only tier that holds files without spending an
attach slot (entry 18), so it is where a project's file state goes when a disk
PVC is ruled out. Its contents were never backed up. That was not a decision:
`deployNodeAgent: false` came with the initial install, entry 17 assumed the
opposite until 2026-09-19, and the docs then described the gap as "regenerable
state". It held for the first PVC, a cache rebuilt hourly. It does not hold for
the next one, a CMS's uploaded media (`wsj27-cms-media`).

**Cost.**

- **Blob:** the copied data, deduplicated and incremental after the first run.
  Cents per GB a month.
- **Azure Files operations:** after the first run, Kopia lists the tree and reads
  only changed files. That is roughly one operation per file per backup, so a
  daily backup of 10,000 files is about 300,000 operations a month: an estimated
  $2, less than the smallest disk (entry 18). A few hundred files cost cents.
  Sundays run twice, because `weekly-full` covers the same volumes.
- **Node:** one node-agent pod per node (requests 50m / 128Mi). For each volume
  it backs up, it starts a short-lived pod in `velero`. No attach slot.

**What the node-agent can reach.** It runs as root, not privileged, with hostPath
mounts of `/var/lib/kubelet/pods` and `/var/lib/kubelet/plugins`, so it can read
every pod's volumes on the node, ServiceAccount tokens included. That grants no
new power: it runs as the `velero` ServiceAccount, which the chart binds to
`cluster-admin`.

**How it authenticates.** The node-agent runs as the `velero` ServiceAccount and
carries the `azure.workload.identity/use` label. Velero copies that label onto
the backup and restore pods it spawns, so they reach Blob through the same
managed identity. Without the label, those pods have no credential.

**Rejected:**

- *A VolumeSnapshotClass for `file.csi.azure.com`.* Share snapshots stay in the
  share's own storage account, which is in the node resource group (entry 23).
  They would be lost with the share in a teardown, the case a backup is for.
- *Azure Backup for Azure Files.* It needs a Recovery Services vault and is
  priced per protected share. It would also have to protect a storage account
  that the CSI driver creates in the node resource group, outside Bicep.
- *Moving the data to a `disk-*` PVC.* Each one spends an attach slot from a
  budget that is already half used (entry 18).
- *File copy for every volume.* Disk snapshots are point-in-time and cost no
  operations. Only Azure Files lacks a snapshot path that survives a teardown.

**Not solved.**

- **Only mounted volumes are copied.** The node-agent reads the volume through
  a running pod's mount. A `files-shared` PVC that no pod mounts at backup time
  is skipped without an error.
- **Not point-in-time.** Files are read from the live share, so a file being
  written during the backup can be captured half-written. That is acceptable for
  file state, and SQLite on this tier is already ruled out (entry 18).
- **The Kopia repository key is Velero's static default.** Anyone who can read
  the `velero` container can decrypt the copies. That is no new exposure: the
  same container already holds every backed-up `Secret`, readable to the same
  people. The default is kept on purpose, so that a rebuilt cluster can read the
  repository without a separately preserved key.

## 31. Commit titles are Conventional Commits, checked on the PR title

**Current.** Every commit subject on `main` is `type(scope): subject`, with the
types listed in `CLAUDE.md` ("Commit titles"). The
[`commit-title`](../.github/workflows/commit-title.yml) workflow runs
[`scripts/check-commit-title.sh`](../scripts/check-commit-title.sh) on the PR
title, and again on the subjects of every push to `main`.

**Why.** `main` is the change log of a live cluster. The type makes it skimmable
during an incident ("what `fix`ed or `feat`ured near Velero last week?"). It also
separates changes to what ArgoCD applies from documentation and CI. Plain
sentences were consistent in wording, but nothing marked the kind of change, and
a push straight to `main` carried no PR number and no review.

**Why the PR title.** Merges are squash-only with `PR_TITLE` as the subject, so
the title is the only part that reaches `main`. The workflow also runs on
`edited`, so fixing a title re-runs the check without a new push.

**Rejected:**

- *Linting every commit on the branch.* The squash discards those commits. It
  would also reject the `Merge branch 'main'` commits that branches use to catch
  up, since force-pushing dismisses approvals.
- *A ruleset commit-message rule.* It would live only in GitHub settings,
  invisible in the repo. The `webservices-infra` bypass, the path that the
  unchecked commits took, skips it anyway.
- *A local `commit-msg` hook.* Hooks are opt-in here, and branch commits do not
  reach `main`.
- *A fixed list of scopes.* Every new service and project would need an edit to
  the list. A free lowercase scope is enough to filter by.

**Not solved.**

- **The check is advisory** until `commit-title` is a required status check in
  the `main` ruleset.
- **A push straight to `main` is only flagged afterwards.** The push run goes
  red, but the commit is already live. Only removing the bypass prevents it.
- **Earlier history is not rewritten.** Commits before this entry use plain
  sentences.

## 32. Dev and staging may run on one spot node, and wait out an eviction

**Current.** `infra/aks.bicep` has a second pool, `spot`. It is one
`Standard_D2ads_v6` spot VM in zone 1 with an ephemeral OS disk,
`scaleSetEvictionPolicy: Delete`,
`spotMaxPrice: -1`, `maxPods: 30`, and the autoscaler on with `minCount 0` /
`maxCount 1`. The `system` pool is unchanged, and it still runs the platform, the
shared Postgres and every production and group namespace. A workload runs on the
spot node only if it opts in from its own manifests, with a toleration and a
*required* node affinity for `kubernetes.azure.com/scalesetpriority=spot`
([onboarding.md](onboarding.md)). The planned first opt-in is
`proj-wsj27-dev`, in its own repo. Tracked in issue #73.

**Why.** The single core node was 86% reserved on CPU and 81% on memory
(2026-10-16), while actual use was about 14% of the CPU. The next regular node
would double the compute bill. Dev and staging can be down for a while without
anyone being hurt, and a 2-vCPU spot VM costs about a fifth of the regular price
(about $14/month against $78, Sweden Central, October 2026).

**Wait, not fall back.** The affinity is *required*, so after an eviction the
opted-in pods stay `Pending` until a spot node is back. They do not move to the
core node. Kubernetes never moves a pod back once capacity returns, so a fallback
would slowly fill the core node with dev, and dev would end up causing the next
core-node purchase.

**The autoscaler is an exception to "scaling is a reviewed change", and only on
this pool.** With eviction policy `Delete`, an evicted VM is gone, and a pool
without the autoscaler stays one node short for good. With it, the `Pending`
pods bring the node back when Azure has capacity again. `maxCount` is the
reviewed number (`spotMaxCount` in the bicepparam). The autoscaler cannot grow
past it, so it cannot buy anything nobody approved. `minCount 0` means the pool
costs nothing while nobody has opted in. The core pool stays manual, for the
reasons in issue #73: the autoscaler reacts to unplaceable pods, not to load, so
on this cluster it would turn every new deployment into an unreviewed purchase.

**Why these settings.**
- `spotMaxPrice: -1` means Azure evicts only when it needs the capacity, never
  because the price moved.
- `maxPods: 30`: AKS reserves kubelet memory per pod slot, about 2.4 GiB on the
  110-slot core node. At 30 slots the reserve is about 0.65 GiB, which matters
  on an 8 GB VM. Thirty slots are far more than one project's dev needs.
- Zone 1 is the same zone as the core pool, for the reasons in entry 15.
- **Ephemeral OS disk, so the size has a local disk.** The pool started as
  `D2s_v6` with the shared 128 GiB managed OS disk. AKS makes that a Premium
  P10: $21.68/month, more than the VM's $14.45. `D2ads_v6` costs $2 more and
  puts the OS disk on its local NVMe for nothing: about $16/month against $37.
  That is the reverse of the core node's sums in entry 24. The node keeps
  nothing worth persisting, since eviction deletes it anyway. The OS disk is set
  to 64 GiB. Microsoft advises leaving the size unset for NVMe placement, but
  AKS then defaults to 128 GiB, and the first deploy failed with
  `VMCannotFitEphemeralOSDisk` because the NVMe holds 110 GiB. The node uses
  about 24 GiB. Spot discounts are a flat 82% on nearly every 2-vCPU size here,
  so the VM size alone saves at most a few dollars.

**Platform DaemonSets need the toleration too.** Alloy (logs) and the Velero node
agent (`files-shared` backups, entry 30) carry the spot toleration. Without it
they skip the spot node without any error: logs from spot pods would never reach
Loki, and their volume backups would fail. Node exporter already tolerates every
`NoSchedule` taint.

**The pool is its own `agentPools` resource, not a second `agentPoolProfiles`
entry.** The first version listed `spot` next to `system` in the cluster's
`agentPoolProfiles`. The what-if then failed preflight: *"Adding agent pools to an
existing cluster is not allowed through managed cluster operations."* That array
can only create pools when the cluster itself is created. Any pool added later is
a `managedClusters/agentPools` child resource. With that change, the what-if
created only the new pool and left `system` unchanged.

**Drilled on 2026-11-22, with a single-replica opted-in Deployment in
`user-hakan-persson`.**
- With the pool at zero nodes, the Pending pod triggered a scale-up from 0 to 1
  nodes. The pod was running about 1.5 minutes later.
- The node had the spot taint and was in zone 1. It offered 7.0 GiB of memory
  and 1.9 CPU to pods. Alloy, the Velero node agent and node exporter all
  started on it.
- `az vmss simulate-eviction` at 21:46:11 UTC evicted the pod. Its replacement
  went `Pending` and did not move to the core node. The VM was deleted, the
  autoscaler created a new one, and the pod was running again at 21:48:56,
  about 2¾ minutes after the eviction. Alloy and the node agent came back with
  it.
- Nothing reached Slack. The only alert raised was info-level, which goes to the
  null receiver.

Not covered by the drill: logs from a spot pod arriving in Loki, and a
`files-shared` backup of a pod on the spot node. The test pod wrote no logs and
had no volume. The `proj-wsj27-dev` pilot is the first real test of both.

**What is accepted in this first version.**
- **Opt-in is per workload.** A forgotten toleration quietly runs the pod on the
  core node. The planned fix is an admission policy that places every pod in a
  namespace marked in the project template. It is left out until the pool has
  proved itself.
- **Evictions are routine and silent; only a node that does not come back
  alerts.** In the first week with wsj27 staging (25–30 November 2026) Azure
  evicted the VM nine times. Each lived 12h45–14h09, whatever the time of day,
  and staging was down 3–8 minutes each time. An alert per eviction would fire
  twice a day and ask nothing of anyone. `SpotWorkloadUnscheduled` fires instead
  when opted-in pods have had no node for 10 minutes; a new node took about 3
  minutes. It watches *unscheduled*, not `Pending`, because `Pending` also
  covers a project's failing image pull. The built-in `KubePodNotReady` would
  catch the same thing at 15 minutes, but per pod and without naming the cause.
  Prometheus has no eviction metric. The Activity Log has one (`evictSpotVM`),
  and it is the place to count them.
- **The node-failure overcommit alerts are off.** `KubeCPUOvercommit` and
  `KubeMemoryOvercommit` check whether the pods' requests would still fit after
  losing the largest node. A one-node cluster skips them. With the spot node up,
  they counted its 1.9 CPU and 7.0 GiB as spare room and fired 10 minutes into
  the drill: requests exceeded that room by 0.95 CPU and 4.7 GB. That room is not
  real, since only opted-in pods may use the spot node. With one core node the
  check had nothing to say anyway, and #72 covers capacity per pool.
- **Capacity percentages shift.** The governance alerts divide by allocatable
  summed over *all* nodes, so the spot node makes every namespace look smaller
  relative to the core node. Per-pool capacity is issue #72.
- **No `disk-*` PVCs on spot.** A zonal disk would follow the pod, since both
  pools are in zone 1, but a dev environment that needs block storage asks first
  (entry 18).

## 33. Prometheus scrapes the control plane with its own rotating token, not a token Secret

**Current.** `kube-prometheus-stack` sets
`prometheus.serviceAccount.createTokenSecret: false` and
`prometheus.controlPlaneScrapeClass.enabled: true`. The kubelet, API server,
CoreDNS and etcd ServiceMonitors select that scrape class, which reads the
Prometheus pod's projected service account token from
`/var/run/secrets/kubernetes.io/serviceaccount/token`. The kubelet rotates that
token, and it dies with the pod.

**Why not the chart default.** From chart 90.x the control-plane ServiceMonitors
authenticate through a Secret, and the chart creates one of type
`kubernetes.io/service-account-token` for them. Such a token never expires. It
grants what the Prometheus ServiceAccount has: cluster-wide read of Pods (their
whole spec, env values included), Services, Endpoints, Nodes and Ingresses. It
would also sit in the `monitoring` namespace, which the `weekly-full` Velero
backup copies into durable storage. That is the credential type this repo
otherwise refuses to create (see [onboarding.md](onboarding.md) on developer
access). The scrape class gives the same scrapes with the credential Prometheus
already holds.

**What would change this.** The chart notes that scrapers which read these
ServiceMonitors but do not support scrape classes, such as Grafana Alloy's
`prometheus.operator.servicemonitors`, still need the Secret. Our Alloy collects
logs and events only. If it ever scrapes ServiceMonitors, give it its own
credential rather than turning the Secret back on.

## 34. The sealing certificate is published, and only infra reaches the controller

**Current.** The Sealed Secrets certificate is committed as
`k8s/access/sealed-secrets.crt`, and projects seal with `kubeseal --cert`. The
chart's `service-proxier` RoleBinding is off, and a NetworkPolicy admits only the
API server's proxy and Prometheus to the controller. How each path is closed:
[security.md](security.md) §6.

**Why.** The chart's default lets every logged-in user and every pod call the
controller, and its own values file calls that "very broad". The controller holds
the key to every sealed secret in a public repo, so a bug in its API would be
reachable from any project. Projects used that access for one thing: fetching a
public certificate. Ours does not change, because the sealing key is durable and
rotation is off, so a file does the same job. It also lets a project seal before
it has cluster access, or before its namespace exists.

**Rejected:**

- *Keep the chart default.* Costs nothing until the next bug in that API.
- *Narrow the binding to the onboarded teams.* `kubeseal` would work as before,
  but every onboarding would have one more list to edit, to hand out a file that is
  public anyway.
- *The chart's own `networkPolicy.enabled`.* It opens both ports to every source.

**Cost, accepted.** Projects lose `kubeseal --validate` and `--re-encrypt`. A bad
seal shows up as a `SealedSecret` that is not `Synced` in the project's namespace.
Replacing the sealing key now also means replacing the committed file and telling
the projects that keep their own copy. The certificate expires on 2036-07-20, and
`kubeseal` refuses to seal with an expired one.

## 35. Project exceptions alert from logs, when they persist

**Current.** The Loki ruler evaluates `ProjectExceptionsPersisting`
(`governance/loki-rules-project-exceptions.yaml`). It fires for a container in any
project namespace whose log has had a Python traceback
(`Traceback (most recent call last)`) with no gap over 75 minutes, for 105
minutes, as a `warning`. Like every project alert, it goes where the project
routes it (entry 36). The rule is a ConfigMap labelled `loki_rule`, which the Loki
chart's rules sidecar writes to `/rules/fake` (tenant `fake`, as
`auth_enabled: false`), and the ruler reads from local storage, not the bucket.
`LokiRulerNotDelivering` in `platform-health.yaml` fires if that rule is not
loaded, fails to evaluate, or has no Alertmanager.

**Why.** On 2026-12-14 a Scoutnet form change broke `wsj27-project-api`'s
scheduled cache refresh. The refresh loop caught the exception, logged one
`[ERROR]` line with no traceback every 30 minutes, and kept serving the old
cache. Nobody saw it until the node-image upgrade on 2026-12-15 restarted the pod
and the same code failed at startup, in prod. Nothing in the cluster read the
logs: every alert was a metric, and a caught exception moves none.

**A traceback, not an error level.** A traceback means the same in every Python
service, whatever its log format, and the projects' convention is that one means
a bug: broad catches log with `logger.exception`, and expected failures (an
upstream down, an invalid token) log a warning without one
([onboarding.md](onboarding.md#alerts-from-your-logs)). The 2026-12-14 bug printed
no traceback, so the rule alone would have missed it; the matching app change is
what closes that.

**The timing.** The expression is true from a traceback until 75 minutes after the
last one, and `for` restarts whenever it goes false.
- *Window over 1h.* project-api refreshes on the hour and decodes after a fetch
  of varying length, so the same hourly error can be a few seconds more than 60
  minutes apart. With `[1h]` the expression dips, `for` restarts, and an hourly
  error might never fire.
- *`for` 30 minutes over the window.* A burst of B minutes stays true for
  75 + B minutes. The node-image upgrade gives a burst of startup tracebacks while
  Postgres and ScoutID come back: about 10 minutes on 2026-12-01 and 2026-12-15,
  true for 85–86 minutes. `for: 105m` tolerates bursts up to 30 minutes; the
  2026-12-15 crash loop of `wsj27-project-api` was true for over 280.
- A single traceback, such as one failed request, never fires.

Project logs are about 0.2 MB an hour (0.9 at peak), so evaluating the rule every
minute is negligible.

**Rejected:**

- *Error-level lines (`[ERROR]`, `[CRITICAL]`).* Would have caught the 2026-12-14
  bug with no app change, but the format is per project, and in the 30 days before
  it WSJ27 logged about 280 expected error lines: Scoutnet timeouts, invalid OAuth
  codes.
- *Every traceback, at once.* Fires after most node-image upgrades, and on a single
  bad request. A pod that cannot start is already `KubePodCrashLooping`.
- *Rules owned by projects*, shipped from their repos like dashboards (entry 29).
  LogQL can read every namespace, so it needs an admission policy constraining
  the selector.

**Not solved.**

- **Python only, and only what is logged.** Another language's stack trace does
  not match. An exception swallowed without `logger.exception` stays invisible.
- **A ruler restart resets `for`.** Pending state is not persisted, so a Loki
  restart delays an alert by up to 105 minutes.

## 36. A project routes its own alerts; the platform channel is for the platform

**Current.** Alertmanager sends an alert whose `namespace` matches
`(proj|group|user)-.+` to `#webservices-project-alerts`, a channel all projects
share and infra does not watch, unless it carries `audience: platform`. Every rule
in `monitoring/governance/` says whom it is for. `platform` means infra acts, and
the alert reaches `#webservice-monitor-alerts` even when it is about a project
namespace. `project` means the project acts: `SpotWorkloadUnscheduled`, which
usually clears itself, and `ProjectAppNotSynced`, usually caused by the project's
own commit. Everything else from a project namespace is the project's too: the
chart's pod, Deployment, Job, volume, quota and `TargetDown` alerts, and
`ProjectExceptionsPersisting` (entry 35).

A project that wants its own destination adds an `AlertmanagerConfig` in each
namespace it cares about, by hand or from its GitOps repo. The operator puts each
one ahead of the root route's children with `continue: true` and adds a
`namespace=<its own>` matcher (`alertmanagerConfigMatcherStrategy` `OnNamespace`,
the default), so a project receives only its own alerts and the platform routes
still run after it. Its alerts therefore go to the shared channel as well, until
infra adds the namespace to the opt-out in that route. The kind is allowed in the
project AppProjects and `project-infra`, and to a namespace's `admin` through the
aggregated ClusterRole in `cluster-infra/rbac/`. The **Alerts** dashboard shows one
project namespace's firing and pending alerts, whether or not it has a receiver. The
`alert-routing` CI check asserts that every namespace under `k8s/projects/`
matches the regex, that the Loki rule and `ProjectAppNotSynced` use the same one,
and that every governance rule has an `audience`.

The global Slack webhook is the project channel's, and the platform receiver names
its own. A project's Slack receiver without `apiURL` inherits the global one, so the
mistake lands in the project channel instead of infra's.

**Why.** On 2026-12-15 one crash-looping WSJ27 service put eight alerts into the
platform channel, about a project the platform could do nothing for. Infra acts on
everything in that channel, so it must hold only what infra can act on. The team
that can fix an alert should be the one that gets it, in whatever it already reads:
Slack, Discord, Teams, email. The operator's `AlertmanagerConfig` is built for
exactly this split, and the routing tree already accepted it.

**A shared channel as the default.** For its first hours this entry sent project
alerts nowhere until the project had a receiver, and no project had one. The shared
channel closes that gap without any setup. It is a fallback: with many projects it
will be too noisy to follow, and a project that depends on its alerts should set up
its own.

**By namespace name, not label.** Alerts carry the namespace's name, not its
`scouterna.se/project` label. Copying namespace labels onto every alert means a
join in every rule, including the 150-odd the chart ships. The name prefix is
already the convention, and CI holds it.

**Rejected:**

- *The shared channel as the only destination.* Nobody reads it once there are ten
  projects.
- *Leaving the shared channel automatically.* The operator forces `continue: true` on
  a project's route, and Alertmanager cannot match on whether another route matched.
  Forgetting the opt-out only duplicates messages.
- *A route and receiver per project, kept by infra.* Every new channel or rotated
  webhook would be an infra change and a Key Vault entry.
- *A copy of project alerts to the platform channel*, all or critical only. It
  brings back the noise; infra sees every alert in Grafana's Alerting page.
- *Alert rules written by projects.* Prometheus and Loki have no tenancy, so a
  rule can read every namespace, and a costly rule group saturates the
  Prometheus disk for everyone (entry 11). The operator's `enforcedNamespaceLabel`
  would solve the first for Prometheus; nothing yet solves the second.

**Not solved.**

- **Nobody is obliged to read the shared channel.** Onboarding tells projects to join
  it; nothing enforces it.
- **A broken `AlertmanagerConfig` is silent.** The operator leaves it out and
  keeps the rest, so a typo means the project's own channel gets nothing, and after
  the opt-out no channel does. The project checks its status first (onboarding.md,
  Alerts).
- **The webhook is whatever the project writes.** Alertmanager, in `monitoring`,
  will POST that namespace's alerts to any address, in-cluster ones included.
- **A namespace outside the three prefixes counts as platform.** CI covers
  `k8s/projects/`; a namespace created anywhere else is not checked.
