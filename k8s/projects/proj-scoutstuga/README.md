# proj-scoutstuga

[Scoutstuga.se](https://scoutstuga.se), Scouterna's register of cabins, scout
halls and campsites for rent. Moving here from an Azure Web App.

| Environment | Namespace | Address |
|---|---|---|
| dev | `proj-scoutstuga-dev` | https://scoutstuga-dev.app.ws.scouterna.net |
| prod | `proj-scoutstuga-prod` | https://scoutstuga.se, and app.scoutstuga.se which redirects there |

The workload and its sealed secrets live in the public repo
[Scouterna/scoutstuga-v2](https://github.com/Scouterna/scoutstuga-v2), in
`k8s/dev` and `k8s/prod` on `main`. The data stays outside the cluster, in Azure
Cosmos DB and Blob Storage.

## What is here

| File | What |
|---|---|
| `gitops.yaml` | registers `k8s/dev` with ArgoCD (automated, no self-heal). `k8s/prod` is added at go-live |
| `infra/namespace-dev.yaml`, `infra/namespace-prod.yaml` | the namespaces, Pod Security `baseline` |
| `infra/developer-rbac.yaml` | the team's access |

Elsewhere in this repo: the AppProject `k8s/argocd/projects/proj-scoutstuga.yaml`.
