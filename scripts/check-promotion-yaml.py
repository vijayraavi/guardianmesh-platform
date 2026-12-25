#!/usr/bin/env python3
"""Offline validation of azure-pipelines-promote.yml (AB#919).

Checks the promotion skeleton without contacting Azure DevOps:
  1. The file parses as YAML and is a mapping.
  2. It is manual only: trigger: none and pr: none.
  3. Stages Promote_UAT and Promote_Prod exist, in that order.
  4. Promote_Prod depends on Promote_UAT and runs only when it succeeded.
  5. Each promotion stage uses a deployment job bound to the matching environment (uat, prod).
  6. Azure tasks use the service connection variable, never a literal connection name.
  7. No secret-like values (client secrets, passwords, PATs, keys) appear in the file.

Read-only. Exit 0 = passed, 1 = one or more problems, 2 = file missing or not valid YAML.
Usage: python3 scripts/check-promotion-yaml.py [path]
"""
import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover
    print("PyYAML is required: python3 -m pip install pyyaml", file=sys.stderr)
    sys.exit(2)

SECRET_PATTERNS = [
    (re.compile(r"client[_-]?secret", re.I), "client secret"),
    (re.compile(r"\bpassword\b", re.I), "password"),
    (re.compile(r"personal[_-]?access[_-]?token|\bPAT\b"), "personal access token"),
    (re.compile(r"AccountKey=|SharedAccessKey=", re.I), "storage account key"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"), "private key"),
]


def stages_by_name(doc):
    result = {}
    order = []
    for s in doc.get("stages") or []:
        if isinstance(s, dict) and "stage" in s:
            result[s["stage"]] = s
            order.append(s["stage"])
    return result, order


def deployment_jobs(stage):
    return [j for j in (stage.get("jobs") or []) if isinstance(j, dict) and "deployment" in j]


def as_list(value):
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


def main(argv):
    path = Path(argv[1] if len(argv) > 1 else "azure-pipelines-promote.yml")
    if not path.is_file():
        print(f"File not found: {path}", file=sys.stderr)
        return 2
    text = path.read_text(encoding="utf-8")
    try:
        doc = yaml.safe_load(text)
    except yaml.YAMLError as exc:
        print(f"FAIL {path}: not valid YAML: {exc}")
        return 2
    if not isinstance(doc, dict):
        print(f"FAIL {path}: top level is not a mapping")
        return 2

    problems = []

    for key in ("trigger", "pr"):
        if doc.get(key) != "none" and doc.get(key) is not None or key not in doc:
            problems.append(f"'{key}: none' is required so the promotion runs only when started manually")
        elif str(doc.get(key)).lower() != "none":
            problems.append(f"'{key}' must be 'none' (got {doc.get(key)!r})")

    stages, order = stages_by_name(doc)
    for name in ("Promote_UAT", "Promote_Prod"):
        if name not in stages:
            problems.append(f"stage {name} is missing")
    if "Promote_UAT" in order and "Promote_Prod" in order and order.index("Promote_Prod") < order.index("Promote_UAT"):
        problems.append("Promote_Prod is listed before Promote_UAT")

    prod = stages.get("Promote_Prod")
    if prod is not None:
        if "Promote_UAT" not in as_list(prod.get("dependsOn")):
            problems.append("Promote_Prod must depend on Promote_UAT")
        cond = str(prod.get("condition", "")).replace(" ", "")
        if cond != "succeeded()":
            problems.append("Promote_Prod must use condition: succeeded()")

    for name, env in (("Promote_UAT", "uat"), ("Promote_Prod", "prod")):
        stage = stages.get(name)
        if stage is None:
            continue
        jobs = deployment_jobs(stage)
        if not jobs:
            problems.append(f"{name} has no deployment job")
        for job in jobs:
            if job.get("environment") != env:
                problems.append(f"{name} deployment job must use environment: {env} (got {job.get('environment')!r})")

    variables = doc.get("variables") or {}
    conn = variables.get("azureServiceConnection") if isinstance(variables, dict) else None
    if conn != "$(AZURE_SERVICE_CONNECTION)":
        problems.append("variables.azureServiceConnection must be $(AZURE_SERVICE_CONNECTION), set in Azure DevOps")

    def walk(node):
        if isinstance(node, dict):
            if "azureSubscription" in node and node["azureSubscription"] != "$(azureServiceConnection)":
                problems.append("azureSubscription must reference $(azureServiceConnection)")
            for v in node.values():
                walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)

    walk(doc)

    for lineno, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        for pattern, label in SECRET_PATTERNS:
            if pattern.search(line):
                problems.append(f"line {lineno}: possible {label} in the pipeline file")

    for p in problems:
        print(f"FAIL {path}: {p}")
    print(f"Checked {path}: {len(problems)} problem(s).")
    if problems:
        return 1
    print("Promotion YAML check passed: manual only, uat before prod, deployment jobs on uat/prod, no secrets.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
