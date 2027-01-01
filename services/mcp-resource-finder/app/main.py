"""ASGI entrypoint for GuardianMesh Resource Finder MCP server (AB#961)."""

from __future__ import annotations

import os

import uvicorn

from app.server import create_app

app = create_app()

if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    uvicorn.run("app.main:app", host="0.0.0.0", port=port)
