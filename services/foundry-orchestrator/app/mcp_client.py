"""Official MCP Streamable HTTP client for GuardianMesh Resource Finder (AB#961).

When MCP_SERVER_URL is configured (or an in-process MCPServer is injected for
testing), specialist agents invoke the read-only Resource Finder MCP server via
the official mcp==2.4.1 SDK and record every call in ToolCallRecord. When unset
or unreachable, callers transparently fall back to the existing HTTP/offline
tool path with fallback_used=True.
"""

from __future__ import annotations

import json
import logging
import os
import time
from typing import Any

from mcp.client import Client

from app.state import ToolCallRecord

logger = logging.getLogger(__name__)

MCP_SERVER_URL_ENV = "MCP_SERVER_URL"
MCP_TIMEOUT_ENV = "MCP_TIMEOUT_S"
DEFAULT_MCP_TIMEOUT_S = 3.0
MCP_SERVER_NAME = "guardianmesh-resource-finder"
MCP_TOOLS: tuple[str, ...] = (
    "get_neighborhood_guidance",
    "find_cooling_centers",
    "list_safer_routes",
)


def _configured_timeout(override: float | None = None) -> float:
    if override is not None:
        return override
    raw = os.environ.get(MCP_TIMEOUT_ENV)
    if not raw:
        return DEFAULT_MCP_TIMEOUT_S
    try:
        val = float(raw)
        return val if val > 0 else DEFAULT_MCP_TIMEOUT_S
    except ValueError:
        return DEFAULT_MCP_TIMEOUT_S


def _elapsed_ms(start: float) -> float:
    return round((time.perf_counter() - start) * 1000.0, 2)


def _parse_call_result(result: Any) -> dict[str, Any]:
    if getattr(result, "structured_content", None) is not None:
        return dict(result.structured_content)
    if getattr(result, "content", None):
        first = result.content[0]
        text = getattr(first, "text", None)
        if isinstance(text, str) and text.strip():
            return dict(json.loads(text))
    raise ValueError("MCP tool returned empty response payload")


class MCPResourceFinderClient:
    """Async client wrapping the read-only GuardianMesh Resource Finder MCP server."""

    def __init__(
        self,
        server_url: str | None = None,
        *,
        in_process_server: Any | None = None,
        timeout_s: float | None = None,
    ) -> None:
        self._server_url_override = server_url
        self._in_process_server = in_process_server
        self._timeout_override = timeout_s

    @property
    def server_url(self) -> str:
        if self._in_process_server is not None:
            return "in-process://guardianmesh-resource-finder/mcp"
        raw = (
            self._server_url_override
            if self._server_url_override is not None
            else os.environ.get(MCP_SERVER_URL_ENV, "")
        )
        return raw.strip()

    @property
    def is_configured(self) -> bool:
        return self._in_process_server is not None or bool(self.server_url)

    def describe(self) -> dict[str, Any]:
        return {
            "server_name": MCP_SERVER_NAME,
            "configured": self.is_configured,
            "server_url": self.server_url or None,
            "transport": "in-process" if self._in_process_server is not None else "streamable-http",
            "read_only": True,
            "tools": list(MCP_TOOLS),
        }

    async def _call_tool(self, tool_name: str, arguments: dict[str, Any]) -> dict[str, Any]:
        target: Any = self._in_process_server if self._in_process_server is not None else self.server_url
        timeout = _configured_timeout(self._timeout_override)
        async with Client(target, read_timeout_seconds=timeout) as client:
            result = await client.call_tool(tool_name, arguments)
        return _parse_call_result(result)

    async def get_neighborhood_guidance(
        self, neighborhood_id: str, trace_id: str
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        start = time.perf_counter()
        target_url = self.server_url
        try:
            payload = await self._call_tool(
                "get_neighborhood_guidance",
                {"neighborhood": neighborhood_id},
            )
            if payload.get("ok") is True:
                source = payload.get("source") or {}
                normalized = {
                    "id": payload["neighborhood_id"],
                    "name": payload["neighborhood_name"],
                    "airQualityIndex": int(payload["air_quality_index"]),
                    "airQualityBand": str(payload["air_quality_band"]),
                    "heatRisk": str(payload["heat_risk"]),
                    "greenActions": list(payload.get("green_actions", [])),
                    "citation": source.get(
                        "citation",
                        f"mcp-resource-finder#neighborhoods/{neighborhood_id}",
                    ),
                }
                return normalized, ToolCallRecord(
                    agent="sustainability",
                    tool="mcp.get_neighborhood_guidance",
                    target_url=target_url,
                    latency_ms=_elapsed_ms(start),
                    status="ok",
                    summary=(
                        f"MCP returned AQI {normalized['airQualityIndex']} "
                        f"for {normalized['name']} (origin={source.get('origin', 'mcp')}, trace={trace_id[:8]})"
                    ),
                    fallback_used=False,
                )
            err_code = payload.get("error_code", "unknown")
            return None, ToolCallRecord(
                agent="sustainability",
                tool="mcp.get_neighborhood_guidance",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="not_found" if err_code == "unknown_neighborhood" else "error",
                summary=f"MCP rejected/missed neighborhood {neighborhood_id}: {err_code}",
                fallback_used=False,
            )
        except Exception as exc:
            logger.warning("MCP get_neighborhood_guidance failed for %s: %s", neighborhood_id, exc)
            return None, ToolCallRecord(
                agent="sustainability",
                tool="mcp.get_neighborhood_guidance",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="fallback",
                summary=f"MCP unreachable ({type(exc).__name__}); falling back to SustainabilityToolClient",
                fallback_used=True,
            )

    async def find_cooling_centers(
        self, neighborhood_id: str, trace_id: str, limit: int = 2
    ) -> tuple[list[dict[str, Any]] | None, str | None, ToolCallRecord]:
        start = time.perf_counter()
        target_url = self.server_url
        try:
            payload = await self._call_tool(
                "find_cooling_centers",
                {"neighborhood": neighborhood_id, "limit": limit},
            )
            if payload.get("ok") is True:
                centers = list(payload.get("centers", []))
                citation = (payload.get("source") or {}).get(
                    "citation",
                    f"mcp-resource-finder#cooling-centers/{neighborhood_id}",
                )
                return centers, citation, ToolCallRecord(
                    agent="sustainability",
                    tool="mcp.find_cooling_centers",
                    target_url=target_url,
                    latency_ms=_elapsed_ms(start),
                    status="ok",
                    summary=(
                        f"MCP returned {len(centers)} cooling center(s) for "
                        f"{payload.get('neighborhood_name', neighborhood_id)} (trace={trace_id[:8]})"
                    ),
                    fallback_used=False,
                )
            return None, None, ToolCallRecord(
                agent="sustainability",
                tool="mcp.find_cooling_centers",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="not_found",
                summary=f"MCP cooling centers returned {payload.get('error_code', 'error')}",
                fallback_used=False,
            )
        except Exception as exc:
            logger.warning("MCP find_cooling_centers failed for %s: %s", neighborhood_id, exc)
            return None, None, ToolCallRecord(
                agent="sustainability",
                tool="mcp.find_cooling_centers",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="fallback",
                summary=f"MCP cooling centers unreachable ({type(exc).__name__})",
                fallback_used=True,
            )

    async def list_safer_routes(
        self, origin: str, destination: str, trace_id: str, mode: str = "any"
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        start = time.perf_counter()
        target_url = self.server_url
        try:
            payload = await self._call_tool(
                "list_safer_routes",
                {
                    "from_neighborhood": origin,
                    "to_neighborhood": destination,
                    "mode": mode,
                },
            )
            routes = list(payload.get("routes", []))
            if payload.get("ok") is True and routes:
                primary = routes[0]
                source = payload.get("source") or {}
                normalized = {
                    "recommended": primary["id"],
                    "mode": primary["mode"],
                    "distanceKm": float(primary["distance_km"]),
                    "durationMinutes": primary.get("duration_minutes"),
                    "reason": primary["reason"],
                    "via": list(primary.get("via", [])),
                    "citation": source.get(
                        "citation",
                        f"mcp-resource-finder#routes/{origin}/{destination}",
                    ),
                }
                return normalized, ToolCallRecord(
                    agent="saferoute",
                    tool="mcp.list_safer_routes",
                    target_url=target_url,
                    latency_ms=_elapsed_ms(start),
                    status="ok",
                    summary=(
                        f"MCP returned route {normalized['recommended']} "
                        f"(origin={source.get('origin', 'mcp')}, trace={trace_id[:8]})"
                    ),
                    fallback_used=False,
                )
            err_code = payload.get("error_code", "route_not_found")
            return None, ToolCallRecord(
                agent="saferoute",
                tool="mcp.list_safer_routes",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="not_found" if err_code == "route_not_found" else "error",
                summary=f"MCP returned no route for {origin}->{destination}: {err_code}",
                fallback_used=False,
            )
        except Exception as exc:
            logger.warning("MCP list_safer_routes failed for %s->%s: %s", origin, destination, exc)
            return None, ToolCallRecord(
                agent="saferoute",
                tool="mcp.list_safer_routes",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="fallback",
                summary=f"MCP unreachable ({type(exc).__name__}); falling back to SafeRouteToolClient",
                fallback_used=True,
            )
