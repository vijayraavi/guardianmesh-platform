#!/usr/bin/env bash
# Offline validation of the GuardianMesh Kustomize manifests (AB#932).
# Renders infra/k8s/base, the dev/stg overlays and the canary and blue-green
# rollout overlays, then checks GuardianMesh rollout guardrails:
#   - readiness (/readyz) and liveness (/healthz) probes on every container
#   - non-root: runAsNonRoot, fixed non-root uid, no privilege escalation,
#     read-only root filesystem, all capabilities dropped, RuntimeDefault seccomp
#   - CPU and memory requests and limits
#   - immutable image tags (never "latest", never untagged)
#   - RollingUpdate with maxUnavailable 0
#   - stable Services never select canary pods; blue-green Services select one color
#   - canary Ingress weight is between 1 and 50
# Optional: kubeconform schema validation when kubeconform is installed.
# Read-only and offline: never contacts a cluster or Azure.
# Usage: bash scripts/validate-k8s.sh [k8s-dir]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
k8s="${1:-$root/infra/k8s}"

if command -v kubectl >/dev/null 2>&1; then
  render() { kubectl kustomize "$1"; }
elif command -v kustomize >/dev/null 2>&1; then
  render() { kustomize build "$1"; }
else
  echo "Neither kubectl nor kustomize is installed." >&2
  exit 2
fi

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

targets=(base overlays/dev overlays/stg overlays/canary overlays/blue-green)
for t in "${targets[@]}"; do
  if [[ ! -f "$k8s/$t/kustomization.yaml" ]]; then
    echo "FAIL missing $k8s/$t/kustomization.yaml"
    exit 1
  fi
  render "$k8s/$t" > "$out/$(tr / - <<< "$t").yaml"
  echo "rendered $t"
done

if command -v kubeconform >/dev/null 2>&1; then
  kubeconform -strict -summary "$out"/*.yaml
else
  echo "kubeconform not installed; skipping Kubernetes schema validation."
fi

python3 - "$out" <<'PY'
import sys
from pathlib import Path
import yaml

out = Path(sys.argv[1])
problems = []
checked = 0


def bad(target, msg):
    problems.append(f"FAIL {target}: {msg}")


for f in sorted(out.glob("*.yaml")):
    docs = [d for d in yaml.safe_load_all(f.read_text()) if d]
    label = f.stem
    deployments = {}
    services = {}
    for d in docs:
        kind = d.get("kind")
        name = d["metadata"]["name"]
        if kind == "Deployment":
            deployments[name] = d
            checked += 1
            spec = d["spec"]
            pod = spec["template"]["spec"]
            psc = pod.get("securityContext", {})
            if spec.get("strategy", {}).get("rollingUpdate", {}).get("maxUnavailable") != 0:
                bad(f"{label}/{name}", "RollingUpdate maxUnavailable must be 0")
            if psc.get("runAsNonRoot") is not True:
                bad(f"{label}/{name}", "pod must set runAsNonRoot: true")
            if not psc.get("runAsUser") or psc.get("runAsUser") == 0:
                bad(f"{label}/{name}", "pod must set a fixed non-root runAsUser")
            if psc.get("seccompProfile", {}).get("type") != "RuntimeDefault":
                bad(f"{label}/{name}", "pod must use the RuntimeDefault seccomp profile")
            if pod.get("automountServiceAccountToken") is not False:
                bad(f"{label}/{name}", "automountServiceAccountToken must be false")
            for c in pod["containers"]:
                csc = c.get("securityContext", {})
                if c.get("readinessProbe", {}).get("httpGet", {}).get("path") != "/readyz":
                    bad(f"{label}/{name}", f"container {c['name']} needs a /readyz readiness probe")
                if c.get("livenessProbe", {}).get("httpGet", {}).get("path") != "/healthz":
                    bad(f"{label}/{name}", f"container {c['name']} needs a /healthz liveness probe")
                if csc.get("allowPrivilegeEscalation") is not False:
                    bad(f"{label}/{name}", f"container {c['name']} must set allowPrivilegeEscalation: false")
                if csc.get("readOnlyRootFilesystem") is not True:
                    bad(f"{label}/{name}", f"container {c['name']} must set readOnlyRootFilesystem: true")
                if "ALL" not in csc.get("capabilities", {}).get("drop", []):
                    bad(f"{label}/{name}", f"container {c['name']} must drop ALL capabilities")
                res = c.get("resources", {})
                for side in ("requests", "limits"):
                    for r in ("cpu", "memory"):
                        if r not in res.get(side, {}):
                            bad(f"{label}/{name}", f"container {c['name']} missing {side}.{r}")
                image = c["image"]
                last = image.rsplit("/", 1)[-1]
                tag = last.rsplit(":", 1)[1] if ":" in last else ""
                if not tag or tag == "latest":
                    bad(f"{label}/{name}", f"image must use an immutable tag, not '{image}'")
        elif kind == "Service":
            services[name] = d
        elif kind == "Ingress":
            ann = d["metadata"].get("annotations") or {}
            if ann.get("nginx.ingress.kubernetes.io/canary") == "true":
                w = int(ann.get("nginx.ingress.kubernetes.io/canary-weight", "0"))
                if not 1 <= w <= 50:
                    bad(f"{label}/{name}", f"canary weight must be 1-50, got {w}")
                backend = d["spec"]["rules"][0]["http"]["paths"][0]["backend"]["service"]["name"]
                if not backend.endswith("-canary"):
                    bad(f"{label}/{name}", "canary Ingress must route to a -canary Service")

    for sname, s in services.items():
        sel = s["spec"].get("selector", {})
        if sname.endswith("-canary"):
            if sel.get("guardianmesh.io/track") != "canary":
                bad(f"{label}/{sname}", "canary Service must select track canary")
        elif sname.endswith("-preview"):
            if sel.get("guardianmesh.io/color") != "green":
                bad(f"{label}/{sname}", "preview Service must select color green")
        elif label in ("base", "dev", "stg", "canary"):
            if sel.get("guardianmesh.io/track") != "stable":
                bad(f"{label}/{sname}", "stable Service must select track stable so canary pods get no stable traffic")
        elif label == "blue-green":
            if sel.get("guardianmesh.io/color") != "blue":
                bad(f"{label}/{sname}", "live Service must select color blue before the switch")

    if label == "canary":
        for svc in ("sustainability", "saferoute"):
            if f"{svc}-canary" not in deployments:
                bad(label, f"missing {svc}-canary Deployment")
    if label == "blue-green":
        for svc in ("sustainability", "saferoute"):
            if f"{svc}-green" not in deployments or f"{svc}-preview" not in services:
                bad(label, f"missing {svc} green Deployment or preview Service")

for p in problems:
    print(p)
print(f"Checked {checked} rendered Deployment(s) in {len(list(out.glob('*.yaml')))} target(s), {len(problems)} problem(s).")
sys.exit(1 if problems else 0)
PY
