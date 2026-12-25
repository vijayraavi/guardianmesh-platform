"""Sustainability service skeleton (AB#924).

Grounded neighborhood air-quality, heat and green-action guidance served from a
curated in-repo dataset. No database, cache or model calls yet: those arrive in
later stories (PostgreSQL, Azure Managed Redis, Microsoft Foundry).
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Any

from fastapi import FastAPI, HTTPException, Query

DATA_FILE = Path(__file__).parent / "data" / "guidance.json"
SERVICE_NAME = "sustainability"
SERVICE_VERSION = "0.1.0"


@lru_cache(maxsize=1)
def load_dataset() -> dict[str, Any]:
    """Load and minimally validate the curated dataset once per process."""
    with DATA_FILE.open(encoding="utf-8") as fh:
        data = json.load(fh)
    if not isinstance(data.get("neighborhoods"), list) or not data["neighborhoods"]:
        raise ValueError("guidance dataset has no neighborhoods")
    return data


def _summary(n: dict[str, Any]) -> dict[str, Any]:
    return {"id": n["id"], "name": n["name"]}


app = FastAPI(
    title="GuardianMesh Sustainability Service",
    version=SERVICE_VERSION,
    description="Grounded neighborhood sustainability guidance from a curated dataset.",
)


@app.get("/healthz", tags=["health"])
def healthz() -> dict[str, str]:
    """Liveness probe: the process is running."""
    return {"status": "ok", "service": SERVICE_NAME}


@app.get("/readyz", tags=["health"])
def readyz() -> dict[str, Any]:
    """Readiness probe: the curated dataset loads and is not empty."""
    try:
        data = load_dataset()
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        raise HTTPException(status_code=503, detail="dataset unavailable") from exc
    return {
        "status": "ready",
        "service": SERVICE_NAME,
        "dataset": data["dataset"],
        "neighborhoods": len(data["neighborhoods"]),
    }


@app.get("/api/v1/neighborhoods", tags=["guidance"])
def list_neighborhoods() -> dict[str, Any]:
    data = load_dataset()
    return {"neighborhoods": [_summary(n) for n in data["neighborhoods"]]}


@app.get("/api/v1/guidance/{neighborhood_id}", tags=["guidance"])
def guidance(
    neighborhood_id: str,
    topic: str | None = Query(default=None, pattern="^(air|heat|actions)$"),
) -> dict[str, Any]:
    """Return grounded guidance for one neighborhood, optionally one topic."""
    data = load_dataset()
    match = next(
        (n for n in data["neighborhoods"] if n["id"] == neighborhood_id.lower()), None
    )
    if match is None:
        raise HTTPException(status_code=404, detail="unknown neighborhood")

    body: dict[str, Any] = {
        "neighborhood": _summary(match),
        "source": {
            "dataset": data["dataset"],
            "version": data["version"],
            "note": data["note"],
        },
    }
    if topic in (None, "air"):
        body["airQuality"] = {
            "index": match["airQualityIndex"],
            "band": match["airQualityBand"],
        }
    if topic in (None, "heat"):
        body["heatRisk"] = match["heatRisk"]
    if topic in (None, "actions"):
        body["greenActions"] = match["greenActions"]
    return body
