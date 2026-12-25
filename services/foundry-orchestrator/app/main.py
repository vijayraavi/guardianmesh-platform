"""Microsoft Foundry multi-agent orchestrator skeleton (AB#933).

Routes a citizen question to the grounded Sustainability or SafeRoute agent.
In this skeleton the agents answer from a curated offline dataset. Connecting
to a Microsoft Foundry project is optional and disabled unless
FOUNDRY_PROJECT_ENDPOINT is set.
"""

from __future__ import annotations

from typing import Any

from fastapi import FastAPI
from pydantic import BaseModel, Field

from app import knowledge
from app.agents import orchestrate
from app.foundry_client import foundry_configured

SERVICE_NAME = "foundry-orchestrator"
SERVICE_VERSION = "0.1.0"

app = FastAPI(
    title="GuardianMesh Microsoft Foundry Orchestrator",
    version=SERVICE_VERSION,
    description="Routes citizen questions to grounded Sustainability and SafeRoute agents.",
)


class AskRequest(BaseModel):
    question: str = Field(min_length=1, max_length=500)


@app.get("/healthz", tags=["health"])
def healthz() -> dict[str, str]:
    return {"status": "ok", "service": SERVICE_NAME}


@app.get("/readyz", tags=["health"])
def readyz() -> dict[str, Any]:
    return {
        "status": "ready",
        "service": SERVICE_NAME,
        "mode": "foundry" if foundry_configured() else "offline",
        "neighborhoods": len(knowledge.NEIGHBORHOODS),
    }


@app.post("/api/v1/ask", tags=["agents"])
def ask(req: AskRequest) -> dict[str, Any]:
    result = orchestrate(req.question)
    return {
        "agent": result.agent,
        "answer": result.answer,
        "grounded": result.grounded,
        "citations": result.citations,
        "facts": result.facts,
        "mode": "offline",
        "source": {"dataset": knowledge.DATASET_NAME, "note": knowledge.DATASET_NOTE},
    }
