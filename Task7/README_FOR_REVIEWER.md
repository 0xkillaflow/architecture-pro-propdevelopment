# Проверка безопасности подов

Нужно запускать из корня репозитория на отдельном профиле Minikube. Нужны kubectl, minikube и `jq` для включения аудита

```bash
minikube start -p propdevelopment-sprint5 --driver=docker --cni=calico
export KUBE_CONTEXT=propdevelopment-sprint5

bash Task7/verify/verify-admission.sh

kubectl --context "$KUBE_CONTEXT" apply -f \
  https://raw.githubusercontent.com/open-policy-agent/gatekeeper/v3.22.2/deploy/gatekeeper.yaml
kubectl --context "$KUBE_CONTEXT" -n gatekeeper-system rollout status \
  deployment/gatekeeper-controller-manager --timeout=180s

kubectl --context "$KUBE_CONTEXT" apply -f Task7/gatekeeper/constraint-templates
kubectl --context "$KUBE_CONTEXT" wait --for=condition=Established --timeout=90s \
  crd/podnohostpath.constraints.gatekeeper.sh \
  crd/podnoprivilege.constraints.gatekeeper.sh \
  crd/podsecureidentity.constraints.gatekeeper.sh
kubectl --context "$KUBE_CONTEXT" apply -f Task7/gatekeeper/constraints

bash Task7/verify/validate-security.sh
kubectl --context "$KUBE_CONTEXT" apply -f Task7/secure-manifests
kubectl --context "$KUBE_CONTEXT" -n audit-zone wait --for=condition=Ready \
  pod/secure-01 pod/secure-02 pod/secure-03 --timeout=120s
```

Первый скрипт ожидает три отказа от PodSecurity Admission и успех для трёх исправленных манифестов. Второй проверяет ответы Gatekeeper для `privileged`, `hostPath`, запуска от root и записываемой корневой ФС. Для первых трёх проверок он создаёт временный namespace, чтобы отделить ответ Gatekeeper от ответа PodSecurity. Запросы выполняются в режиме серверного dry-run  Правило о корневой ФС проверяется прямо в  audit-zone

## Включение аудита API

Блок выполняется в отдельном профиле. Он добавляет флаги аудита и тома в статический манифест API-сервера. При замене манифеста API перезапустится. Если нужен аудит проверок подов, выполните блок перед запуском скриптов выше

```bash
lab="${KUBE_CONTEXT:-propdevelopment-sprint5}"
work="$(mktemp -d)"
minikube -p "$lab" cp Task7/audit-policy.yaml /tmp/propdevelopment-audit-policy.yaml
minikube -p "$lab" ssh -- 'sudo cat /etc/kubernetes/manifests/kube-apiserver.yaml' |
  tr -d '\r' > "$work/kube-apiserver.yaml"

kubectl --context "$lab" create --dry-run=client --validate=false -f "$work/kube-apiserver.yaml" -o json |
  jq '
    .spec.containers[0].command |=
      (map(select(startswith("--audit-") | not)) +
       ["--audit-policy-file=/etc/kubernetes/audit-policy.yaml",
        "--audit-log-path=/var/log/audit.log", "--audit-log-maxbackup=3",
        "--audit-log-maxsize=10", "--audit-log-maxage=7"])
    | .spec.volumes |=
      (map(select(.name != "audit-policy" and .name != "audit-log")) +
       [{"name":"audit-policy","hostPath":{"path":"/etc/kubernetes/audit-policy.yaml","type":"File"}},
        {"name":"audit-log","hostPath":{"path":"/var/log/propdevelopment-audit","type":"Directory"}}])
    | .spec.containers[0].volumeMounts |=
      (map(select(.name != "audit-policy" and .name != "audit-log")) +
       [{"name":"audit-policy","mountPath":"/etc/kubernetes/audit-policy.yaml","readOnly":true},
        {"name":"audit-log","mountPath":"/var/log"}])' > "$work/kube-apiserver-audit.json"
test -s "$work/kube-apiserver-audit.json" &&
  minikube -p "$lab" cp "$work/kube-apiserver-audit.json" /tmp/propdevelopment-apiserver.json &&
  minikube -p "$lab" ssh -- 'sudo install -m 0600 /tmp/propdevelopment-audit-policy.yaml /etc/kubernetes/audit-policy.yaml &&
    sudo install -d -m 0700 /var/log/propdevelopment-audit &&
    sudo install -m 0600 /tmp/propdevelopment-apiserver.json /etc/kubernetes/kube-apiserver-audit.new &&
    sudo mv /etc/kubernetes/kube-apiserver-audit.new /etc/kubernetes/manifests/kube-apiserver.yaml'
```

Когда `kubectl --context "$lab" get --raw=/readyz` вернёт ok, журнал доступен на узле. Политика сохраняет для Secret только метаданные

```bash
minikube -p "$lab" ssh -- 'sudo cat /var/log/propdevelopment-audit/audit.log' |
  tr -d '\r' |
  python3 Task6/filter-audit.py - > "$work/audit-extract.json"
```
