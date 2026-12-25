"""Microsoft Foundry multi-agent orchestrator service (AB#960).

Runs a Supervisor -> Parallel Specialists (Sustainability + SafeRoute) ->
Synthesizer/Verifier graph over live Microsoft Foundry / Model Router when
FOUNDRY_PROJECT_ENDPOINT is configured, with automatic deterministic offline
fallback for zero-cost local development and CI evaluation.
"""

from __future__ import annotations

from typing import Any

from fastapi import FastAPI
from pydantic import BaseModel, Field

from app import knowledge
from app.agents import MultiAgentOrchestrator
from app.foundry_client import foundry_configured
from app.state import AskResponse

SERVICE_NAME = "foundry-orchestrator"
SERVICE_VERSION = "0.2.0"

app = FastAPI(
    title="GuardianMesh Microsoft Foundry Orchestrator",
    version=SERVICE_VERSION,
    description=(
        "Multi-agent Supervisor -> Parallel Specialists -> Synthesizer/Verifier "
        "orchestrator for GuardianMesh Sustainability and SafeRoute guidance."
    ),
)

orchestrator = MultiAgentOrchestrator()


class AskRequest(BaseModel):
    question: str = Field(min_length=1, max_length=500)
    neighborhood: str | None = Field(default=None, max_length=80)
    trace_id: str | None = Field(default=None, max_length=64)


@app.get("/healthz", tags=["health"])
def healthz() -> dict[str, str]:
    return {"status": "ok", "service": SERVICE_NAME}


@app.get("/readyz", tags=["health"])
def readyz() -> dict[str, Any]:
    return {
        "status": "ready",
        "service": SERVICE_NAME,
        "version": SERVICE_VERSION,
        "mode": "foundry" if foundry_configured() else "offline",
        "neighborhoods": len(knowledge.NEIGHBORHOODS),
        "agents": ["supervisor", "sustainability", "saferoute", "synthesizer_verifier"],
    }


@app.get("/api/v1/agents", tags=["agents"])
def list_agents() -> dict[str, Any]:
    """Return registered agents, topology, Model Router policy, and live/offline mode."""
    return orchestrator.describe_agents()


@app.post("/api/v1/ask", tags=["agents"], response_model=AskResponse)
async def ask(req: AskRequest) -> AskResponse:
    return await orchestrator.run(
        req.question,
        neighborhood=req.neighborhood,
        trace_id=req.trace_id,
    )
