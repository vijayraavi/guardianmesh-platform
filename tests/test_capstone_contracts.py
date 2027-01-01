"""Capstone end-to-end offline contract and smoke verification (AB#949).

Starts the Sustainability, SafeRoute and Microsoft Foundry orchestrator
services as local processes on 127.0.0.1, checks their health endpoints and
JSON/OpenAPI contracts over HTTP, checks the non-root container invariants in
every service Dockerfile and the Kustomize base, and checks the Citizen Portal
static-export contract from source files.

Offline only: no Docker, no Azure, no network beyond loopback. Standard
library plus pytest. Run from the repository root:

    python -m pytest -q tests/test_capstone_contracts.py
"""

from __future__ import annotations

import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Iterator

import pytest

ROOT = Path(__file__).resolve().parents[1]
STARTUP_TIMEOUT_S = 40


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def request(url: str, body: dict[str, Any] | None = None) -> tuple[int, Any]:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method="POST" if data else "GET")
    if data:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            raw = resp.read()
            return resp.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as exc:
        raw = exc.read()
        try:
            return exc.code, json.loads(raw) if raw else None
        except json.JSONDecodeError:
            return exc.code, raw.decode(errors="replace")


def wait_ready(base: str, proc: subprocess.Popen[bytes], log: Path) -> None:
    deadline = time.monotonic() + STARTUP_TIMEOUT_S
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            pytest.fail(f"{base} exited early:\n{log.read_text(errors='replace')}")
        try:
            status, _ = request(base + "/readyz")
            if status == 200:
                return
        except (urllib.error.URLError, ConnectionError, socket.timeout):
            pass
        time.sleep(0.3)
    pytest.fail(f"{base} did not become ready in {STARTUP_TIMEOUT_S}s:\n{log.read_text(errors='replace')}")


def python_for(service: Path) -> str:
    """Prefer a service .venv, then the interpreter running pytest."""
    venv = service / ".venv" / "bin" / "python"
    return str(venv) if venv.exists() else sys.executable


class Service:
    def __init__(self, name: str, proc: subprocess.Popen[bytes], base: str, log: Path):
        self.name, self.proc, self.base, self.log = name, proc, base, log


def start_python(name: str, tmp: Path) -> Service:
    svc = ROOT / "services" / name
    port = free_port()
    log = tmp / f"{name}.log"
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    env.pop("FOUNDRY_PROJECT_ENDPOINT", None)  # keep the orchestrator offline
    fh = log.open("wb")
    proc = subprocess.Popen(
        [python_for(svc), "-m", "uvicorn", "app.main:app", "--host", "127.0.0.1", "--port", str(port)],
        cwd=svc, stdout=fh, stderr=subprocess.STDOUT, env=env,
    )
    base = f"http://127.0.0.1:{port}"
    wait_ready(base, proc, log)
    return Service(name, proc, base, log)


def start_go(tmp: Path) -> Service:
    if shutil.which("go") is None:
        pytest.skip("go toolchain not installed")
    binary = tmp / "saferoute"
    env = dict(os.environ, CGO_ENABLED="0", GOFLAGS="-mod=mod")
    build = subprocess.run(["go", "build", "-o", str(binary), "./cmd/saferoute"],
                           cwd=ROOT / "services" / "saferoute", capture_output=True, env=env)
    assert build.returncode == 0, build.stderr.decode(errors="replace")
    port = free_port()
    log = tmp / "saferoute.log"
    fh = log.open("wb")
    proc = subprocess.Popen([str(binary)], stdout=fh, stderr=subprocess.STDOUT,
                            env=dict(os.environ, PORT=str(port)))
    base = f"http://127.0.0.1:{port}"
    wait_ready(base, proc, log)
    return Service("saferoute", proc, base, log)


@pytest.fixture(scope="session")
def services() -> Iterator[dict[str, Service]]:
    tmp = Path(tempfile.mkdtemp(prefix="capstone-"))
    started: dict[str, Service] = {}
    try:
        started["sustainability"] = start_python("sustainability", tmp)
        started["foundry-orchestrator"] = start_python("foundry-orchestrator", tmp)
        started["saferoute"] = start_go(tmp)
        yield started
    finally:
        for svc in started.values():
            svc.proc.terminate()
            try:
                svc.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                svc.proc.kill()
        shutil.rmtree(tmp, ignore_errors=True)


# ---------------------------------------------------------------- health

@pytest.mark.parametrize("name", ["sustainability", "saferoute", "foundry-orchestrator"])
def test_health_endpoints(services: dict[str, Service], name: str) -> None:
    svc = services[name]
    status, body = request(svc.base + "/healthz")
    assert status == 200
    assert body == {"status": "ok", "service": name}
    status, body = request(svc.base + "/readyz")
    assert status == 200
    assert body["status"] == "ready"
    assert body["service"] == name


def test_foundry_orchestrator_runs_offline(services: dict[str, Service]) -> None:
    _, body = request(services["foundry-orchestrator"].base + "/readyz")
    assert body["mode"] == "offline"


# ---------------------------------------------------------------- OpenAPI

@pytest.mark.parametrize(
    "name,paths",
    [
        ("sustainability", {"/healthz", "/readyz", "/api/v1/neighborhoods", "/api/v1/guidance/{neighborhood_id}"}),
        ("foundry-orchestrator", {"/healthz", "/readyz", "/api/v1/ask"}),
    ],
)
def test_openapi_document(services: dict[str, Service], name: str, paths: set[str]) -> None:
    status, doc = request(services[name].base + "/openapi.json")
    assert status == 200
    assert doc["openapi"].startswith("3.")
    assert doc["info"]["title"].startswith("GuardianMesh")
    assert paths <= set(doc["paths"]), f"missing paths: {paths - set(doc['paths'])}"


def test_openapi_ask_request_schema(services: dict[str, Service]) -> None:
    _, doc = request(services["foundry-orchestrator"].base + "/openapi.json")
    schema = doc["components"]["schemas"]["AskRequest"]
    assert schema["required"] == ["question"]
    assert schema["properties"]["question"]["maxLength"] == 500
    assert "post" in doc["paths"]["/api/v1/ask"]


# ---------------------------------------------------------------- JSON contracts

def test_sustainability_neighborhoods_contract(services: dict[str, Service]) -> None:
    status, body = request(services["sustainability"].base + "/api/v1/neighborhoods")
    assert status == 200
    assert isinstance(body["neighborhoods"], list) and body["neighborhoods"]
    for n in body["neighborhoods"]:
        assert set(n) == {"id", "name"}
        assert isinstance(n["id"], str) and isinstance(n["name"], str)


def test_sustainability_guidance_contract(services: dict[str, Service]) -> None:
    base = services["sustainability"].base
    _, listing = request(base + "/api/v1/neighborhoods")
    nid = listing["neighborhoods"][0]["id"]
    status, body = request(f"{base}/api/v1/guidance/{nid}")
    assert status == 200
    assert {"neighborhood", "source", "airQuality", "heatRisk", "greenActions"} <= set(body)
    assert body["neighborhood"]["id"] == nid
    assert isinstance(body["airQuality"]["index"], int)
    assert isinstance(body["greenActions"], list)
    assert {"dataset", "version", "note"} <= set(body["source"])

    status, body = request(f"{base}/api/v1/guidance/{nid}?topic=air")
    assert status == 200 and "airQuality" in body and "heatRisk" not in body

    status, _ = request(f"{base}/api/v1/guidance/does-not-exist")
    assert status == 404
    status, _ = request(f"{base}/api/v1/guidance/{nid}?topic=invalid")
    assert status == 422


def test_saferoute_routes_contract(services: dict[str, Service]) -> None:
    base = services["saferoute"].base
    status, body = request(base + "/api/v1/routes?from=riverside&to=green-park")
    assert status == 200
    route = body["route"]
    assert set(route) == {"from", "to", "mode", "distanceKm", "durationMinutes", "airQualityNote", "via"}
    assert route["from"] == "riverside" and route["to"] == "green-park"
    assert isinstance(route["distanceKm"], (int, float)) and route["distanceKm"] > 0
    assert isinstance(route["durationMinutes"], int)
    assert isinstance(route["via"], list)
    assert "dataset" in body["source"]

    status, _ = request(base + "/api/v1/routes?from=riverside")
    assert status == 400
    status, _ = request(base + "/api/v1/routes?from=nowhere&to=elsewhere")
    assert status == 404


def test_foundry_ask_contract(services: dict[str, Service]) -> None:
    base = services["foundry-orchestrator"].base
    status, body = request(base + "/api/v1/ask", {"question": "What is the air quality in Riverside?"})
    assert status == 200
    assert {"agent", "answer", "grounded", "citations", "facts", "mode", "source"} <= set(body)
    assert body["agent"] in {"sustainability", "saferoute"}
    assert isinstance(body["answer"], str) and body["answer"]
    assert isinstance(body["grounded"], bool)
    assert isinstance(body["citations"], list)
    assert body["mode"] == "offline"

    status, body = request(base + "/api/v1/ask", {"question": "What is the safer route from Riverside to Hillcrest?"})
    assert status == 200 and body["agent"] == "saferoute"

    status, _ = request(base + "/api/v1/ask", {"question": ""})
    assert status == 422


# ---------------------------------------------------------------- non-root invariants

DOCKERFILES = [
    "services/sustainability/Dockerfile",
    "services/saferoute/Dockerfile",
    "services/foundry-orchestrator/Dockerfile",
    "services/mcp-resource-finder/Dockerfile",
]


def final_user(text: str) -> str | None:
    users = re.findall(r"^\s*USER\s+(\S+)", text, flags=re.IGNORECASE | re.MULTILINE)
    return users[-1] if users else None


@pytest.mark.parametrize("rel", DOCKERFILES)
def test_dockerfile_final_user_is_non_root(rel: str) -> None:
    user = final_user((ROOT / rel).read_text(encoding="utf-8"))
    assert user is not None, f"{rel} has no USER instruction"
    name = user.split(":")[0]
    assert name not in {"root", "0"}, f"{rel} ends with USER {user}"
    assert user in {"10001:10001", "10001", "nonroot:nonroot", "nonroot", "65532:65532", "65532"}


def test_every_dockerfile_in_repo_is_covered() -> None:
    found = sorted(str(p.relative_to(ROOT)) for p in ROOT.glob("**/Dockerfile") if "node_modules" not in p.parts)
    assert set(found) <= set(DOCKERFILES), f"new Dockerfile(s) not covered: {set(found) - set(DOCKERFILES)}"


@pytest.mark.parametrize("rel", ["infra/k8s/base/sustainability-deployment.yaml", "infra/k8s/base/saferoute-deployment.yaml"])
def test_kustomize_base_runs_as_non_root(rel: str) -> None:
    text = (ROOT / rel).read_text(encoding="utf-8")
    assert re.search(r"runAsNonRoot:\s*true", text), f"{rel} must set runAsNonRoot: true"
    m = re.search(r"runAsUser:\s*(\d+)", text)
    assert m and m.group(1) != "0", f"{rel} must set a non-zero runAsUser"


# ---------------------------------------------------------------- citizen portal

def test_portal_static_export_contract() -> None:
    portal = ROOT / "apps" / "portal"
    cfg = (portal / "next.config.ts").read_text(encoding="utf-8")
    assert re.search(r"output:\s*[\"']export[\"']", cfg), "portal must build a static export"
    pkg = json.loads((portal / "package.json").read_text(encoding="utf-8"))
    assert pkg["private"] is True
    assert "verify:export" in pkg["scripts"]
    assert "Citizen Portal" in (portal / "app" / "page.tsx").read_text(encoding="utf-8")


def test_portal_security_headers_contract() -> None:
    cfg = json.loads((ROOT / "apps" / "portal" / "public" / "staticwebapp.config.json").read_text(encoding="utf-8"))
    headers = cfg["globalHeaders"]
    for h in ["Content-Security-Policy", "X-Content-Type-Options", "X-Frame-Options",
              "Referrer-Policy", "Strict-Transport-Security"]:
        assert headers.get(h), f"portal header {h} missing"
    assert "frame-ancestors 'none'" in headers["Content-Security-Policy"]


def test_portal_lists_service_health_paths() -> None:
    text = (ROOT / "apps" / "portal" / "lib" / "status.ts").read_text(encoding="utf-8")
    for name in ["Sustainability", "SafeRoute"]:
        assert f'name: "{name}"' in text
    assert text.count('healthPath: "/healthz"') >= 2
