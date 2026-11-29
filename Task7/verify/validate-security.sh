#!/usr/bin/env bash
set -euo pipefail

task_dir="$(cd "$(dirname "$0")/.." && pwd)"
context="${KUBE_CONTEXT:-propdevelopment-sprint5}"
check_namespace=audit-zone-gatekeeper

kubectl --context "$context" -n gatekeeper-system rollout status deployment/gatekeeper-controller-manager --timeout=120s
kubectl --context "$context" wait --for=jsonpath='{.status.byPod[0].enforced}'=true --timeout=120s \
  podnoprivilege/deny-privileged podnohostpath/deny-hostpath podsecureidentity/require-secure-identity

kubectl --context "$context" create -f - <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: $check_namespace
  labels:
    pod-security.kubernetes.io/enforce: privileged
YAML
trap 'kubectl --context "$context" delete namespace "$check_namespace" --wait=false' EXIT

expect_gatekeeper_denial() {
  local constraint="$1" detail="$2" output
  if output="$(kubectl --context "$context" create --dry-run=server -f - 2>&1)"; then
    echo "Ошибка: Gatekeeper пропустил нарушение $constraint." >&2
    return 1
  fi
  if [[ "$output" != *"validation.gatekeeper.sh"* || "$output" != *"[$constraint]"* || "$output" != *"$detail"* ]]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
  printf '%s\n' "$output"
}

insecure="$task_dir/insecure-manifests"
sed "s/namespace: audit-zone/namespace: $check_namespace/" "$insecure/01-privileged-pod.yaml" |
  expect_gatekeeper_denial deny-privileged 'privileged: true'
sed "s/namespace: audit-zone/namespace: $check_namespace/" "$insecure/02-hostpath-pod.yaml" |
  expect_gatekeeper_denial deny-hostpath 'hostPath'
sed "s/namespace: audit-zone/namespace: $check_namespace/" "$insecure/03-root-user-pod.yaml" |
  expect_gatekeeper_denial require-secure-identity 'runAsNonRoot: true'
sed -e 's/name: secure-01/name: writable-rootfs/' -e 's/readOnlyRootFilesystem: true/readOnlyRootFilesystem: false/' \
  "$task_dir/secure-manifests/01-secure.yaml" |
  expect_gatekeeper_denial require-secure-identity 'readOnlyRootFilesystem: true'
kubectl --context "$context" apply --dry-run=server -f "$task_dir/secure-manifests"
