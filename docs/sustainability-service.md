# Sustainability Service Skeleton (AB#924)

`services/sustainability/` is the first skeleton of the **Sustainability** service: a small Python / FastAPI API that returns grounded neighborhood air-quality, heat-risk and green-action guidance from a curated in-repo dataset. There is no database, cache or model call yet. PostgreSQL, Azure Managed Redis and Microsoft Foundry grounding come in later stories.

> **Nothing is deployed.** The service is validated with offline unit tests and a local container build only. No image is pushed and no Azure resource is created.

## Layout

```
services/sustainability/
├── app/
│   ├── main.py               # FastAPI app: health, readiness, guidance
│   └── data/guidance.json    # curated sample dataset (illustrative values)
├── tests/test_main.py        # offline unit tests (FastAPI TestClient)
├── requirements.txt          # runtime dependencies, pinned
├── requirements-dev.txt      # + pytest and httpx for tests
├── Dockerfile                # multi-stage, non-root (uid 10001)
└── .dockerignore
```

## Endpoints

| Method and path | Purpose |
| --- | --- |
| `GET /healthz` | Liveness probe. Returns `{"status":"ok","service":"sustainability"}`. |
| `GET /readyz` | Readiness probe. Loads the dataset; returns `503` if it is missing or empty. |
| `GET /api/v1/neighborhoods` | Lists neighborhood ids and names. |
| `GET /api/v1/guidance/{neighborhood_id}` | Grounded guidance for one neighborhood. Optional `?topic=air\|heat\|actions`. Unknown id returns `404`. |

Every guidance response includes a `source` block naming the dataset and version, so later evaluations can check that answers stay grounded.

## Run the tests and the service locally

### ClickOps
1. Open the repository in VS Code (or Grok Build) and open `services/sustainability/`.
2. Select the Python interpreter from `services/sustainability/.venv`.
3. Open the **Testing** view and run `tests/test_main.py`.

### Bash
```bash
cd services/sustainability
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/python -m pytest -q

# Run locally
.venv/bin/uvicorn app.main:app --port 8000
curl -s localhost:8000/healthz
curl -s localhost:8000/api/v1/guidance/riverside
```

### PowerShell
```powershell
Set-Location services/sustainability
python -m venv .venv
./.venv/bin/pip install -r requirements-dev.txt   # Windows: .\.venv\Scripts\pip.exe
./.venv/bin/python -m pytest -q

Invoke-RestMethod http://localhost:8000/readyz
Invoke-RestMethod 'http://localhost:8000/api/v1/guidance/green-park?topic=heat'
```

## Container image (build only)

### Bash
```bash
cd services/sustainability
docker build -t guardianmesh/sustainability:dev .
docker run --rm -d --name sustainability -p 8000:8000 guardianmesh/sustainability:dev
curl -s localhost:8000/readyz
docker exec sustainability id -u     # expect 10001 (non-root)
docker rm -f sustainability
```

### PowerShell
```powershell
Set-Location services/sustainability
docker build -t guardianmesh/sustainability:dev .
docker run --rm -d --name sustainability -p 8000:8000 guardianmesh/sustainability:dev
Invoke-RestMethod http://localhost:8000/healthz
docker exec sustainability id -u
docker rm -f sustainability
```

## Important notes to remember

- The dataset holds illustrative sample values for development and tests. It is not live sensor data, and responses say so in `source.note`.
- The container runs as uid `10001`, not root, so it is ready for the AKS restricted pod security settings planned for Chapter 8.
- No secrets, connection strings or Azure calls are in the service. Database and cache access will use Microsoft Entra authentication and workload identity.
- A pull request workflow that runs these tests and builds the image is tracked separately (AB#928).

## Ideas and suggestions

- Add PostgreSQL (`sustainability` schema) behind a repository interface once the data tier Bicep (AB#927) is approved.
- Add Azure Managed Redis caching with Microsoft Entra authentication instead of access keys.
- Add OpenTelemetry tracing so SafeRoute calls to Sustainability appear in one end-to-end trace.
