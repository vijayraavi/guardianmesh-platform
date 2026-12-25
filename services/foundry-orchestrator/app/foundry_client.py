"""Optional Microsoft Foundry client factory (not used by offline tests).

Uses the Microsoft Foundry SDK for Python (`azure-ai-projects` 2.x) with
`DefaultAzureCredential`, so authentication is passwordless through Microsoft
Entra ID: `az login` locally, or a managed identity / workload identity in
Azure. No API keys are read or stored.

The SDK packages are optional. Install them only when connecting to a real
Foundry project, which needs owner approval because model calls are billable.
"""

from __future__ import annotations

import os
from typing import Any

ENDPOINT_ENV = "FOUNDRY_PROJECT_ENDPOINT"
MODEL_ENV = "FOUNDRY_MODEL_DEPLOYMENT"


def foundry_configured() -> bool:
    return bool(os.environ.get(ENDPOINT_ENV))


def build_project_client() -> Any:
    """Create an AIProjectClient for the configured Microsoft Foundry project."""
    endpoint = os.environ.get(ENDPOINT_ENV)
    if not endpoint:
        raise RuntimeError(f"{ENDPOINT_ENV} is not set; the orchestrator runs in offline mode")
    try:
        from azure.ai.projects import AIProjectClient
        from azure.identity import DefaultAzureCredential
    except ImportError as exc:  # pragma: no cover - optional dependency
        raise RuntimeError(
            "Install the optional Foundry SDK: pip install -r requirements-foundry.txt"
        ) from exc
    return AIProjectClient(endpoint=endpoint, credential=DefaultAzureCredential())
