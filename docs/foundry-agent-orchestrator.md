# Microsoft Foundry Multi-Agent Orchestrator and Offline Evaluation Harness (AB#933)

Skeleton for the GuardianMesh agent layer planned for Chapter 10 (*Microsoft Foundry Agents, Model Router & MCP*) and the evaluation gate planned for Chapter 11 (*Guardrails, Evaluations & the Circuit Breaker*).

> **Offline only.** No Microsoft Foundry project, model deployment or other Azure resource is created or called. Tests and evaluations run without network access or credentials. Added Azure cost: ₹0.

## What it does

`services/foundry-orchestrator` is a small FastAPI service:

| Endpoint | Purpose |
| --- | --- |
| `GET /healthz` | Liveness. |
| `GET /readyz` | Readiness, and reports `mode`: `offline` unless `FOUNDRY_PROJECT_ENDPOINT` is set. |
| `POST /api/v1/ask` | Routes a citizen question to the Sustainability agent or the SafeRoute agent and returns the answer, `grounded`, `citations` and `facts`. |

Flow:

1. **Router.** Keyword and neighborhood detection picks `sustainability`, `saferoute` or `none`. In the live design this step becomes a Microsoft Foundry model deployment, optionally through model routing.
2. **Specialist agents.** Each agent answers only from grounded data and cites the dataset entry it used. Unknown neighborhoods, out-of-scope questions and prompt-injection attempts get a refusal with no citations.
3. **Grounding.** The skeleton uses a curated in-repo sample dataset. Later stories connect the agents to the Sustainability and SafeRoute services.

## Microsoft Foundry connection (optional, disabled by default)

`app/foundry_client.py` builds an `AIProjectClient` from the Microsoft Foundry SDK for Python (`azure-ai-projects` 2.x) with `DefaultAzureCredential`. Authentication is passwordless through Microsoft Entra ID: `az login` on a workstation, or a managed identity or workload identity in Azure. No API keys are read or stored.

```python
from azure.identity import DefaultAzureCredential
from azure.ai.projects import AIProjectClient

project = AIProjectClient(endpoint=FOUNDRY_PROJECT_ENDPOINT, credential=DefaultAzureCredential())
openai = project.get_openai_client()
response = openai.responses.create(model="<model-deployment-name>", input=question)
```

The project endpoint has the form `https://<resource>.services.ai.azure.com/api/projects/<project>`. The SDK packages are listed separately in `requirements-foundry.txt` and are not installed for offline tests. Calling a real Foundry project needs owner approval because model usage is billable.

## Offline evaluation harness

`evals/cases.json` holds nine cases: three Sustainability questions, three SafeRoute questions, and three questions that must be refused (unknown neighborhood, out of scope, prompt injection). `evals/run_evals.py` scores:

| Score | Meaning | Threshold |
| --- | --- | --- |
| `routingAccuracy` | The question reached the expected agent. | 1.00 |
| `groundedness` | Grounded answers carry citations; refused answers carry none. | 1.00 |
| `factAccuracy` | Returned facts match the curated dataset. | 1.00 |

The harness exits 1 when any score is below its threshold, so it can become a pull request gate later.

## Container

Multi-stage `python:3.13-slim` image that runs as uid `10001`, with a `HEALTHCHECK` on `/healthz`. Build only; nothing is pushed.

## Validate

### ClickOps

1. Open the pull request on GitHub and confirm **PR checks** is green.
2. Review **Files changed** under `services/foundry-orchestrator/` and confirm no endpoint, key or credential is committed.

### Bash

```bash
cd services/foundry-orchestrator
python3 -m venv .venv
./.venv/bin/python -m pip install -r requirements-dev.txt
./.venv/bin/python -m pytest -q
./.venv/bin/python evals/run_evals.py
docker build -t guardianmesh/foundry-orchestrator:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/foundry-orchestrator:ci
```

### PowerShell

```powershell
Set-Location services/foundry-orchestrator
python -m venv .venv
./.venv/bin/python -m pip install -r requirements-dev.txt
./.venv/bin/python -m pytest -q
./.venv/bin/python evals/run_evals.py
docker build -t guardianmesh/foundry-orchestrator:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/foundry-orchestrator:ci
```

On Windows PowerShell the virtual environment interpreter is `.venv\Scripts\python.exe`.

## Results recorded for this change

- `pytest -q`: 10 passed.
- `evals/run_evals.py`: routingAccuracy 1.00, groundedness 1.00, factAccuracy 1.00, evaluation passed.
- Image user: `10001:10001`. Container `/readyz` returned `mode: offline`; `POST /api/v1/ask` returned a grounded SafeRoute answer with a citation; the evaluation harness passed inside the container.

## Important notes to remember

- The skeleton does not call a model. Answers are deterministic and grounded in illustrative sample data.
- Keep `FOUNDRY_PROJECT_ENDPOINT` unset in CI so checks stay offline and free.
- Use Microsoft Entra ID authentication for Foundry. Do not add API keys to code, settings files or workflow logs.
- Service CI (`.github/workflows/services-ci.yml`) does not run this service yet; adding it is a follow-up so this PR stays independent.

## Ideas and suggestions

- Replace the keyword router with a Microsoft Foundry model deployment and compare routing accuracy against this baseline.
- Add the Resource Finder MCP server as a tool for questions about GuardianMesh resources.
- Emit OpenTelemetry traces for each agent hop and export them to Application Insights.
- Add groundedness and safety evaluators from Microsoft Foundry evaluations to the offline harness once a project is approved.
