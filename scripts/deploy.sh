#!/usr/bin/env bash

# Deploys one version of MicroCRM (front and back) in one environment.
#
# Usage:   scripts/deploy.sh ENVIRONMENT VERSION CLUSTER
#          scripts/deploy.sh dev 1.2.0 orion-np-aks
# CLUSTER is a name listed by: kubectl config get-contexts -o name
#
# Before: be connected to the cluster. The namespace microcrm-<environment>
# must exist: the platform team creates it, this script never does.
#
# How it ends:
#   0       the new version runs and answers
#   2       the script itself could not run (wrong argument, missing tool)
#   other   the deployment failed: Helm put the previous version back


# Stop at the first error, instead of going on with the next line
set -euo pipefail

# Show an error message, then stop the script
die() {
  echo "ERROR: $*" >&2
  exit 2
}


# ---------------------------------------------------------------------------
# 1. Check the arguments
# ---------------------------------------------------------------------------

# Refuse to start without exactly three arguments
[[ $# -eq 3 ]] || die "usage: $0 ENVIRONMENT VERSION CLUSTER (example: $0 dev 1.2.0 orion-np-aks)"
# Store each argument, in the order typed, in a variable with a clear name
environment="$1"
version="$2"
cluster="$3"

# Check that Helm is installed
command -v helm >/dev/null 2>&1 || die "'helm' not found in PATH"

# Find the folder of the chart, wherever the script is called from
chart="$(cd "$(dirname "$0")/.." && pwd)/helm/microcrm"

# Pick the settings of this environment and refuse one that has no file
values="$chart/values-$environment.yaml"
[[ -f "$values" ]] || die "unknown environment '$environment': $values does not exist"


# ---------------------------------------------------------------------------
# 2. Deploy
# ---------------------------------------------------------------------------
# One single command, "helm upgrade". Its options are instructions for special
# cases, not steps that run every time:
# --install              if MicroCRM is not there yet, install it
# --rollback-on-failure  if the new pods do not answer, put the previous
#                        version back and fail
# --timeout              how long to wait for the new pods before giving up

echo "Deploying MicroCRM $version to $environment, on cluster $cluster"

# Send the chart to the cluster, with this version and these settings
helm upgrade microcrm "$chart" \
  --install \
  --kube-context "$cluster" \
  --namespace "microcrm-$environment" \
  --values "$values" \
  --set image.tag="$version" \
  --rollback-on-failure \
  --timeout 5m

# Only reached if Helm succeeded
echo "MicroCRM $version runs in $environment"
