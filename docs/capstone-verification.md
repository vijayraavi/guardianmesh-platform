# Capstone End-to-End Offline Contract and Smoke Verification (AB#949)

This suite checks that the GuardianMesh pieces still fit together before a release: the Sustainability, SafeRoute and Microsoft Foundry orchestrator services answer their health endpoints and keep their JSON and OpenAPI contracts, every service container is declared non-root, and the Citizen Portal still builds as a static export with its security headers.

It runs completely offline. The services are started as local processes on `127.0.0.1`, so Docker is not required, nothing calls Azure, and the cost is ₹0.

## Files

| File | Purpose |
|---|---|
| `scripts/capstone-smoke.sh` | One command that runs every check below and prints a summary |
| `tests/test_capstone_contracts.py` | Pytest contract suite: starts the three services, checks health, OpenAPI and JSON contracts, non-root invariants and the portal contract |
| `docs/capstone-verification.md` | This document |

## What is checked

| Area | Checks |
|---|---|
| Health | `/healthz` returns `{"status": "ok"}` with the service name, and `/readyz` returns `ready`, for Sustainability, SafeRoute and the Microsoft Foundry orchestrator |
| Offline mode | The orchestrator reports `mode: offline` when `FOUNDRY_PROJECT_ENDPOINT` is not set |
| OpenAPI | Sustainability and the orchestrator serve an OpenAPI 3 document listing their documented paths; the `AskRequest` schema requires `question` with a maximum length of 500 |
| JSON contracts | Neighborhood list, guidance (full and single topic, 404 for unknown neighborhoods, 422 for an invalid topic), SafeRoute routes (200, 400 when a query parameter is missing, 404 for an unknown pair), orchestrator `/api/v1/ask` (response fields, routing to the SafeRoute agent, 422 for an empty question) |
| Non-root containers | The last `USER` in every service Dockerfile is non-root (`10001:10001` or `nonroot:nonroot`), every Dockerfile in the repository is covered, and the Kustomize base deployments set `runAsNonRoot: true` with a non-zero `runAsUser` |
| Citizen Portal | `next.config.ts` uses `output: "export"`, `package.json` is private and has `verify:export`, the page contains the portal heading, and `staticwebapp.config.json` sets the CSP, content type, frame, referrer and HSTS headers |
| Unit tests and evals | `capstone-smoke.sh` also runs the Sustainability and orchestrator pytest suites, the offline evaluation harness, and SafeRoute `go vet` and `go test` |

SafeRoute is written in Go and does not publish an OpenAPI document, so its contract is checked from the JSON responses.

## Validate

### ClickOps

1. Open a terminal in the repository (GitHub Codespaces, or a local clone opened in your editor).
2. Run the Bash or PowerShell commands below in the integrated terminal.
3. Read the `PASS` and `FAIL` lines and the final `Summary` line.

There is no GitHub Actions job for this suite yet, so it is run locally or added to CI in a later change.

### Bash

```bash
python3 -m venv .venv
.venv/bin/pip install -r services/sustainability/requirements-dev.txt

PYTHON=.venv/bin/python bash scripts/capstone-smoke.sh
PYTHON=.venv/bin/python python -m pytest -q tests/test_capstone_contracts.py
```

### PowerShell

```powershell
python -m venv .venv
.venv/bin/pip install -r services/sustainability/requirements-dev.txt   # Windows: .venv\Scripts\pip.exe

$env:PYTHON = ".venv/bin/python"
bash scripts/capstone-smoke.sh
& $env:PYTHON -m pytest -q tests/test_capstone_contracts.py
Remove-Item Env:PYTHON
```

On Windows, run the Bash script from Git Bash or WSL.

## Results recorded for this change

Local run on 25 December 2026:

| Check | Result |
|---|---|
| `tests/test_capstone_contracts.py` | 20 passed |
| Sustainability unit tests | 9 passed |
| Microsoft Foundry orchestrator unit tests | 10 passed |
| Offline evaluation harness | passed (routing accuracy, groundedness and fact accuracy 1.00) |
| SafeRoute `go vet` and `go test ./...` | clean |
| Non-root Dockerfile invariant | 3 of 3 Dockerfiles non-root |
| `scripts/capstone-smoke.sh` summary | 7 passed, 0 failed, 0 skipped |
| `shellcheck scripts/capstone-smoke.sh` | clean |

## Important notes to remember

- The suite needs Python with `pytest`, `fastapi`, `uvicorn` and `httpx`, plus the Go toolchain for SafeRoute. If Go is missing, the SafeRoute checks are skipped and the smoke script says so.
- The orchestrator is forced offline by unsetting `FOUNDRY_PROJECT_ENDPOINT` for the test process. Do not point this suite at a live Microsoft Foundry project.
- The suite checks Dockerfile and manifest declarations. It does not build images; image builds and non-root runtime checks stay in Service CI.
- The suite reads files owned by other stories only; it does not change them. If a service adds an endpoint, extend the contract checks in the same pull request.
- Ports are chosen at random on loopback, so the suite can run next to other local services.

## Ideas and suggestions

- Add a GitHub Actions job that installs the service dev requirements and runs `scripts/capstone-smoke.sh` on every pull request.
- Build and start the container images in an optional mode (`--containers`) to check the runtime user with `docker exec`.
- Generate an OpenAPI document for SafeRoute so all three services can be checked the same way.
- Add a contract check for the circuit-breaker degraded response once it is wired into the SafeRoute handlers.
