#!/usr/bin/env python3
import argparse
import json
from contextlib import nullcontext
from pathlib import Path
import sys
from urllib.parse import parse_qs, urlsplit


CHANGES = {"create", "update", "patch", "delete", "deletecollection"}
SECRET_READS = {"get", "list", "watch"}
BINDINGS = {"rolebindings", "clusterrolebindings"}
FINAL_STAGES = {"ResponseStarted", "ResponseComplete", "Panic"}


def classify(verb, resource, subresource, name, body):
    if resource == "secrets" and verb in SECRET_READS:
        return "secret_access"
    if resource == "pods" and subresource == "exec" and verb in {"create", "get"}:
        return "pod_exec"
    if resource == "pods" and subresource in {None, "ephemeralcontainers"} and verb in CHANGES:
        spec = body.get("spec") or {}
        for field in ("containers", "initContainers", "ephemeralContainers"):
            for container in spec.get(field) or []:
                if (container.get("securityContext") or {}).get("privileged") is True:
                    return "privileged_pod"
    if resource in BINDINGS and verb in CHANGES:
        if (body.get("roleRef") or {}).get("name") == "cluster-admin":
            return "cluster_admin_binding"
        return "binding_change"
    if resource == "clusterroles" and verb == "bind" and name == "cluster-admin":
        return "cluster_admin_bind"
    if resource == "configmaps" and name == "audit-policy" and verb in CHANGES:
        return "audit_policy_configmap"
    return None


def extract(event):
    if event.get("stage") not in FINAL_STAGES:
        return None

    target = event.get("objectRef") or {}
    body = event.get("requestObject")
    if not isinstance(body, dict):
        body = {}
    status = event.get("responseStatus") or {}
    verb = event.get("verb")
    resource = target.get("resource")
    name = target.get("name") or (body.get("metadata") or {}).get("name")
    decision = None
    access_review = resource == "selfsubjectaccessreviews"
    if access_review:
        target = (body.get("spec") or {}).get("resourceAttributes") or {}
        verb = target.get("verb")
        resource = target.get("resource")
        name = target.get("name")
        decision = ((event.get("responseObject") or {}).get("status") or {}).get("allowed")

    category = classify(verb, resource, target.get("subresource"), name, body)
    if category is None:
        return None

    annotations = event.get("annotations") or {}
    query = parse_qs(urlsplit(event.get("requestURI") or "").query)
    record = {
        "auditID": event.get("auditID"),
        "time": event.get("stageTimestamp"),
        "stage": event.get("stage"),
        "category": category,
        "type": "access_review" if access_review else "request",
        "actor": (event.get("user") or {}).get("username"),
        "impersonatedUser": (event.get("impersonatedUser") or {}).get("username"),
        "verb": verb,
        "resource": resource,
        "subresource": target.get("subresource"),
        "namespace": target.get("namespace"),
        "name": name,
        "role": (body.get("roleRef") or {}).get("name"),
        "code": status.get("code"),
        "allowed": decision,
        "authorizationDecision": annotations.get("authorization.k8s.io/decision"),
        "podSecurityPolicy": annotations.get("pod-security.kubernetes.io/enforce-policy"),
        "dryRun": True if "All" in query.get("dryRun", []) else None,
    }
    return {key: value for key, value in record.items() if value is not None}


def main():
    parser = argparse.ArgumentParser(description="Выделяет события из Kubernetes audit.log в формате JSON.")
    parser.add_argument("log", help="Файл с одним JSON-событием на строку или - для stdin")
    args = parser.parse_args()

    events = {}
    log = nullcontext(sys.stdin) if args.log == "-" else Path(args.log).open(encoding="utf-8")
    with log as source:
        for number, line in enumerate(source, start=1):
            if not line.strip():
                continue
            try:
                event = json.loads(line)
            except json.JSONDecodeError as error:
                parser.exit(1, f"Строка {number}: {error.msg}\n")
            record = extract(event)
            if record is not None:
                audit_id = record.get("auditID") or number
                previous = events.get(audit_id)
                if previous is None or previous["stage"] == "ResponseStarted":
                    events[audit_id] = record

    json.dump(list(events.values()), sys.stdout, indent=2, ensure_ascii=False)
    print()


if __name__ == "__main__":
    main()
