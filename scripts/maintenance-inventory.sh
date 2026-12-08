#!/usr/bin/env bash
# Print every version pin the platform has, next to the newest upstream release
# (docs/maintenance-checklist.md, step 2). Only reads: Git, upstream registries,
# and — for the two pins that are not in Git — the cluster and Azure.
#
# Needs helm, yq (mikefarah v4), jq, curl and gh. kubectl and az are optional;
# without them the ArgoCD and AKS rows say so instead of failing.
#
# "latest" is the newest release, not a recommendation: Loki's grafana.github.io
# 7.x is a different product, and the Gateway API CRDs follow Traefik, not their
# own latest. Read maintenance.md before acting on a row.
set -uo pipefail

# Fail fast: a missing tool otherwise drops rows or prints "?" without an error.
missing=()
for c in helm jq curl gh; do command -v "$c" >/dev/null || missing+=("$c"); done
[[ $(yq --version 2>/dev/null) == *mikefarah* ]] || missing+=("yq (mikefarah v4)")
if ((${#missing[@]})); then
  echo "Missing: ${missing[*]}." >&2; exit 1
fi

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel 2>/dev/null) \
  || { echo "Cannot find the repo root from $0." >&2; exit 1; }
cd "$root" || exit 1

row() { printf '%-26s %-34s %s\n' "$1" "$2" "$3"; }
gh_latest() { gh release view -R "$1" --json tagName -q .tagName 2>/dev/null || echo '?'; }

row COMPONENT PINNED LATEST
row --------- ------ ------

# Helm charts: every source with a `chart:` in an infra Application.
for f in k8s/argocd/infra-apps/*.yaml; do
  yq -r '(.spec.sources // [.spec.source])[] | select(.chart) | [.repoURL, .chart, .targetRevision] | @tsv' "$f"
done | while IFS=$'\t' read -r repo chart pin; do
  [[ -n $chart ]] || continue
  latest=$(helm show chart "$chart" --repo "$repo" 2>/dev/null \
    | yq -r '.version + " (app " + .appVersion + ")"') || latest='?'
  row "$chart" "$pin" "${latest:-?}"
done

# Gateway API CRDs: a git tag, pinned to what Traefik is built against.
gw_pin=$(yq -r '.spec.source.targetRevision' k8s/argocd/infra-apps/gateway-api-crds.yaml)
tr_app=$(helm show chart traefik --repo https://traefik.github.io/charts 2>/dev/null | yq -r .appVersion)
gw_tr=$(curl -fsS "https://raw.githubusercontent.com/traefik/traefik/$tr_app/go.mod" 2>/dev/null \
  | awk '$1=="sigs.k8s.io/gateway-api"{print $2}')
row gateway-api-crds "$gw_pin" "${gw_tr:-?} (Traefik $tr_app's go.mod)"

# Images pinned in files rather than by targetRevision.
hl=$(yq -r '.spec.template.spec.containers[0].image' k8s/infra-manifest/headlamp/deployment.yaml)
row headlamp "${hl##*:}" "$(gh_latest kubernetes-sigs/headlamp)"

bc=$(grep -oE 'plugin-barman-cloud:v[0-9.]+' k8s/infra-manifest/barman-cloud-plugin/manifest.yaml | head -1)
row barman-cloud-plugin "${bc##*:}" "$(gh_latest cloudnative-pg/plugin-barman-cloud)"

silo=$(yq -r '.image.tag' k8s/infra-manifest/telemetry-store/values.yaml)
row telemetry-store-image "${silo%%@*}" "$(gh_latest pgsty/silo)"

# Postgres: newest build of the same major and flavour (e.g. 17.x-*-standard-trixie).
# ghcr lists tags unsorted, so read every page (~13).
pg=$(yq -r 'select(.kind=="Cluster") | .spec.imageName' k8s/infra-manifest/postgres/cluster.yaml)
pg_tag=${pg##*:}; pg_major=${pg_tag%%.*}; pg_flavour=${pg_tag#*-*-}
token=$(curl -fsS "https://ghcr.io/token?scope=repository:cloudnative-pg/postgresql:pull" | jq -r .token)
url="/v2/cloudnative-pg/postgresql/tags/list?n=1000"; pg_tags=""
while [[ -n $url ]]; do
  hdr=$(mktemp)
  page=$(curl -fsS -D "$hdr" -H "Authorization: Bearer $token" "https://ghcr.io$url" | jq -r '.tags[]?')
  pg_tags+=$page$'\n'
  url=$(grep -i '^link:' "$hdr" | sed -E 's/.*<([^>]+)>.*/\1/'); rm -f "$hdr"
done
pg_latest=$(grep -E "^$pg_major\.[0-9]+-[0-9]{12}-$pg_flavour\$" <<<"$pg_tags" | sort -V | tail -1)
row postgres-image "$pg_tag" "${pg_latest:-?}"

# Not in Git: ArgoCD (installed by hand, install.md) and the AKS minor.
if argo=$(kubectl -n argocd get deploy argocd-server -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null); then
  argo=${argo##*:}; minor=${argo%.*}
  same=$(gh release list -R argoproj/argo-cd --exclude-pre-releases -L 30 --json tagName -q '.[].tagName' \
    | grep -E "^${minor//./\\.}\." | sort -V | tail -1)
  row argocd "$argo (live)" "${same:-?} in $minor; newest $(gh_latest argoproj/argo-cd)"
else
  row argocd '? (kubectl missing or no cluster access)' "$(gh_latest argoproj/argo-cd)"
fi

# sed, not grep -P: BSD/macOS grep has no PCRE.
param() { sed -n "s/^param $1 = '\([^']*\)'.*/\1/p" infra/env/webservices.bicepparam; }
k8s=$(param kubernetesVersion)
region=$(param location); region=${region:-swedencentral}
if aks=$(az aks get-versions -l "$region" -o json 2>/dev/null); then
  # Minors in standard support; LTS-only ones need the Premium tier.
  offered=$(jq -r '[.values[] | select(.isPreview != true)
    | select(.capabilities.supportPlan | index("KubernetesOfficial")) | .version] | sort_by(split(".") | map(tonumber)) | join(" ")' <<<"$aks")
  row aks-kubernetes "$k8s" "standard support in $region: $offered"
else
  row aks-kubernetes "$k8s" '? (az missing or not logged in)'
fi
