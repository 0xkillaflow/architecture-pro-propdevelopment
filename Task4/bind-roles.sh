#!/usr/bin/env bash
set -euo pipefail

context="${KUBE_CONTEXT:-propdevelopment-sprint5}"
kubectl --context "$context" create clusterrolebinding pd-observers \
  --clusterrole=cluster-observer --group=pd-observers --dry-run=client -o yaml |
  kubectl --context "$context" apply -f -

for namespace in sales utilities finance data; do
  kubectl --context "$context" -n "$namespace" create rolebinding pd-domain-operators \
    --clusterrole=domain-configurator --group="pd-$namespace-ops" --dry-run=client -o yaml |
    kubectl --context "$context" apply -f -

  kubectl --context "$context" -n "$namespace" create rolebinding pd-security \
    --clusterrole=domain-secret-reader --group=pd-security --dry-run=client -o yaml |
    kubectl --context "$context" apply -f -
done
