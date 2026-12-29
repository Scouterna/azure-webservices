# Onboarding a project

Projects own their namespace(s) and manage resources inside them however they
like. The platform does not set quotas by default — it monitors usage (see
[governance by observation](#governance-by-observation-what-the-infra-group-watches)
below) and intervenes only reactively.

Onboarding has two layers, split by who is allowed to do what:

- **Layer 1 — infra-owned resources** a project *cannot* create for itself:
  its namespace(s), developer access (RBAC), and any shared services like a
  database or a [Dex client](#github-login-for-the-projects-own-identity-provider). These live in `k8s/projects/<project>/infra/` and are applied
  **automatically by ArgoCD** — the infra team just commits the files.
- **Layer 2 — the project's own workload** (its Deployment, Ingress, …). The
  project runs this itself (with `kubectl`/`helm` as their GitHub identity, see
  [developer access](#b-developer-access-github-sso)), and *optionally* registers
  it with ArgoCD. Infra does not touch it.

The whole point of Layer 1 being GitOps: on a long-lived shared cluster with
maintainers coming and going, Git is the source of truth. What's committed is
what's running; ArgoCD self-heals drift; a successor onboards by reading the
repo, not by hoping a runbook is current.

## How Layer 1 is applied (no manual kubectl)

An ApplicationSet (`k8s/argocd/projects-root/projectset.yaml`) watches
`k8s/projects/*/infra/`. For every project directory it finds, it generates an
ArgoCD `Application` that syncs that project's `infra/` folder under the
`project-infra` AppProject. So **committing a project's `infra/` files is what
deploys them** — there is no `kubectl apply` step.

It syncs only the files matching the `include` list in `projectset.yaml` —
today `namespace.yaml` / `namespace-*.yaml`, `developer-rbac.yaml`,
`database.yaml`, and `sealedsecret-*.yaml` (that list is the source of truth;
anything else is ignored silently). The `*.example` files shipped by the
template are ignored until you copy them to their real name. `_template/` itself
is excluded.

## A. Create the project and its namespace(s)

1. **Copy the template and name it.** Set the project name once; everything below
   uses `$PROJECT`. This copies `k8s/projects/_template/` to
   `k8s/projects/$PROJECT/` and replaces the `PROJECT` placeholder everywhere it
   appears — including the `.example` files, so they are ready when you activate
   them later.

   > **Naming rule — stricter than a Kubernetes namespace.** Lowercase letters,
   > digits and **single** hyphens, starting and ending alphanumeric, ≤58 chars.
   > **No consecutive hyphens:** `foo--bar` is a legal namespace but Azure
   > rejects it as a blob container name, so a project named that way onboards
   > fine and then fails later at `scripts/onboard-cnpg-backup.sh`. The name also
   > becomes database roles and backup container names — renaming afterwards
   > means recreating them. **It starts with `proj-`** (a project), `group-` (a
   > scout group) or `user-` (one person): alert routing tells project alerts from
   > platform ones by that prefix
   > ([decisions.md entry 36](decisions.md#36-a-project-routes-its-own-alerts-the-platform-channel-is-for-the-platform)),
   > and CI checks it.

   ```bash
   export PROJECT=<project name>           # the only thing to set
   cd "$(git rev-parse --show-toplevel)"   # works from any subdirectory

   cp -r k8s/projects/_template "k8s/projects/$PROJECT"
   rm -f "k8s/projects/$PROJECT/.gitkeep"
   grep -rlZ PROJECT "k8s/projects/$PROJECT/" | xargs -0 sed -i "s/PROJECT/$PROJECT/g"
   ```

   **Check it before moving on** — the file list should be 7 files, all under
   `k8s/projects/$PROJECT/`, and no `PROJECT` may remain:

   ```bash
   find "k8s/projects/$PROJECT" -type f | sort
   grep -rn PROJECT "k8s/projects/$PROJECT/" || echo "no PROJECT placeholders left — good"
   git status --short
   ```

   > If it went wrong — pasted into the wrong repo, or `$PROJECT` already existed
   > so `cp` nested a `_template/` copy inside it — nothing is committed yet.
   > Remove it and start over:
   > ```bash
   > rm -rf "k8s/projects/$PROJECT"
   > git rm -r --cached --ignore-unmatch -q "k8s/projects/$PROJECT"   # if already staged
   > git status --short                                               # must be clean
   > ```
   > The nested case is the quiet one: the placeholder check still passes (the
   > `sed` rewrote the nested copy too), so the **file list** is what catches it.

   (`GITHUB_LOGIN` in `developer-rbac.yaml.example` is a **separate** placeholder
   and is deliberately left alone — it's filled per developer in
   [section B](#b-developer-access-github-sso).)

2. **Choose the namespace(s).** The template ships `namespace-dev.yaml` and
   `namespace-prod.yaml` as the common case, but the set is **flexible** — the
   ApplicationSet syncs `infra/namespace.yaml` **and** any
   `infra/namespace-*.yaml`. Add or delete files to match what the project needs:

   - **dev + prod (default):** keep both files as-is — nothing to do.
   - **one namespace only:** collapse to a single `namespace.yaml` named just
     `$PROJECT` (no `-dev` suffix, no `env` label):
     ```bash
     cd "$(git rev-parse --show-toplevel)/k8s/projects/$PROJECT"

     rm infra/namespace-prod.yaml
     mv infra/namespace-dev.yaml infra/namespace.yaml
     sed -i -e "s/^  name: $PROJECT-dev\$/  name: $PROJECT/" \
            -e '/scouterna\.se\/env:/d' infra/namespace.yaml

     cat infra/namespace.yaml
     cd "$(git rev-parse --show-toplevel)"
     ```
     If the project later registers its own GitOps repo, trim `gitops.yaml`'s
     `environments` list to match — an entry naming a namespace that does not
     exist produces an Application that can never sync. A database for this
     project is generated with `--single` for the same reason ("Add a database").
   - **add staging:** copy the namespace file and edit the copy:
     ```bash
     sed "s/dev/staging/g" infra/namespace-dev.yaml > infra/namespace-staging.yaml
     ```

   > Filenames must be `namespace.yaml` or `namespace-<something>.yaml` — that is
   > what the ApplicationSet's include glob matches.

3. **Commit** — ArgoCD creates the namespace(s):
   ```bash
   git add "k8s/projects/$PROJECT"
   git commit -m "Onboard $PROJECT"
   git push
   ```
   Then confirm (may take a minute for ArgoCD to sync):
   ```bash
   kubectl get ns -l "scouterna.se/project=$PROJECT"
   kubectl get application -n argocd | grep "$PROJECT"
   ```

4. **No ResourceQuota / LimitRange is applied.** The project owns the namespace.

## B. Developer access (GitHub SSO)

Developers authenticate with their **GitHub identity** via SSO (Dex fronts
GitHub; the cluster's API server trusts Dex). A developer *is* their GitHub
login — there is **no ServiceAccount and no token to hand out**. Two things gate
access:

1. **Membership in the Scouterna GitHub org** — Dex rejects anyone outside it, so
   a developer must be an org member before they can log in at all.
2. **A RoleBinding** the infra team commits, binding the developer's OIDC
   identity into the namespace(s) they should manage.

The OIDC username is `aks:jwt:<github-login>` (the login, lowercased, with an
`aks:jwt:` prefix). **Infra-team members** are handled separately: membership in
the `Webservices Infra` GitHub team grants cluster-admin cluster-wide — they do
**not** need per-project RoleBindings.

### Grant access

In the project's directory, copy `developer-rbac.yaml.example` to
`developer-rbac.yaml` — dropping the `.example` suffix is what makes the
ApplicationSet sync it:

```bash
cd "$(git rev-parse --show-toplevel)/k8s/projects/$PROJECT"
cp infra/developer-rbac.yaml.example infra/developer-rbac.yaml
```

Then keep the block(s) you need and fill in the names. The example ships **both**
subject kinds; choose per your case (and mix freely — one file can hold both):

- **A GitHub team** (`kind: Group`, `"aks:jwt:<org>:<Team Display Name>"`) —
  **recommended for real teams.** Infra commits the binding **once**; thereafter
  membership is managed in GitHub: add someone to the team → they get access on
  next login; remove them → access is gone. No cluster change, no commit either
  way. Keeps developer churn out of the repo entirely.
- **A single developer** (`kind: User`, `"aks:jwt:<github-login>"`, lowercased) —
  for one-off / individual access.

In both cases: add one RoleBinding **per namespace** the team/developer should
access (a dev/prod project needs a binding in each), and use ClusterRole `admin`
(full control within the namespace) or `view` (read-only).

**`roleRef` is immutable.** Changing `admin` to `view` (or back) on an
**existing** binding and committing it does not do what it looks like it does:
Kubernetes refuses the update (`cannot change roleRef`), ArgoCD's sync fails and
retries against the same rejection, and the live binding stays on the old role
the whole time — silently, since nothing here surfaces a stuck sync as a security
gap. **Delete the block and re-add it** (same name is fine) rather than editing
`roleRef` in place; that becomes a delete-then-create, which Kubernetes allows.

**Commit** — ArgoCD creates the RoleBinding(s):

```bash
cd "$(git rev-parse --show-toplevel)"          # the cp above left you in the project dir

git add "k8s/projects/$PROJECT/infra/developer-rbac.yaml"
git status --short                             # only that file should be staged
git diff --cached                              # check the identity strings before pushing

git commit -m "Grant developer access to $PROJECT"
git push
```

The `.example` file stays in place and is never synced — only the renamed
`developer-rbac.yaml` is. Stage it by name rather than `git add -A`, so an
unrelated edit elsewhere in the tree does not travel with it.

Confirm once ArgoCD has synced (a minute or so):

```bash
kubectl get rolebinding -n <namespace>

# individual:
kubectl auth can-i create deployments -n <namespace> --as="aks:jwt:<github-login>"
# team (impersonate the group):
kubectl auth can-i create deployments -n <namespace> \
  --as=anyone --as-group="aks:jwt:<org>:<Team Display Name>"
```

> **Read the exact group string from the system that emits it** — never
> reconstruct it by rule. See [Verifying identity strings](#verifying-identity-strings).

> The file stays a **`.example`** in the template so ArgoCD never syncs the
> unfilled placeholders. Only the real, renamed `developer-rbac.yaml` is applied.

### How a developer logs in

**Headlamp (web UI):** browse to `https://headlamp.infra.ws.scouterna.net`, click
**Sign in**, authenticate with GitHub. They see only the namespaces their
RoleBindings grant.

**kubectl / helm (CLI):** one-time setup, then it's transparent:

1. Install the `kubectl oidc-login` plugin ([int128/kubelogin][kubelogin] — note
   this is **not** the Azure `kubelogin`):
   ```bash
   brew install kubelogin                   # Homebrew's plain name IS int128's
   kubectl krew install oidc-login          # alternative, if you have krew
   ```
   Homebrew's `kubelogin` formula is int128's despite the name clash; the wrong
   one is the tap, `brew install Azure/kubelogin/kubelogin`. `kubectl krew` needs
   [krew][krew] installed first — plain kubectl has no `krew` command.

   Neither? Download the release binary for your OS from the [kubelogin
   releases][kubelogin] and put it on your `PATH` as `kubectl-oidc_login`
   (kubectl discovers `kubectl-<name>` binaries as the `kubectl <name>` plugin).
2. Get the shared **OIDC kubeconfig** from the infra team (or the repo). It
   contains no secrets — the cluster address, the public CA, and an `exec` block
   that runs `kubectl oidc-login` against Dex. It is **identical for every
   developer**; identity is established at login time.
3. Run any `kubectl` command. The first one prints a URL to open for GitHub
   login; the token is then cached and silently refreshed (a fresh login roughly
   weekly). Example:
   ```bash
   kubectl get pods -n <namespace>          # works within granted namespaces
   ```
   Open the URL on the **same machine** — the login redirects back to a local
   port. Over SSH, tunnel that port; `k8s/access/README.md` shows how.

[kubelogin]: https://github.com/int128/kubelogin
[krew]: https://krew.sigs.k8s.io/docs/user-guide/setup/install/

### Grafana (metrics and logs)

Grafana uses the same GitHub login, but a **separate** permission model from
Headlamp/kubectl — it is not driven by your RoleBindings.

| GitHub team | Grafana role | Can |
|---|---|---|
| `Scouterna/Webservices Infra` | Admin | Everything, incl. datasources and users |
| Any other Scouterna member | Viewer | Read dashboards |

Membership of the **Scouterna org** is all that is required to log in. There is
no Editor tier: dashboards live in Git and are loaded by the Grafana sidecar, so
they are added by pull request, not authored in the UI. Infra's are under
`k8s/infra-manifest/monitoring/dashboards/`; a project keeps its own in its own
repo (see [Project dashboards](#project-dashboards) below).

Two consequences worth knowing:

- **Roles are re-derived from GitHub on every login.** Changing someone's role in
  the Grafana UI works until they next sign in, then reverts. Team membership is
  the source of truth; the UI role dropdown is effectively read-only.
- **A role limits what you can *do*, not what you can *see*.** Grafana queries a
  single shared Prometheus and Loki, and a Viewer can query either for any
  namespace: the [Logs](#logs) dashboard offers every namespace, and a
  dashboard's queries are not checked against who views it. Viewers cannot open
  Explore, but that limits the UI, not the data. Kubernetes RBAC does **not**
  apply to these queries. Per-project log isolation is planned
  ([#68](https://github.com/Scouterna/azure-webservices/issues/68)); until it
  exists, treat everything in Grafana as visible to all of Scouterna, and keep
  genuinely sensitive values out of logs.

#### Project dashboards

A project ships a dashboard as a ConfigMap in its **own GitOps repo**, in the
namespace it describes. It appears in a Grafana folder named after that
namespace. Nothing in this repo changes, and no Grafana role is needed.

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: myapp-dashboard
  namespace: proj-<name>-prod
  labels:
    grafana_dashboard: "1"
  annotations:
    grafana_folder: proj-<name>-prod     # must equal the namespace
data:
  myapp.json: |
    { ...dashboard JSON... }
```

- **`grafana_folder` must equal the namespace.** An admission policy rejects
  anything else, including a missing annotation, and ArgoCD shows the rejection
  as a sync error (decisions.md entry 29).
- **Start from a UI export, then clean it.** Draft the dashboard as an Admin, or
  ask one, then *Export → Export as JSON*. Set `"id": null`, and delete the UI
  copy before the ConfigMap lands. From then on the dashboard is read-only in
  the UI; edit the JSON in Git.
- **Prefix the `uid` with the project**, e.g. `wsj27-project-api`. Uids are
  global across Grafana, so a reused one can shadow another dashboard.
- **Use the `thanos` datasource uid** so ranges beyond two days read from the
  bucket (decisions.md entry 25). Queries are the same PromQL.
- **Template variables that match nothing blank every panel**, which looks
  exactly like "no data". Check each variable's own query returns something.

Folders sort dashboards; they do not restrict them. Every Scouterna member can
open every folder.

### Verifying identity strings

Three places match on a GitHub-derived identity string, and **each uses a
different format**. All three fail the same way: a wrong string is not an error,
it simply never matches, so the user silently gets less access than intended.

| Where | Format | Example |
|---|---|---|
| Kubernetes RBAC (Headlamp, kubectl) | `aks:jwt:<Org>:<Team Display Name>` — display name verbatim, spaces included | `aks:jwt:Scouterna:WSJ27 Crew` |
| Grafana `role_attribute_path` | `@<Org>/<team-slug>` — org keeps its casing, slug lowercased and hyphenated | `@Scouterna/webservices-infra` |
| Dex `groups` claim | `<Org>:<Team Display Name>` | `Scouterna:Webservices Infra` |

Note the traps: RBAC wants the **display name**, Grafana wants the **slug**, and
the org keeps its capital `S` in all of them while the slug does not. Swedish
characters are transliterated in slugs (`E-tjänster` → `e-tjanster`). JMESPath
`contains()` in Grafana is case-sensitive.

Never derive these by applying the rules above — print the real value:

```bash
# Grafana: the exact strings Grafana compares against, for YOUR account
gh api /user/teams --paginate --jq '.[] | "@\(.organization.login)/\(.slug)"'

# All team slugs and display names in the org
gh api /orgs/Scouterna/teams --paginate --jq '.[] | "\(.slug)\t\(.name)"'

# Kubernetes RBAC / Dex: from a real login by a team member
kubectl -n dex logs deploy/dex | grep "login successful"
```

Then confirm the binding actually grants what you expect:

```bash
kubectl auth can-i create deployments -n <namespace> \
  --as=anyone --as-group="aks:jwt:<Org>:<Team Display Name>"
```

For Grafana, the only real test is a fresh sign-out and sign-in: the role is
computed at login, so an existing session keeps its old role, and a running
Grafana keeps its old config until the pod restarts.

## C. The project's own workload — by hand, or from your own GitOps repo

Layer 2 belongs to the project. There are exactly **two routes**, and neither
puts your workload manifests in the infra repo.

> **Your namespaces enforce the `baseline` Pod Security Standard,** by both
> routes. The API server **rejects** a pod that is `privileged`, uses host
> namespaces (`hostNetwork`, `hostPID`, `hostIPC`), mounts a `hostPath` volume,
> claims a `hostPort`, or adds capabilities beyond the default set — the node is
> shared with every other project and the platform itself, so nothing that
> reaches it is available to a workload. Ordinary containers, including ones
> running as root, are unaffected.
>
> You will also see **warnings** citing `restricted` (run as non-root, drop all
> capabilities, `seccompProfile: RuntimeDefault`). Those are advisory — the pod
> is admitted. They show what a future tightening would ask for, so treat them as
> a to-do list rather than an error.
>
> If your workload genuinely needs something `baseline` forbids, talk to infra
> before working around it. The answer is usually a different way to get the same
> result; where it is not, the namespace label is infra's to change.

### C1. By hand (the default)

`helm install` / `kubectl apply` with your own credentials, in your own
namespaces. You own them, so no infra request is needed and nothing has to be
committed anywhere. Iterate freely.

For most **dev** environments this is the end state, and that is fine.

### C2. Your own GitOps repo

Keep a GitOps repo **you** control. Infra wires it into ArgoCD **once**; after
that you commit to your own repo and ArgoCD syncs it — no infra involvement in
day-to-day changes, and no handing files over.

#### What to give infra

Ask infra for a registration, giving them:

1. **the repo URL** (and branch) — public needs nothing further; a **private**
   repo also needs a deploy key, see [A private repo](#a-private-repo) below;
2. **one path per environment** inside that repo, e.g. `k8s/dev` and `k8s/prod`;
3. whether each environment should be **automated** (ArgoCD applies and
   self-heals — the cluster always matches Git) or **manual** (ArgoCD reports
   drift but changes nothing until a deliberate sync). Prod is normally
   automated; dev is often manual so you can keep hand-editing.

   A third option suits dev: **automated without self-heal**. ArgoCD applies
   every commit, but a hand edit survives until the next one.

   **For dev, infra can also register the environment with ArgoCD Image
   Updater.** It follows a moving tag such as `:dev`, and each new build is
   deployed without a commit anywhere
   ([decisions.md entry 27](decisions.md#27-dev-environments-may-follow-a-moving-image-tag-through-argocd-image-updater)).
   The environment's path must be a Kustomize directory and must be automated.
   The deployed digest is recorded on the ArgoCD Application, not in Git.

Infra commits two small files and you are live. You never touch the infra repo.

#### A private repo

ArgoCD reads a private repo with a **read-only SSH deploy key** on that one repo
([decisions.md entry 26](decisions.md#26-a-private-project-repo-is-read-with-a-per-repo-deploy-key)).
Infra generates it, seals the private half into the `argocd` namespace, and
hands you the public half; **a repo admin** adds it under *Settings → Deploy
keys* with *Allow write access* **off**. Nobody keeps the private key.

The repo therefore needs **an admin on your side**. Org owners are admins of
every repo, but they do not run this cluster; do not route key changes through
them.

Use the SSH URL, `git@github.com:Scouterna/<repo>.git`, in both `gitops.yaml`
and the AppProject's `sourceRepos`. The credential's scheme must match the
`repoURL`; an `https://` URL with an SSH key fails as
`authentication required: Repository not found`.

The repo's **contents** stay private, but its **name** is written into this
public repo.

Infra, once per repo:

```bash
P=<project>                                    # e.g. proj-foo
REPO=git@github.com:Scouterna/<repo>.git
umask 077
ssh-keygen -q -t ed25519 -N '' -C 'argocd@webservices-v2 read-only' -f ./deploy-key
kubectl create secret generic repo-$P -n argocd \
    --from-literal=type=git --from-literal=url=$REPO --from-literal=project=$P \
    --from-file=sshPrivateKey=./deploy-key --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubeseal --cert k8s/access/sealed-secrets.crt --format yaml \
  > k8s/projects/$P/infra/sealedsecret-argocd-repo.yaml
shred -u ./deploy-key
rg -e 'secret-type' k8s/projects/$P/infra/sealedsecret-argocd-repo.yaml  # label survived sealing
cat ./deploy-key.pub        # give this to the repo admin, then delete it
```

`project=` makes it a project-scoped repository: only that project's AppProject
can use the key. The file name matches the `project-infra` include list, so it
syncs with the project's other infra files.

Verify the effect, not the sync status:

```bash
kubectl -n argocd get sealedsecret repo-$P                  # SYNCED True
kubectl -n argocd get secret repo-$P -L argocd.argoproj.io/secret-type   # "repository"
# once gitops.yaml is active — no "authentication required" / ComparisonError:
kubectl -n argocd get app $P-<env> -o jsonpath='{.status.conditions}{"\n"}'
```

**Rotate or revoke** by deleting the deploy key on GitHub (instant) and rerunning
the recipe.

Commit `gitops.yaml` only once the paths it names exist in the repo. An
Application pointing at a missing path sits in `ComparisonError`, and after 30
minutes `ProjectAppNotSynced` fires.

#### Moving from by-hand (C1) to GitOps

**Moving from C1 to C2 is a no-op if the repo matches what is running.** Same
release name, same namespace, same values → ArgoCD **adopts** the running
release: `Synced` without restarting anything. Verify nothing was recreated,
rather than trusting the word "Synced":

```bash
kubectl get app -n argocd <app>                       # Synced / Healthy
kubectl get rs -n <namespace>                         # no new ReplicaSet
kubectl get pods -n <namespace>                       # AGE unchanged, RESTARTS 0
```

If pods restart, the committed manifests differ from what was running — diff
them (`helm get values <release> -n <namespace>`) before committing, not after.

> **On a manual environment, a sync DISCARDS hand edits** — it reapplies Git
> wholesale. Capture anything you want to keep first. See
> [argocd.md](argocd.md).

#### What your repo may deploy

Your AppProject names **only your repo** and **only your namespaces**, so you
cannot deploy from another project's repo or into another project's namespace.
Within your namespaces you may create workload kinds: `Deployment`,
`StatefulSet`, `DaemonSet`, `Job`, `CronJob`, `Service`, `Ingress`,
`NetworkPolicy`, `ConfigMap`, `PersistentVolumeClaim`,
`HorizontalPodAutoscaler`, `PodDisruptionBudget`, `ServiceMonitor`,
`AlertmanagerConfig` ([Alerts](#alerts)), Traefik `IngressRoute`/`Middleware`, and
`SealedSecret`.

> **`SealedSecret` is yours to commit.** Seal against this cluster and your own
> namespace with `kubeseal`, and commit the result to your own repo — the
> ciphertext is bound to this cluster's key *and* to that namespace and name, so
> it is useless anywhere else and safe even in a public repo. You do not need
> infra for a new secret or a rotation. Plain `Secret` is still excluded, so the
> sealed form is the route.

> **`IngressRoute` cannot cross namespaces.** Traefik runs with
> `allowCrossNamespace: false`, so a route may only reference Services and
> Middlewares in its own namespace — you cannot route to (or be routed to by)
> another project. A cross-namespace `namespace:` field in a route is rejected
> by Traefik, not by ArgoCD, so it shows as a route that never takes effect
> rather than a sync error. If you genuinely need this, talk to infra rather
> than working around it.

**Deliberately excluded**, because a commit in your repo is not reviewed by
infra:

| Kind | Why |
|---|---|
| `RoleBinding`, `Role` | would let a commit grant itself `admin`/`cluster-admin` |
| `ServiceAccount` | mints an identity, and a token with it |
| `Secret` | keeps plaintext credentials out of your Git history — use `SealedSecret`, which your repo may deploy |
| `ExternalSecret` | would read any Key Vault secret ESO's identity can reach |
| ArgoCD `Application` | one with `project: infra` is a complete escape to cluster-admin |
| CNPG `Cluster`/`Database` | databases are Layer 1, on the shared server |

Anything on that list is an infra request, delivered through
`k8s/projects/<project>/infra/` in the infra repo — which only infra can commit.

**What enforces it depends on the route.** For your GitOps repo, the AppProject
does: a sync of an excluded kind is rejected. Deploying by hand goes straight to
the API server, where the limit is Kubernetes RBAC — `admin` in your namespaces —
which does not match this table exactly:

- `ExternalSecret` is also blocked by hand: the operator's write permissions are
  deliberately not folded into `admin` ([security.md](security.md) §3).
- `RoleBinding`, `Role`, `ServiceAccount` and `Secret` **are** within `admin`, so
  the API server will accept them in your own namespaces. They stay on this list
  anyway — creating them by hand is out of bounds and will be reverted, and a
  `RoleBinding` is the one that could widen *someone else's* access: Kubernetes
  refuses to grant permissions you do not already hold, so you cannot escalate
  yourself, but you can hand your level to another person.

If you find yourself able to do something on this list, treat it as a gap to
report rather than a shortcut.

## D. See your own ArgoCD sync status (optional)

Your namespaces show you what **is** running. They do not show you whether ArgoCD
is *failing to apply* something — and a stalled sync looks exactly like "my change
has not arrived yet". This section closes that gap.

It is opt-in and needs the infra team once. Ask them to copy
`k8s/projects/_template/infra/argocd-status-rbac.yaml.example` into your project's
`infra/` directory as `argocd-status-rbac.yaml`, with your project name, your
GitHub team, and the Applications you should see. After it syncs:

```bash
kubectl get app -n argocd project-infra-<project> \
  -o custom-columns='SYNC:.status.sync.status,HEALTH:.status.health.status'
```

`SYNC: Synced` means the cluster matches Git. `OutOfSync` means it does not —
either a sync is in flight, or one failed. For the reason:

```bash
kubectl get app -n argocd project-infra-<project> \
  -o jsonpath='{.status.operationState.phase}{" "}{.status.operationState.message}{"\n"}'
```

**Which Applications exist depends on your route** (section C):

| Application | When |
|---|---|
| `project-infra-<project>` | always — your namespaces, developer access, database |
| `<project>-dev`, `<project>-prod` | only if you run your own GitOps repo (C2) |

Each one must be listed by name in the Role, so tell infra which you want.

**Two things this does not do**, both deliberate ([decisions.md entry
14](decisions.md#14-projects-read-their-own-argocd-status-via-kubernetes-rbac-not-an-argocd-ui)):

- **`kubectl get app -n argocd` without a name is Forbidden**, and the
  Applications do not appear in Headlamp's list view. Kubernetes RBAC cannot
  filter a list, so access is granted per named object; permitting the list would
  expose every project's Application to every project. Name yours and it works.
- **Read-only.** You can watch a sync; you cannot start or stop one. If you need
  to force a sync, ask infra — [argocd.md](argocd.md) has the procedure.

## Logs

Everything your containers write to **stdout and stderr** is collected
automatically. There is nothing to install or configure.

### What is collected

- **stdout and stderr of every container** in your namespaces, within seconds.
  Files written inside the container are not collected: log to stdout.
- **Kubernetes events** for your namespaces: restarts, OOM kills, failed image
  pulls, failing probes, pods that cannot be scheduled.
- **One line is one entry.** A multi-line stack trace arrives as several
  entries. Log structured lines (JSON, one object per line) if you want to find
  an error as a whole.
- **Kept for 31 days**, then deleted. A record you need for longer, such as an
  audit trail, belongs in your database.
- **Collection stops once a pod has finished**, so the last lines of a very short
  Job can be missing. `kubectl logs` still shows them while the pod exists.

Each line carries these labels:

| Label | Value |
|---|---|
| `namespace` | e.g. `proj-wsj27-prod` |
| `container_name` | the container's name in the pod spec |
| `pod_name` | the pod |
| `app_name` | the pod's `app.kubernetes.io/name` label, if it has one |

### Reading them in Grafana

Sign in at `https://grafana.infra.ws.scouterna.net` ([Grafana](#grafana-metrics-and-logs)
above) and open **Dashboards → Logs**:

1. Pick your **namespace**.
2. Narrow by **container** or **pod** if you like. Both default to all.
3. Type in **Search** to keep only lines containing that text. Case does not
   matter, and the text is matched as it is, not as a pattern.
4. Set the time range at the top right. The dashboard does not refresh by
   itself; use the refresh button.

The bars at the top count lines per container, so a spike shows where to look.
Click a line to see its labels. The **Kubernetes events** panel at the bottom
shows the namespace's events, without the container, pod and search filters.

Viewers cannot open Explore, so there are no free-form queries. For more, such
as filtering on a JSON field or counting errors over time, add a logs panel to
your own dashboard ([Project dashboards](#project-dashboards)). Use the `loki`
datasource uid and fix the query to your namespace:

```
{namespace="proj-<name>-prod", container_name="api"} | json | level="error"
```

`kubectl logs` still works for running pods, and `kubectl logs --previous` shows
the container before its last restart.

### Who can read them

**Every member of the Scouterna GitHub organization can read every namespace's
logs, yours included.** The namespace list in the Logs dashboard is not limited
to your project. So never log passwords, tokens, session cookies, connection
strings or personal data. Watch request logging in particular: a token in a
URL's query string lands in the log as it is. Per-project isolation is planned
([#68](https://github.com/Scouterna/azure-webservices/issues/68)).

Keep debug-level logging to dev. Every line is stored for 31 days, in storage
all projects share.

## Alerts

Your project gets alerts without asking for them. By default they are posted to the
Slack channel **`#webservices-project-alerts`**, shared by all projects: join it, or
[choose a destination of your own](#choose-where-they-go). **Infra does not watch
that channel**, and does not act on a project's alerts
([decisions.md entry 36](decisions.md#36-a-project-routes-its-own-alerts-the-platform-channel-is-for-the-platform)).

### What fires

- **The standard Kubernetes alerts**, for every project namespace: a pod crash
  looping or not ready, a Deployment short of replicas, a Job that failed, a
  volume filling up, a `ServiceMonitor` target that cannot be scraped
  (`TargetDown`).
- **`ProjectExceptionsPersisting`**, from the logs: see
  [Alerts from your logs](#alerts-from-your-logs).
- **`ProjectAppNotSynced`**: ArgoCD has not been able to deploy your GitOps repo for
  30 minutes.
- **`SpotWorkloadUnscheduled`**: pods that only run on the spot node have had no node
  for 10 minutes. It usually clears itself.

Alert rules are set by infra. A project cannot add its own yet; ask in
`#webservices` if you need one.

### Choose where they go

You need this only if the shared channel is not enough. Your alerts then go to both
places; once yours works, ask in `#webservices` to have your namespace taken out of
the shared channel.

Add an `AlertmanagerConfig` to each namespace whose alerts you want, by hand
(`kubectl apply`) or from your GitOps repo. It sees only the alerts of its own
namespace: the operator adds that matcher whatever you write, so one in
`proj-<name>-prod` does not pick up `-dev`. Most projects want prod, and perhaps
staging.

The receiver can be Slack, Discord, Microsoft Teams, email, Telegram, a generic
webhook and more. Put the webhook URL or password in a Secret in the same
namespace, as a [SealedSecret](#commit-safe-self-service-secrets-sealed-secrets--no-infra-team)
if you commit it. A Slack channel, linking each message to the
[Alerts dashboard](#see-them-in-grafana):

```yaml
apiVersion: monitoring.coreos.com/v1alpha1
kind: AlertmanagerConfig
metadata:
  name: alerts
  namespace: proj-<name>-prod
spec:
  route:
    receiver: team
    groupBy: [alertname]
    repeatInterval: 12h
    matchers:
      - name: severity            # leave out info-level noise
        matchType: "=~"
        value: warning|critical
  receivers:
    - name: team
      slackConfigs:
        - apiURL:
            name: alert-webhook   # Secret in this namespace
            key: url
          sendResolved: true
          title: '[{{ .Status | toUpper }}] {{ .CommonLabels.alertname }}'
          titleLink: 'https://grafana.infra.ws.scouterna.net/d/alerts/alerts?var-namespace={{ .CommonLabels.namespace }}'
          text: '{{ range .Alerts }}{{ .Annotations.summary }} {{ .Annotations.description }}{{ "\n" }}{{ end }}'
```

> **Always set `apiURL` on a Slack receiver.** Without it, Alertmanager falls back
> to the shared channel's webhook: your alerts land in `#webservices-project-alerts`
> instead of your own channel, and no error is shown.

For Discord, replace `slackConfigs` with:

```yaml
      discordConfigs:
        - apiURL: {name: alert-webhook, key: url}
          sendResolved: true
```

For email, use `emailConfigs` with `to`, `from`, `smarthost`, `authUsername` and
`authPassword` (a Secret reference). The cluster has no mail server: bring your
own SMTP account.

Check that it was accepted. A broken `AlertmanagerConfig` is left out of
Alertmanager without affecting anyone else's, so a typo means your own channel stays
silent. Check this before you leave the shared channel:

```bash
kubectl -n proj-<name>-prod get alertmanagerconfig alerts -o yaml   # look for status/events
```

### See them in Grafana

**Dashboards → Alerts** shows what is firing or pending in one namespace, metric
and log alerts side by side, and which metric alerts fired over the time range.
It works whether or not you have set up a receiver. Grafana's **Alerting** page
shows every alert on the cluster; filter it on `namespace=proj-<name>-prod`.

### Alerts from your logs

`ProjectExceptionsPersisting` fires when a container keeps logging Python
tracebacks (`Traceback (most recent call last)`): tracebacks that recur, with no
gap over 75 minutes, for 105 minutes. A single failed request, or a few minutes
of startup errors while the node restarts, does not fire.
[decisions.md entry 35](decisions.md#35-project-exceptions-alert-from-logs-when-they-persist)
has the reasoning.

To get the alert when it matters, and only then, make a traceback mean a bug:

- **Log a broad catch with `logger.exception(...)`**, never
  `logger.error("...: %s", exc)`. A loop that catches `Exception`, logs one line and
  retries hides a bug for as long as it keeps serving old data.
- **Catch expected failures by their own type first, and log a warning without a
  traceback**: an upstream that is down, a timeout, a database that is not up yet,
  an invalid token from a client.

To find the tracebacks, open **Dashboards → Logs**, pick the namespace and
container, and search for `Traceback`.

## Secrets

Three paths, pick by how the secret should be owned:

| Need | Path | Infra involvement |
|---|---|---|
| Central custody / rotation, must outlive the cluster | **Key Vault + ESO** | infra sets each value in the vault |
| Commit-safe, in Git, self-service, survives rebuild | **Sealed Secrets** | one-time key setup only |
| Project-owned, kept out of Git, re-created by hand | **plain imperative Secret** | none |

### Centralized secrets (via Key Vault — needs the infra team)

Use this when the secret must **outlive the cluster** (a rebuild recreates every
namespace from Git, so an in-namespace Secret is gone), or must be custodied
centrally (rotated in one place, not pasted around). The value lives in the
shared Key Vault; ESO (External Secrets Operator) reconciles it into a native
`Secret` in the project's namespace — no CSI mount, no pod required, refreshed on
an interval.

**What the infra team does** (the project cannot — Key Vault write access and the
`ClusterSecretStore` are infra-owned):

1. **Put the value in Key Vault.** Pick a clear, unique key name (convention:
   `<project>-<purpose>`, e.g. `proj-scoutid-smtp-password`):
   ```bash
   az keyvault secret set --vault-name $KEY_VAULT_NAME \
     --name proj-scoutid-smtp-password --value "$THE_SECRET"
   ```
   That's the whole infra-side action. The shared `azure-kv` `ClusterSecretStore`
   already exists and ESO already has `Key Vault Secrets User` on the vault, so no
   per-secret identity or store wiring is needed.

**What the project does** (self-service, in its `infra/` dir or its own manifests
— it just needs an `ExternalSecret`, which the `project-infra` scope allows):

2. Add an `ExternalSecret` referencing that key. It names the shared store and the
   KV key, and ESO writes a native `Secret` the workload consumes normally:
   ```yaml
   apiVersion: external-secrets.io/v1
   kind: ExternalSecret
   metadata:
     name: smtp
     namespace: proj-scoutid
   spec:
     refreshInterval: 24h
     secretStoreRef:
       name: azure-kv           # the shared store — do not create your own
       kind: ClusterSecretStore
     target:
       name: smtp               # the Secret ESO creates in this namespace
       creationPolicy: Owner
     data:
       - secretKey: password    # key inside the resulting Secret
         remoteRef:
           key: proj-scoutid-smtp-password   # the Key Vault secret name
   ```
   (See `k8s/infra-manifest/external-secrets/*.yaml` for infra's own examples.)

**Every namespace using an `ExternalSecret` must opt in to the store.** The shared
`ClusterSecretStore` refuses namespaces without the label, and the only symptom is
an `ExternalSecret` that never syncs — nothing alerts on it, which is why CI fails
a project namespace that consumes the store without it. Add this under
`metadata.labels` in each `namespace-<env>.yaml` that needs it:

```yaml
scouterna.se/keyvault-access: "true"
```

Note what it grants: read access to the **whole** vault from that namespace, not
just this project's keys ([security.md](security.md) §3). Databases no longer
need it — they use Sealed Secrets.

> **Isolation caveat (be honest about it):** the shared `azure-kv` store is
> cluster-scoped, so an `ExternalSecret` in *any* namespace can reference *any* KV
> key — there is no per-namespace ACL. Keys are not secret-by-name, but don't rely
> on obscurity. If a project needs a vault only it can read, ask the infra team for
> a **dedicated Key Vault + a namespaced `SecretStore`** instead of the shared one.

### Commit-safe self-service secrets (Sealed Secrets — no infra team)

Use this when you want the secret **in Git** (so ArgoCD applies it declaratively
and it survives a rebuild) but you do **not** want to file an infra ticket for
each value. The cluster runs the **Sealed Secrets** controller: you encrypt a
`Secret` with the `kubeseal` CLI and the cluster's public certificate, commit the
resulting `SealedSecret` (which only the in-cluster controller can decrypt), and
the controller turns it back into a native `Secret` in your namespace. Safe to
commit even to the public repo; fully self-service per secret.

```bash
# One-time: install kubeseal (the client) — https://github.com/bitnami-labs/sealed-secrets/releases
# The cluster's PUBLIC certificate. Sealing needs no cluster access:
CERT=https://raw.githubusercontent.com/Scouterna/azure-webservices/main/k8s/access/sealed-secrets.crt

# Author a normal Secret WITHOUT applying it, then seal it. The output MUST be
# named sealedsecret-*.yaml and land in the project's infra/ directory:
kubectl create secret generic app-api-keys -n proj-scoutid \
  --from-literal=stripe=sk_live_xxx --dry-run=client -o yaml \
  | kubeseal --cert "$CERT" --format yaml \
  > k8s/projects/proj-scoutid/infra/sealedsecret-app-api-keys.yaml

# Commit it. ArgoCD applies it; the controller decrypts it into the real Secret
# `app-api-keys` in namespace proj-scoutid.
```

> **Always pass `--cert`.** Without it `kubeseal` asks the controller for the
> certificate, and only infra may reach the controller
> ([decisions.md entry 34](decisions.md#34-the-sealing-certificate-is-published-and-only-infra-reaches-the-controller)).
> For the same reason `--fetch-cert`, `--validate` and `--re-encrypt` do not work
> for projects.
>
> You may keep a copy of the certificate in your own repo. It is stable across
> rebuilds. If it is ever replaced, infra tells you: something sealed with the old
> one keeps working only while the controller still holds the old key.

> **The filename and location are load-bearing.** The `project-infra`
> ApplicationSet syncs only `k8s/projects/<project>/infra/` and only files
> matching its `include` list — which covers `sealedsecret-*.yaml`. A sealed
> secret committed anywhere else, or named anything else, is **ignored silently**:
> no error in ArgoCD, no event, just a Secret that never appears. Verify with
> `kubectl get sealedsecret -n <namespace>` (expect `SYNCED: True`) rather than
> assuming the commit was enough.

The plaintext never touches Git — only the sealed form, which is bound to *this*
cluster's key and *this* namespace/name (it cannot be moved or decrypted
elsewhere). This is the recommended default for a project's own secrets.

> The infra team custodies the single sealing key in Key Vault (so it survives
> rebuilds), but that is a **one-time** setup — no per-secret infra action. See
> docs/install.md.

### Project-owned imperative secrets (no infra team, not in Git)

For a value you're happy to own and re-create yourself and that you'd rather keep
out of Git entirely, just make a plain `Secret` in your namespace. You have
`admin` on it — no infra request.

Best practices so this stays sane and safe:

- **Never commit the plaintext.** A `Secret` YAML with real `data:`/`stringData:`
  in Git (even a private repo) is a leaked secret — `data:` is only base64, not
  encryption. If the value needs to live in Git so ArgoCD can apply it
  declaratively, use **Sealed Secrets** (above) — commit the sealed form — or a
  **Key Vault secret** if it should be centrally custodied.
- **Create it imperatively, out of band**, and keep the value in a password
  manager, not the repo:
  ```bash
  kubectl create secret generic app-api-keys -n proj-scoutid \
    --from-literal=stripe=sk_live_xxx --from-literal=sendgrid=SG.xxx
  ```
  Or `--from-file=` to avoid the value ever appearing in your shell history.
- **Remember the rebuild trade-off.** Imperative Secrets are *not* in Git, so a
  full cluster rebuild does not recreate them — you re-run the command. That's the
  cost of keeping them out of Git. Anything that must survive a rebuild
  automatically belongs in Key Vault (above).
- **Reference, don't inline.** Mount via `envFrom`/`valueFrom: secretKeyRef` or a
  volume — never bake the value into a ConfigMap, image, or Deployment env literal.
- **Scope RBAC.** Secrets are namespaced; a developer with `view` (not `admin`) on
  the namespace cannot read `Secret` contents. Grant `admin` deliberately.

## Add a database (PostgreSQL)

Projects get a **database on the shared Postgres server**, not their own Postgres
instance — most projects here are small, and a dedicated instance per project
reserves far more than it uses. See [postgres.md](postgres.md) for the design and
for when a project should get its own instance instead.

**Two files, one password.** The role and the database are infra-owned and live
beside the shared cluster, because CNPG resolves `spec.cluster` by name and has no
namespace field. The connection Secret lives in the project's namespaces. Both
carry the same password, so `scripts/new-project-db.sh` generates them together
rather than leaving you to keep them in step.

**The password is sealed into Git, not stored in Key Vault.** Onboarding a project
needs a GitHub account and cluster access, which the infra team already has through
Dex, and no Azure or Entra account. Key Vault stays the store for install-time
infra secrets. See
[decisions.md entry 28](decisions.md#28-onboarding-needs-no-azure-account-shared-project-credentials-are-sealed).

1. **Generate both files.** `$PROJECT` comes from §A1. List this project's
   environments exactly as §A2 created them — the script loops over what you pass,
   so there is no template to hand-edit and no `dev prod` assumption to miss:

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ENVS="dev prod"                                   # match §A2; add staging etc.
   scripts/new-project-db.sh "$PROJECT" $ENVS        # unquoted: one arg per env
   ```

   > **One namespace only?** If §A2 collapsed this project to a single namespace
   > named `$PROJECT`, run `scripts/new-project-db.sh --single "$PROJECT"` and
   > verify with `-n "$PROJECT"` in step 3 — the database, role and namespace all
   > drop the `-env` suffix. Passing environments instead seals the Secret to
   > `$PROJECT-<env>`, which does not exist, and `--scope strict` binds the
   > ciphertext to that name: it could never be unsealed in `$PROJECT`.

   > **Re-running rotates the passwords.** It refuses to overwrite existing files
   > for that reason; `--force` is the deliberate way to rotate, and it changes the
   > live role password for every environment listed.

   > **Sealing needs no cluster access.** The script uses the committed
   > certificate, `k8s/access/sealed-secrets.crt`. For any other cluster, such as a
   > test install, pass that cluster's own with `--cert <file>`.

2. **Check and commit.** The sealed values are opaque, so check the names — they
   are what a mistake shows up in:

   ```bash
   git status --short                   # exactly the two generated files
   grep -c '^kind: Database$' "k8s/infra-manifest/postgres/databases/$PROJECT.yaml"
   grep -c '^kind: SealedSecret$' "k8s/projects/$PROJECT/infra/database.yaml"
   ```

   Both counts must equal the number of environments you passed. Then commit both
   together — they share a password and are meaningless apart:

   ```bash
   git add "k8s/infra-manifest/postgres/databases/$PROJECT.yaml" \
           "k8s/projects/$PROJECT/infra/database.yaml"
   git commit -m "Add $PROJECT databases on the shared server"
   git push
   ```

   ArgoCD syncs from the remote, so an unpushed commit changes nothing in the
   cluster — and the symptom is indistinguishable from a failed sync.


3. **Verify** — the database and role exist, and the project's Secret is synced.
   Uses the same `$ENVS` set from step 1:
   ```bash
   kubectl get database,databaserole -n postgres | grep "$PROJECT"   # one pair per env
   for env in $ENVS; do
     kubectl get sealedsecret -n "$PROJECT-$env"                     # SYNCED=True
     kubectl get secret -n "$PROJECT-$env" "$PROJECT-db" \
       -o jsonpath='{.data.dbname}' | base64 -d; echo                # PROJECT-<env>
   done
   ```
   **Empty output usually means an unpushed commit, not a broken database.**
   Nothing exists in the cluster until ArgoCD reads it from the remote, and the
   symptom — no `Database`, no `SealedSecret` — looks identical to a failed
   sync. Check that first:

   ```bash
   git status -sb | head -1        # "ahead N" = not pushed yet
   kubectl get app -n argocd postgres-databases "$PROJECT"   # Synced / Healthy
   ```

   The shared server's own health and backups are infra's concern, not the
   project's: `kubectl get cluster -n postgres shared`.

> Deleting a project's file does **not** drop its data — `prune` is disabled on
> the `postgres-databases` app and `databaseReclaimPolicy: retain` is set.
> Retiring a database is deliberate; see [postgres.md](postgres.md).

## GitHub login for the project's own identity provider

A project that runs its own identity provider, such as Keycloak, can offer GitHub
login by using the cluster's Dex as an upstream OIDC provider. Infra registers a
**Dex static client** for it. ScoutID staging does this for its Keycloak admin
console.

> **Dex admits the whole Scouterna GitHub org, for every client.** Its GitHub
> connector filters on the org only, and a connector's filter applies to every
> client, so narrowing it for one project would lock out everyone else. Dex puts
> the user's teams in the `groups` claim as `Scouterna:<team>`, and **the
> project's identity provider must refuse anyone outside its team**. ScoutID does
> it with a Keycloak mapper that grants a role when `groups` contains
> `Scouterna:ScoutID`, and a post-broker-login flow that denies anyone without
> that role. Check the exact group string against a real login first
> ([verifying identity strings](#verifying-identity-strings)); a wrong string
> refuses everyone, or nobody.

**Two files, one secret.** Dex and the project's identity provider share a client
secret, so it is generated once and sealed twice, and both halves are committed
here: Dex's half in `k8s/infra-manifest/dex/`, the project's half in
`k8s/projects/<project>/infra/`. No Azure account is needed
([decisions.md entry 28](decisions.md#28-onboarding-needs-no-azure-account-shared-project-credentials-are-sealed)).

**From the project:** the redirect URI(s) of its identity provider, and the name
and key of the Secret it reads in its namespace. ScoutID uses Secret `dex-client`,
key `DEX_CLIENT_SECRET`.

1. **Register the client** in `k8s/infra-manifest/dex/values.yaml`: a
   `staticClients` entry, and an `envVars` entry that feeds its secret to Dex.
   Name the client `<project>-<purpose>-<env>`:

   ```yaml
   staticClients:
     - id: scoutid-keycloak-staging
       name: ScoutID Keycloak (staging)
       redirectURIs:
         - https://admin.staging.id.scouterna.se/realms/master/broker/dex/endpoint
       secretEnv: SCOUTID_KEYCLOAK_STAGING_CLIENT_SECRET
   envVars:
     - name: SCOUTID_KEYCLOAK_STAGING_CLIENT_SECRET
       valueFrom:
         secretKeyRef:
           name: dex-scoutid-keycloak-staging   # sealedsecret-scoutid-keycloak-staging.yaml
           key: client-secret
   ```

   Redirect URIs must match exactly what the identity provider sends.

2. **Generate the secret and seal both halves.** The value lives only in a shell
   variable:

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   PROJECT=proj-scoutid ENV=staging
   CLIENT=scoutid-keycloak-staging       # the id from step 1
   NS="$PROJECT-$ENV"                    # "$PROJECT" for a single-namespace project
   CERT=k8s/access/sealed-secrets.crt
   SECRET=$(openssl rand -hex 32)
   seal() {  # <secret name> <namespace> <key> <output file>
     kubectl create secret generic "$1" -n "$2" --from-literal="$3=$SECRET" \
       --dry-run=client -o yaml | kubeseal --cert "$CERT" --format yaml > "$4"
   }
   seal "dex-$CLIENT" dex client-secret \
     "k8s/infra-manifest/dex/sealedsecret-$CLIENT.yaml"
   seal dex-client "$NS" DEX_CLIENT_SECRET \
     "k8s/projects/$PROJECT/infra/sealedsecret-dex-client-$ENV.yaml"
   unset SECRET
   ```

   Both file names are load-bearing. The Dex Application reads every manifest in
   `k8s/infra-manifest/dex/` except `values.yaml`, and `project-infra` reads only
   `sealedsecret-*.yaml` from the project's `infra/`.

3. **Commit all three files together** through a PR. `k8s/` is CODEOWNERS-protected.
   The `envVars` change rolls the Dex pod when it syncs. That is harmless, because
   Dex keeps its signing keys in Kubernetes
   ([decisions.md entry 16](decisions.md#16-node-image-upgrades-stay-automatic-and-the-shared-postgres-has-no-pdb)).

4. **Tell the project** the issuer `https://dex.infra.ws.scouterna.net`, the
   client id, and that it must request the `groups` scope, because Dex leaves the
   claim out otherwise. A Keycloak identity provider also needs
   `clientAuthMethod: client_secret_post`. ScoutID's config is in its repo's
   `k8s/staging/values.yaml`, `20-master-dex.yaml`.

5. **Verify the effect, not the sync.** Both halves exist and hold the same
   value (compare hashes, never print the value):

   ```bash
   kubectl -n dex get sealedsecret "dex-$CLIENT"        # SYNCED True
   kubectl -n "$NS" get sealedsecret dex-client         # SYNCED True
   kubectl -n dex get secret "dex-$CLIENT" \
     -o jsonpath='{.data.client-secret}' | base64 -d | sha256sum
   kubectl -n "$NS" get secret dex-client \
     -o jsonpath='{.data.DEX_CLIENT_SECRET}' | base64 -d | sha256sum
   kubectl -n dex logs deploy/dex | grep 'config static client'   # lists the client
   ```

   Then log in as a team member, **and as an org member outside the team**. The
   second login must be refused. That refusal is the only proof of the team check.

**Rotating** means re-running step 2 for the same client and committing both
files. A changed Secret does not restart anything. Delete the Dex pod
(`kubectl -n dex delete pod -l app.kubernetes.io/name=dex`, not `rollout restart`,
which ArgoCD reverts), and have the project reload its side.

**Removing** the client is the reverse: the `staticClients` and `envVars`
entries, and both sealed files, in one commit.

## Running dev or staging on the spot node

The cluster has a cheap **spot** node for dev and staging (decisions.md entry 32).
Azure can take a spot node back at 30 seconds' notice. Your pods then stay
`Pending` until a spot node is available again, which can take minutes or hours.
They come back on their own, and nobody has to do anything. Production never
goes here.

Nothing moves to the spot node by default. Opt in per workload by adding this to
the pod spec, for example under `spec.template.spec` of a Deployment, StatefulSet
or CronJob:

```yaml
tolerations:
  - key: kubernetes.azure.com/scalesetpriority
    operator: Equal
    value: spot
    effect: NoSchedule
affinity:
  nodeAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      nodeSelectorTerms:
        - matchExpressions:
            - key: kubernetes.azure.com/scalesetpriority
              operator: In
              values: [spot]
```

You need both parts. With only the toleration, the pod *may* use the spot node
but usually stays on the core node. With only the affinity, it can never be
scheduled.

- **Dev and staging only.** For a production workload, the platform team will
  ask you to remove the opt-in.
- **`files-shared` volumes, ConfigMaps and the shared Postgres work unchanged.**
  Talk to infra before you combine spot with a `disk-*` PVC.
- **Check where a pod runs** with `kubectl -n <ns> get pods -o wide`. The node
  name contains `spot`.


State that must survive a pod restart. `emptyDir` does not, and **`hostPath` is
rejected at admission** by the namespace's Pod Security level — a hostPath pod
reaches the node, so that door is closed deliberately
([security.md](security.md) §2).

Pick the smallest tier that fits. A `disk-*` PVC is the last resort, not the
default: **attached disks are the cluster's binding scaling limit**, and the
platform's own components already hold half the node's budget
([decisions.md](decisions.md) entry 18).

| Your need | Use | Costs a disk? |
|---|---|---|
| A few KB, key-value | a ConfigMap (or Secret) your app writes | no |
| Structured, queryable, transactional | the shared PostgreSQL — [Add a database](#add-a-database-postgresql) | no |
| Files, a few MB to GB | a `files-shared` PVC | **no** |
| High-IOPS block storage | a `disk-*` PVC | **yes — ask infra first** |

Object storage is not on this list. The cluster's `telemetry-store` backs Loki and
Thanos and is not offered to projects; [decisions.md](decisions.md) entry 17 says
why, and what a project-facing object store would take to build.

> **Tell us how often it is written, not just how big it is.** The cluster is
> paid centrally, so your storage choice does not appear on your own budget — but
> it is real money, and one of these tiers bills per operation. A
> `files-shared` volume costs almost nothing to store a few GB, and roughly
> **$85 a month** if an app writes to it once per request at 5 requests a second.
> A `disk-*` PVC of the same size is a flat $2.40 however hard it is used.
>
> So the question that decides the tier is the write pattern:
>
> - **Occasional** — a checkpoint, a config file, a nightly export → `files-shared`
>   is the cheapest thing on this page.
> - **Per request** — session state, a counter, a log → do **not** use
>   `files-shared`. Use the shared PostgreSQL, which is already provisioned and
>   costs nothing per write.
>
> If you are unsure, say so when you ask infra — this one is easy to get wrong
> and invisible when you do.

### A few KB — a ConfigMap the app writes

The app reads and writes one ConfigMap through the Kubernetes API. It needs its
own ServiceAccount and a Role, and **infra commits those** — a ServiceAccount
mints an identity, so it is Layer 1 like a database, not something a project
grants itself ([decisions.md](decisions.md) entry 8).

**Project: ask infra**, saying which app, which namespace(s), and the name you
want for the state object. Then set `serviceAccountName: <app>-state` on your
Pod and read/write the ConfigMap with your language's Kubernetes client. You
create the ConfigMap yourself — it is in your GitOps whitelist, or your app can
create it on first run.

**Infra: grant it.** One commit, in the project's own directory:

```bash
cd "$(git rev-parse --show-toplevel)/k8s/projects/$PROJECT/infra"
cp app-state-rbac.yaml.example app-state-rbac.yaml   # dropping .example is what makes it sync
```

Replace `PROJECT` and `APP` throughout. The template ships **dev and prod** —
RBAC does not cross namespaces, so each environment
needs its own ServiceAccount, Role and RoleBinding. A single-namespace project
deletes the prod half; a project with staging copies one. The template's
`resourceNames` confines the app to its own object; leave it in place.

```bash
cd "$(git rev-parse --show-toplevel)"
git add "k8s/projects/$PROJECT/infra/app-state-rbac.yaml"
git status --short                   # only that file should be staged
git diff --cached                    # check the namespaces and names before pushing
git commit -m "Grant $PROJECT app-state RBAC"
git push
```

Confirm once ArgoCD has synced — and check the scoping actually bites, since a
missing `resourceNames` looks identical until someone tests it:

```bash
SA=system:serviceaccount:<namespace>:<app>-state
kubectl auth can-i update configmaps/<app>-state -n <namespace> --as=$SA   # yes
kubectl auth can-i update configmaps/other       -n <namespace> --as=$SA   # no
kubectl auth can-i get    secrets                -n <namespace> --as=$SA   # no
```

> **The filename matters.** The `project-infra` ApplicationSet syncs an explicit
> list of filenames, and **a file matching none of them is ignored silently** —
> ArgoCD still reports `Synced`/`Healthy`. `app-state-rbac.yaml` is on that list;
> a different name is not. If the RBAC never appears, check the name first.

**Limits.** The API server caps a ConfigMap or Secret at **1 MiB** and rejects
anything larger outright. Every write goes through etcd and rewrites the whole
object, so this suits state written occasionally — a cursor, a checkpoint, a
small config — not a write per request. Stay well under the cap rather than
approaching it. **If the content is sensitive, use a `Secret` instead**; the
mechanics are identical, and `admin` in your own namespace can read it either
way.

### A few MB of files — a `files-shared` PVC

For anything file-shaped that a ConfigMap cannot hold. This is the honest
`hostPath` replacement, and it is better than what it replaces: `ReadWriteMany`,
so it survives the pod being rescheduled to another node.

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: APP-state
  namespace: PROJECT-dev
spec:
  accessModes: ["ReadWriteMany"]
  storageClassName: files-shared
  resources:
    requests:
      storage: 1Gi
```

Mount it as usual. **It is backed up daily by file copy, but only while a pod
mounts it.** Velero copies the files through the running pod's mount, so a PVC
that no pod mounts at 02:00 is skipped without an error. The copy is not
point-in-time: a file being written during the backup can be captured
half-written. See the Velero note below and `decisions.md` entry 30.

**Why this one does not cost a disk.** `files-shared` is backed by
`file.csi.azure.com` — an SMB share over the network, not a block device
attached to the node — so the attached-disk ceiling does not apply.

**Use the class name, not the provisioner.** `files-shared` is this platform's
name for "a shared filesystem"; the Azure driver behind it is an implementation
detail that infra can change. Writing `azurefile-csi` in your manifests instead
pins them to Azure, and moving the cluster would then mean editing every
project's repo — see [Portability](../README.md#portability).

**Limits.** SMB semantics: higher latency, weaker file locking, no `O_DIRECT`.
Fine for state and config files. **Do not put a SQLite database on it** — that
combination corrupts under lock contention. Use the shared PostgreSQL for
anything wanting real transactions.

**And it bills per operation.** Storing the data is the cheap part; every write
and directory listing is charged. That is why the write pattern decides the tier
— see the note above the table. Occasional writes are cents a month; a write per
request is not.

### When you genuinely need a `disk-*` PVC

Real block storage, high IOPS. **Talk to infra before committing one.** The node
takes a fixed number of attached disks and the platform already uses half of
them; nothing warns you when the pool runs out, because the limit is enforced by
Azure at attach time rather than by the scheduler. It surfaces as a pod stuck
starting.

## Namespace & PVC backups (Velero)

**Every project namespace is backed up automatically — no onboarding step is
needed.** Velero runs two schedules (`k8s/infra-manifest/velero/schedules/`):

| Schedule | What | When | Retention |
|---|---|---|---|
| `daily-projects` | every project namespace (all except infra ns), **incl. PVC data** | 02:00 daily | 14 days |
| `weekly-full` | the whole cluster (all namespaces) as a safety net | 03:00 Sundays | 90 days |

So a project asking "please back up my PVC" already has it: their namespace and
its persistent volumes are captured daily. Backups go to the `velero` container
in the durable backup storage account (external to the cluster).

> **PVC data capture requires a `VolumeSnapshotClass`** labeled
> `velero.io/csi-volumesnapshot-class: "true"` — provided by
> `k8s/infra-manifest/cluster-infra/snapshotclass/disk-snapshot.yaml`. Without
> it, backups capture namespace/object state but **not** volume contents. (The
> weekly full backup may report `PartiallyFailed` on a few un-snapshottable
> cluster resources — that's expected; it's a best-effort safety net.)
>
> **The only such class is for `disk.csi.azure.com`.** `files-shared` (Azure
> Files) volumes are copied file by file instead, by Velero's node-agent with
> Kopia (`velero/schedules/volume-policy.yaml`, `decisions.md` entry 30). Verify
> them with `velero backup describe <backup-name> --details`, under
> `Pod Volume Backups`. A `files-shared` PVC that no pod mounts is not in that
> list.

> **`kubectl get volumesnapshot` returns nothing after a successful backup — do
> not read that as failure.** Velero deletes the temporary `VolumeSnapshot`
> object once the durable Azure snapshot exists, and records the snapshot ID in
> the backup. Verify the right way:
> ```bash
> velero backup describe <backup-name> --details    # CSI Snapshots ... Result: succeeded
> ```
> An empty `volumesnapshot` list is the normal steady state.

### Restore a namespace or PVC

> **Verified end-to-end on this cluster (2026-08-10):** backup with a real Azure
> disk snapshot, PVC and pod deleted, restored in place, file contents
> byte-identical (MD5 matched, including an 8 MB random blob); and restored into
> a second namespace with the same checksums. The two gotchas below both came
> out of that test.

Restores need the Velero CLI (`velero` — install from the Velero releases) with
`KUBECONFIG` pointing at the cluster.

1. **Find the backup** to restore from:
   ```bash
   velero backup get                          # list backups
   velero backup describe <backup-name>       # what it contains
   ```
2. **Restore a whole namespace** (recreates its objects + PVCs from snapshots):
   ```bash
   velero restore create --from-backup <backup-name> \
     --include-namespaces <project>-prod
   ```
3. **Restore into a different namespace** (e.g. to inspect data without
   clobbering the live one):
   ```bash
   velero restore create --from-backup <backup-name> \
     --include-namespaces <project>-prod \
     --namespace-mappings <project>-prod:<project>-restore
   ```
4. **Restore only specific resources** — **`--include-resources` silently breaks
   CSI restores.** A filter that omits the snapshot objects produces a restore
   that reports `Completed` while the PVC sits `Pending` **forever**: its
   `dataSource` points at a `VolumeSnapshot` the filter excluded. The tell is
   `CSI Snapshot Restores: <none included>` in `velero restore describe`.
   Either omit the filter, or include the snapshot kinds explicitly:
   ```bash
   velero restore create --from-backup <backup-name> \
     --include-namespaces <project>-prod \
     --include-resources persistentvolumeclaims,persistentvolumes,volumesnapshots,volumesnapshotcontents
   ```
5. **A `files-shared` volume is refilled after its pod starts.** Velero
   recreates the PVC empty and adds an init container (`restore-wait`) to the
   restored pod. The init container blocks the app until the node-agent has
   copied the files back. A pod stuck in `Init` during a restore is waiting
   for that copy; `velero restore describe <restore-name> --details` shows its
   progress under `Pod Volume Restores`.
6. **Watch it**:
   ```bash
   velero restore describe <restore-name>
   velero restore logs <restore-name>
   ```

> Velero does not overwrite existing resources by default — to restore over a
> live namespace you typically delete the target objects first, or restore into
> a mapped namespace and swap. Test the exact flow before relying on it.

## Removing a project

> **Removing `k8s/projects/<project>/` from `main` deletes the project's live
> namespaces and everything in them, volumes included.** Renaming the directory
> does the same. `prune: false` does not prevent it. The ApplicationSet deletes
> the Application it generated, and that Application's
> `resources-finalizer.argocd.argoproj.io` finalizer then deletes everything it
> manages. The volumes go too, because their reclaim policy is `Delete`.

What `prune: false` does protect against is smaller: removing one file while the
Application remains.

| Removed from `main` | What happens in the cluster |
|---|---|
| the whole `k8s/projects/<project>/` directory | every namespace of the project is deleted, with its data |
| `gitops.yaml`, or one environment in it | the workload ArgoCD deployed for it is deleted, including PVCs from the project's repo; the namespace stays |
| one file in `infra/`, such as `namespace-staging.yaml` | nothing; delete the live object by hand afterwards |

**To remove a whole project:**

1. **Save what must be kept.** Check that the latest `daily-projects` backup
   completed and contains the namespaces
   ([backups](#namespace--pvc-backups-velero)). Backups expire after 14 days
   (daily) or 90 days (weekly), so copy out anything needed for longer.
2. **Retire its shared database**, if it has one, as described in
   [postgres.md](postgres.md). It lives outside the project's namespaces, so the
   next step does not touch it.
3. **Remove the project in a PR**, and say in the description that merging deletes
   the namespaces. Remove `k8s/projects/<project>/`, and where they exist
   `k8s/argocd/projects/<project>.yaml` and the project's
   [Dex client](#github-login-for-the-projects-own-identity-provider).
4. **After the merge, check that it is gone:**

   ```bash
   kubectl -n argocd get app | grep <project>                   # nothing
   kubectl get ns -l scouterna.se/project=<project>             # nothing
   ```

   If a namespace is still there once its Application is gone, delete it with
   `kubectl delete ns <namespace>`.
5. **Delete the AppProject last**, once no Application uses it:
   `kubectl -n argocd delete appproject <project>`. The `argocd-projects` app does
   not prune, so removing the file leaves the live object behind.

**To remove one environment**, take a backup as above, then remove its entry in
`gitops.yaml` and its files in `infra/` in one PR. After the merge, wait until
ArgoCD has picked it up (about three minutes). The two revisions must match:

```bash
git fetch origin && git rev-parse origin/main
kubectl -n argocd get app project-infra-<project> -o jsonpath='{.status.sync.revision}{"\n"}'
kubectl -n argocd get app <project>-<env>                    # NotFound
```

Then delete the namespace with `kubectl delete ns <project>-<env>`, and check a
minute later that it has not come back.

> **Do not delete a namespace while its manifest is still on `main`.** `selfHeal`
> recreates it, empty, and the project's own Application may deploy into it again.

## Governance by observation (what the infra group watches)

- Grafana dashboard "Namespace Resource Usage" — CPU/memory/PVC per namespace.
- Soft-threshold alerts (`governance-observation` PrometheusRule) notify the
  infra group if a namespace requests a large share of the cluster or a PVC
  fills up. They never block.
- If a namespace starves others, the infra group applies a reactive
  LimitRange / ResourceQuota (`k8s/infra-manifest/cluster-infra/monitor-limits/`)
  to that specific namespace — a temporary corrective, removed once resolved.
