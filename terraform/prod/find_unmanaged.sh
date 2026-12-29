#!/usr/bin/env bash
# find-unmanaged.sh
set -euo pipefail
export LC_ALL=C

PROJECT="${1:?usage: $0 <project-id> [tf-dir ...]}"
shift
TF_DIRS=("${@:-.}")
IGNORE_FILE="${IGNORE_FILE:-.unmanaged-ignore}"   # optional: extra regexes, one per line

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

PROJECT_NUMBER=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')

join_re() { local IFS='|'; echo "$*"; }

# Asset types that are runtime/child objects or project metadata, not managed in Terraform here
DENY_TYPES=(
  '.*k8s\.io/.*'                                    # in-cluster objects (Pods, Deployments, ...)
  'artifactregistry\.googleapis\.com/(?!Repository$).*'  # images, packages, versions, tags
  'containerregistry\.googleapis\.com/Image'
  'compute\.googleapis\.com/(InstanceSettings|Project)'
  'cloudresourcemanager\.googleapis\.com/Project'
  'cloudbilling\.googleapis\.com/ProjectBillingInfo'
  'cloudkms\.googleapis\.com/CryptoKeyVersion'
  'secretmanager\.googleapis\.com/SecretVersion'
  'maintenance\.googleapis\.com/ResourceMaintenance'
  'iam\.googleapis\.com/ServiceAccountKey'
  'run\.googleapis\.com/(Revision|Execution)'
  'appengine\.googleapis\.com/Version'
  'dataflow\.googleapis\.com/Job'
  'dataproc\.googleapis\.com/(Job|Batch)'
  'serviceusage\.googleapis\.com/Service'           # remove if you manage APIs via google_project_service
)

# Names of resources created by GKE controllers or Google defaults.
# These (and IGNORE_FILE regexes) match the normalized name, i.e. the name as printed.
DENY_NAMES=(
  '/firewalls/(k8s-|k8s2-|gke-)'
  '/(forwardingRules|targetPools|backendServices|healthChecks|urlMaps|targetHttpProxies|targetHttpsProxies|targetTcpProxies|networkEndpointGroups|sslCertificates|addresses)/(k8s-|k8s1-|k8s2-|a[0-9a-f]{31}$)'
  '/(instanceGroups|instanceGroupManagers|instanceTemplates)/gke-'
  '/routes/default-route-'
  '/(sinks|buckets)/_(Default|Required)$'
  '/serviceAccounts/([0-9]+-compute@developer|[^/]+@appspot)\.gserviceaccount\.com$'
  '^(artifacts\.|staging\.|[a-z]+\.artifacts\.|gcf-(v2-)?sources-|gcf-v2-uploads-|run-sources-|dataproc-(staging|temp)-)'
  '_cloudbuild$'
  '/entryGroups/@'                                  # Dataplex system entry groups
  '/topics/container-analysis-(notes|occurrences)-v'
  '/osPolicyAssignments/goog-ops-agent-'
  '/namespaces/goog-psc-default$'
)

# Label keys set on controller-managed resources (GKE nodes/volumes, Dataproc, ...)
DENY_LABELS='^goog-(gke|k8s|dataproc|managed-by)'

# Descriptions set by GKE (PVC disks, LB forwarding rules, firewalls, ...)
DENY_DESC='kubernetes\.io/|gke-'

if [[ -f "$IGNORE_FILE" ]]; then
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] || DENY_NAMES+=("$line")
  done < "$IGNORE_FILE"
fi

normalize() {
  # Operates on the first tab-separated column (the resource name)
  sed -E \
    -e 's#^//[^/]+/##' \
    -e 's#^https://[^/]+/([^/]+/)?v[0-9a-z]+/##' \
    -e "s#projects/${PROJECT_NUMBER}/#projects/${PROJECT}/#g" \
    -e 's#/(zones|regions)/([^/]+)/clusters/#/locations/\2/clusters/#' \
    -e "s#^transferJobs/#projects/${PROJECT}/transferJobs/#" \
  | sort -u
}

# 1. Everything in GCP, minus noise
gcloud asset search-all-resources \
  --scope="projects/${PROJECT}" \
  --format=json \
  | jq -r \
      --arg types  "^($(join_re "${DENY_TYPES[@]}"))$" \
      --arg labels "$DENY_LABELS" \
      --arg desc   "$DENY_DESC" '
      .[]
      | select(.assetType | test($types) | not)
      | select((.labels // {}) | keys | any(test($labels)) | not)
      | select((.description // "") | test($desc) | not)
      | "\(.name)\t\(.assetType)"
    ' \
  | normalize \
  | jq -rR --arg names "$(join_re "${DENY_NAMES[@]}")" \
      'select(split("\t")[0] | test($names) | not)' \
  > "$TMP/gcp_assets.tsv"

# 2. Everything in Terraform state
for dir in "${TF_DIRS[@]}"; do
  terraform -chdir="$dir" show -json \
    | jq -r '
        .. | objects
        | select(has("address") and has("values") and .mode == "managed")
        | .values
        | (.self_link, .id, .name)
        | select(type == "string")
      ' > "$TMP/dir_known.txt"
  # `terraform show` succeeds with no state, which would make the report meaningless
  if [[ ! -s "$TMP/dir_known.txt" ]]; then
    echo "error: no managed resources in Terraform state for '$dir' (wrong directory or workspace?)" >&2
    exit 1
  fi
  cat "$TMP/dir_known.txt" >> "$TMP/known_raw.txt"
done
normalize < "$TMP/known_raw.txt" > "$TMP/known.txt"

# 3. Instances created by MIGs (incl. non-GKE autoscalers) and their disks count as "known"
gcloud compute instances list --project "$PROJECT" \
  --filter='metadata.items.key:created-by' \
  --format='value(selfLink)' > "$TMP/mig_instances.txt" 2>/dev/null || true

if [[ -s "$TMP/mig_instances.txt" ]]; then
  {
    cat "$TMP/mig_instances.txt"
    gcloud compute disks list --project "$PROJECT" --format=json \
      | jq -r --rawfile mig "$TMP/mig_instances.txt" '
          ($mig | split("\n") | map(select(length > 0))) as $m
          | .[]
          | select((.users // []) | any(. as $u | $m | index($u)))
          | .selfLink
        '
  } | normalize >> "$TMP/known.txt"
fi

# 4. In GCP but not known to Terraform, grouped by type
awk -F'\t' 'NR==FNR { known[$0]; next } !($1 in known)' \
  "$TMP/known.txt" "$TMP/gcp_assets.tsv" \
  | sort -t$'\t' -k2,2 -k1,1 \
  | column -t -s$'\t'
