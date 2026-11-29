#!/usr/bin/env bash
set -euo pipefail
umask 077

context="${KUBE_CONTEXT:-propdevelopment-sprint5}"
credentials_dir="${LAB_CREDENTIALS_DIR:-$(mktemp -d)}"
mkdir -p "$credentials_dir"
work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT

config_fields="$(kubectl --context "$context" config view --minify --flatten --raw \
  -o jsonpath='{.clusters[0].cluster.server}{"\n"}{.clusters[0].cluster.certificate-authority-data}')"
server="${config_fields%%$'\n'*}"
ca_data="${config_fields#*$'\n'}"
if [[ -z "$server" || -z "$ca_data" || "$server" == "$ca_data" ]]; then
  echo "в контексте $context нужны адрес API и сертификат центра сертификации" >&2
  exit 1
fi
printf '%s' "$ca_data" | openssl base64 -d -A > "$work_dir/ca.crt"

create_user() {
  local username="$1" group="$2" namespace="$3"
  local key="$work_dir/$username.key" cert="$work_dir/$username.crt"
  local config="$credentials_dir/$username.kubeconfig" csr
  if [[ -e "$config" ]]; then
    echo "файл $config уже существует. Укажите отдельный каталог" >&2
    return 1
  fi

  openssl req -new -newkey rsa:2048 -nodes -keyout "$key" \
    -subj "/CN=$username/O=$group" -out "$work_dir/$username.csr"
  csr="$(kubectl --context "$context" create -f - -o name <<YAML
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  generateName: $username-
spec:
  request: $(openssl base64 -A -in "$work_dir/$username.csr")
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 28800
  usages: ["client auth"]
YAML
)"
  kubectl --context "$context" certificate approve "$csr"
  kubectl --context "$context" wait --for=jsonpath='{.status.certificate}' "$csr" --timeout=60s
  kubectl --context "$context" get "$csr" -o jsonpath='{.status.certificate}' |
    openssl base64 -d -A > "$cert"

  local temp_config="$work_dir/$username.kubeconfig"
  kubectl --kubeconfig "$temp_config" config set-cluster "$context" \
    --server="$server" --certificate-authority="$work_dir/ca.crt" --embed-certs=true
  kubectl --kubeconfig "$temp_config" config set-credentials "$username" \
    --client-certificate="$cert" --client-key="$key" --embed-certs=true
  kubectl --kubeconfig "$temp_config" config set-context "$context" \
    --cluster="$context" --user="$username" --namespace="$namespace"
  kubectl --kubeconfig "$temp_config" config use-context "$context"
  mv -n "$temp_config" "$config"
  printf '%s\n' "$config"
}

create_user observer pd-observers default
create_user sales-operator pd-sales-ops sales
create_user utilities-operator pd-utilities-ops utilities
create_user security-auditor pd-security default
