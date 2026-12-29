# proj-scoutstuga

[Scoutstuga.se](https://scoutstuga.se), Scouterna's register of cabins, scout
halls and campsites for rent. Moving here from an Azure Web App.

| Environment | Namespace | Address |
|---|---|---|
| dev | `proj-scoutstuga-dev` | https://scoutstuga-dev.app.ws.scouterna.net |
| prod | `proj-scoutstuga-prod` | https://scoutstuga.se. app.scoutstuga.se and www.scoutstuga.se redirect there |

The workload and its sealed secrets live in the public repo
[Scouterna/scoutstuga-v2](https://github.com/Scouterna/scoutstuga-v2), in
`k8s/dev` and `k8s/prod` on `main`. The data stays outside the cluster, in Azure
Cosmos DB and Blob Storage.

DNS is managed by the project at webbplatsen.se. `app` and `www` are CNAMEs to
`ip1.ws.scouterna.net`, but scoutstuga.se itself has to be an A and an AAAA record
with the load balancer's addresses. Tell the project if those change.

## What is here

| File | What |
|---|---|
| `gitops.yaml` | registers `k8s/dev` (automated, no self-heal) and `k8s/prod` (automated) with ArgoCD |
| `infra/namespace-dev.yaml`, `infra/namespace-prod.yaml` | the namespaces, Pod Security `baseline` |
| `infra/developer-rbac.yaml` | the team's access |

Elsewhere in this repo: the AppProject `k8s/argocd/projects/proj-scoutstuga.yaml`.
