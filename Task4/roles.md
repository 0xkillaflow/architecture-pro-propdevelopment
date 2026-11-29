# Роли Kubernetes

| Роль | Права роли | Группы пользователей |
| --- | --- | --- |
| cluster-observer | get, list, watch для namespace, узлов, подов, сервисов, событий и контроллеров приложений во всём кластере. | pd-observers: сотрудники эксплуатации, которым нужен обзор состояния кластера|
| domain-configurator | Просмотр ресурсов приложений, изменение масштаба Deployment и обновление ConfigMap app-settings только в namespace своего домена. Создание ConfigMap и изменение шаблонов подов остаются у ответственного за развёртывание. | pd-sales-ops, pd-utilities-ops, pd-finance-ops, pd-data-ops: DevOps и инженеры эксплуатации соответствующего домена |
| domain-secret-reader| get для Secret по имени в бизнес-namespace. Для диагностики по согласованной заявке | pd-security: специалист по ИБ |

ClusterRoleBinding нужен только для просмотра всего кластера. Права настройки и чтения секретов выдаются через RoleBinding в namespace sales, utilities, finance и data. Группа ЖКУ отвечает за utilities, в том числе за новый адаптер умного дома. Учебные роли не дают права на RBAC, pods/exec и системные namespace за пределами просмотра разрешённых ресурсов

## Запуск и проверка

Запуск из корня репозитория. По умолчанию скрипты используют контекст `propdevelopment-sprint5`. Для другого контекста нужно задайте `KUBE_CONTEXT`. Сертификаты для четырёх учебных пользователей действуют до 8 часов.  В рабочей среде группы назначаются через корпоративный провайдер с отзывом доступа

```bash
minikube start -p propdevelopment-sprint5 --driver=docker --cni=calico
bash Task4/create-roles.sh
bash Task4/bind-roles.sh
export LAB_CREDENTIALS_DIR="$(mktemp -d)"
bash Task4/create-users.sh

kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/observer.kubeconfig" auth can-i list pods -A
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/observer.kubeconfig" auth can-i get secrets/pd-test -n sales
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/sales-operator.kubeconfig" auth can-i patch deployments --subresource=scale -n sales
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/sales-operator.kubeconfig" auth can-i patch deployments --subresource=scale -n utilities
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/sales-operator.kubeconfig" auth can-i create pods -n sales
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/utilities-operator.kubeconfig" auth can-i patch configmaps/app-settings -n utilities
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/security-auditor.kubeconfig" auth can-i get secrets/pd-test -n sales
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/security-auditor.kubeconfig" auth can-i list secrets -n sales
kubectl --kubeconfig "$LAB_CREDENTIALS_DIR/security-auditor.kubeconfig" auth can-i get secrets/pd-test -n kube-system
```

Ожидаемые ответы по порядку: `yes`, `no`, `yes`, `no`, `no`, `yes`, `yes`, `no`, `no`
