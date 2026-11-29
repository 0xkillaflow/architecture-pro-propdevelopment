#!/usr/bin/env bash
set -euo pipefail

task_dir="$(cd "$(dirname "$0")/.." && pwd)"
context="${KUBE_CONTEXT:-propdevelopment-sprint5}"
kubectl --context "$context" apply -f "$task_dir/01-create-namespace.yaml"

expect_restricted_denial() {
  local manifest="$1" detail="$2" output
  if output="$(kubectl --context "$context" create --dry-run=server -f "$manifest" 2>&1)"; then
    echo "Ошибка: $(basename "$manifest") прошёл PodSecurity." >&2
    return 1
  fi
  if [[ "$output" != *"violates PodSecurity"* || "$output" != *"$detail"* ]]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
  printf '%s\n' "$output"
}

expect_restricted_denial "$task_dir/insecure-manifests/01-privileged-pod.yaml" 'privileged'
expect_restricted_denial "$task_dir/insecure-manifests/02-hostpath-pod.yaml" 'hostPath'
expect_restricted_denial "$task_dir/insecure-manifests/03-root-user-pod.yaml" 'runAsUser=0'
kubectl --context "$context" apply --dry-run=server -f "$task_dir/secure-manifests"
