"""GuardianMesh read-only Resource Finder MCP server (AB#961).

Built on the official Model Context Protocol Python SDK (mcp==2.4.1, MCPServer
— the v2 evolution of FastMCP) using the modern Streamable HTTP transport at
/mcp. Exposes exactly three read-only, strictly validated tools with no write
or mutation surface.
"""

from __future__ import annotations

import logging
import os
from typing import Annotated

import httpx
from mcp.server.mcpserver import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import ToolAnnotations
from pydantic import Field
from starlette.applications import Starlette
from starlette.requests import Request
from starlette.responses import JSONResponse

from app.data import (
    COOLING_CENTERS,
    DATASET_NAME,
    DATASET_NOTE,
    NEIGHBORHOODS,
    lookup_sample_routes,
)
from app.models import (
    CoolingCenter,
    CoolingCentersResult,
    NeighborhoodGuidanceResult,
    SaferRouteItem,
    SaferRoutesResult,
    SourceMetadata,
)
from app.validation import (
    ALLOWED_NEIGHBORHOODS,
    InputValidationError,
    validate_limit,
    validate_mode,
    validate_neighborhood,
)

logger = logging.getLogger(__name__)

SERVICE_NAME = "mcp-resource-finder"
SERVICE_VERSION = "0.1.0"
MCP_PATH = "/mcp"
SUSTAINABILITY_URL_ENV = "SUSTAINABILITY_URL"
SAFEROUTE_URL_ENV = "SAFEROUTE_URL"
UPSTREAM_TIMEOUT_ENV = "MCP_UPSTREAM_TIMEOUT_S"
ALLOWED_HOSTS_ENV = "MCP_ALLOWED_HOSTS"
DEFAULT_UPSTREAM_TIMEOUT_S = 2.5

READ_ONLY_ANNOTATIONS = ToolAnnotations(
    read_only_hint=True,
    destructive_hint=False,
    idempotent_hint=True,
    open_world_hint=False,
)

TOOL_NAMES: tuple[str, ...] = (
    "get_neighborhood_guidance",
    "find_cooling_centers",
    "list_safer_routes",
)


def _upstream_timeout() -> float:
    raw = os.environ.get(UPSTREAM_TIMEOUT_ENV)
    if not raw:
        return DEFAULT_UPSTREAM_TIMEOUT_S
    try:
        val = float(raw)
        return val if val > 0 else DEFAULT_UPSTREAM_TIMEOUT_S
    except ValueError:
        return DEFAULT_UPSTREAM_TIMEOUT_S


def _sustainability_url() -> str:
    return os.environ.get(SUSTAINABILITY_URL_ENV, "").strip().rstrip("/")


def _saferoute_url() -> str:
    return os.environ.get(SAFEROUTE_URL_ENV, "").strip().rstrip("/")


def _allowed_hosts() -> list[str]:
    defaults = [
        "127.0.0.1:*",
        "localhost:*",
        "[::1]:*",
        "mcp-resource-finder:*",
        "mcp-resource-finder",
        "mcp-resource-finder.guardianmesh.svc.cluster.local:*",
        "testserver",
    ]
    extra = os.environ.get(ALLOWED_HOSTS_ENV, "").strip()
    if extra:
        for host in extra.split(","):
            h = host.strip()
            if h and h not in defaults:
                defaults.append(h)
    return defaults


def build_mcp_server() -> MCPServer:
    """Construct the read-only GuardianMesh Resource Finder MCPServer instance."""
    server = MCPServer(
        name="guardianmesh-resource-finder",
        title="GuardianMesh Resource Finder (Read-Only MCP Server)",
        version=SERVICE_VERSION,
        instructions=(
            "Read-only Model Context Protocol server providing neighborhood air-quality "
            "guidance, public cooling centers, and cleaner-air walking/cycling routes for "
            "GuardianMesh. Never accepts write or mutation operations."
        ),
    )

    @server.custom_route("/healthz", methods=["GET"])
    async def healthz(_request: Request) -> JSONResponse:
        return JSONResponse({"status": "ok", "service": SERVICE_NAME})

    @server.custom_route("/readyz", methods=["GET"])
    async def readyz(_request: Request) -> JSONResponse:
        return JSONResponse(
            {
                "status": "ready",
                "service": SERVICE_NAME,
                "version": SERVICE_VERSION,
                "transport": "streamable-http",
                "mcp_path": MCP_PATH,
                "read_only": True,
                "tools": list(TOOL_NAMES),
                "neighborhoods": len(NEIGHBORHOODS),
                "upstreams": {
                    "sustainability_configured": bool(_sustainability_url()),
                    "saferoute_configured": bool(_saferoute_url()),
                },
            }
        )

    @server.tool(
        name="get_neighborhood_guidance",
        title="Get Neighborhood Air-Quality & Heat Guidance",
        annotations=READ_ONLY_ANNOTATIONS,
    )
    async def get_neighborhood_guidance(
        neighborhood: Annotated[
            str,
            Field(
                description=(
                    "GuardianMesh neighborhood name or slug. Allowed values: "
                    "green-park, hillcrest, lakeview, market-square, riverside."
                ),
                min_length=1,
                max_length=64,
            ),
        ],
    ) -> NeighborhoodGuidanceResult:
        """Return read-only air quality index, heat risk, and green actions for a neighborhood.

        Proxies to SUSTAINABILITY_URL when configured with a strict timeout and
        transparently falls back to the curated sample dataset when offline.
        """
        try:
            nid = validate_neighborhood(neighborhood, "neighborhood")
        except InputValidationError as exc:
            return NeighborhoodGuidanceResult(
                ok=False,
                error_code=exc.code,
                error_message=exc.message,
                allowed_neighborhoods=list(ALLOWED_NEIGHBORHOODS),
            )

        base = _sustainability_url()
        if base:
            url = f"{base}/api/v1/guidance/{nid}"
            try:
                async with httpx.AsyncClient(timeout=_upstream_timeout()) as client:
                    resp = await client.get(url)
                if resp.status_code == 200:
                    payload = resp.json()
                    dataset = payload.get("source", {}).get("dataset", "sustainability-api")
                    return NeighborhoodGuidanceResult(
                        ok=True,
                        neighborhood_id=payload["neighborhood"]["id"],
                        neighborhood_name=payload["neighborhood"]["name"],
                        air_quality_index=int(payload["airQuality"]["index"]),
                        air_quality_band=str(payload["airQuality"]["band"]),
                        heat_risk=str(payload["heatRisk"]),
                        green_actions=list(payload.get("greenActions", [])),
                        source=SourceMetadata(
                            dataset=dataset,
                            origin="live-sustainability-api",
                            citation=f"{dataset}#neighborhoods/{nid}",
                            note=payload.get("source", {}).get("note", DATASET_NOTE),
                        ),
                    )
            except (httpx.HTTPError, KeyError, ValueError) as exc:
                logger.warning("Sustainability upstream fallback for %s: %s", nid, exc)

        rec = NEIGHBORHOODS[nid]
        return NeighborhoodGuidanceResult(
            ok=True,
            neighborhood_id=rec["id"],
            neighborhood_name=rec["name"],
            air_quality_index=rec["airQualityIndex"],
            air_quality_band=rec["airQualityBand"],
            heat_risk=rec["heatRisk"],
            green_actions=list(rec["greenActions"]),
            source=SourceMetadata(
                dataset=DATASET_NAME,
                origin="sample-dataset",
                citation=f"{DATASET_NAME}#neighborhoods/{nid}",
                note=DATASET_NOTE,
            ),
        )

    @server.tool(
        name="find_cooling_centers",
        title="Find Public Cooling Centers",
        annotations=READ_ONLY_ANNOTATIONS,
    )
    async def find_cooling_centers(
        neighborhood: Annotated[
            str,
            Field(
                description=(
                    "GuardianMesh neighborhood name or slug. Allowed values: "
                    "green-park, hillcrest, lakeview, market-square, riverside."
                ),
                min_length=1,
                max_length=64,
            ),
        ],
        limit: Annotated[
            int,
            Field(
                default=3,
                description="Maximum number of cooling centers to return (1 to 10).",
            ),
        ] = 3,
    ) -> CoolingCentersResult:
        """Return read-only public cooling centers and shaded water stops for a neighborhood."""
        try:
            nid = validate_neighborhood(neighborhood, "neighborhood")
            bounded_limit = validate_limit(limit)
        except InputValidationError as exc:
            return CoolingCentersResult(
                ok=False,
                error_code=exc.code,
                error_message=exc.message,
                allowed_neighborhoods=list(ALLOWED_NEIGHBORHOODS),
                limit=limit if isinstance(limit, int) else 3,
            )

        all_centers = COOLING_CENTERS.get(nid, [])
        selected = [CoolingCenter(**c) for c in all_centers[:bounded_limit]]
        return CoolingCentersResult(
            ok=True,
            neighborhood_id=nid,
            neighborhood_name=NEIGHBORHOODS[nid]["name"],
            limit=bounded_limit,
            total_available=len(all_centers),
            centers=selected,
            source=SourceMetadata(
                dataset=DATASET_NAME,
                origin="sample-dataset",
                citation=f"{DATASET_NAME}#cooling-centers/{nid}",
                note=DATASET_NOTE,
            ),
        )

    @server.tool(
        name="list_safer_routes",
        title="List Cleaner-Air Walking & Cycling Routes",
        annotations=READ_ONLY_ANNOTATIONS,
    )
    async def list_safer_routes(
        from_neighborhood: Annotated[
            str,
            Field(
                description=(
                    "Origin neighborhood name or slug. Allowed values: "
                    "green-park, hillcrest, lakeview, market-square, riverside."
                ),
                min_length=1,
                max_length=64,
            ),
        ],
        to_neighborhood: Annotated[
            str,
            Field(
                description=(
                    "Destination neighborhood name or slug. Allowed values: "
                    "green-park, hillcrest, lakeview, market-square, riverside."
                ),
                min_length=1,
                max_length=64,
            ),
        ],
        mode: Annotated[
            str,
            Field(
                default="any",
                description="Travel mode filter: any, walk, or cycle.",
            ),
        ] = "any",
    ) -> SaferRoutesResult:
        """Return read-only cleaner-air walking and cycling routes between two neighborhoods.

        Proxies to SAFEROUTE_URL when configured with a strict timeout and
        transparently falls back to the curated sample dataset when offline.
        """
        try:
            origin = validate_neighborhood(from_neighborhood, "from_neighborhood")
            dest = validate_neighborhood(to_neighborhood, "to_neighborhood")
            clean_mode = validate_mode(mode)
        except InputValidationError as exc:
            return SaferRoutesResult(
                ok=False,
                error_code=exc.code,
                error_message=exc.message,
                allowed_neighborhoods=list(ALLOWED_NEIGHBORHOODS),
                mode=mode if isinstance(mode, str) else "any",
            )

        if origin == dest:
            return SaferRoutesResult(
                ok=False,
                error_code="same_origin_and_destination",
                error_message="from_neighborhood and to_neighborhood must be different.",
                allowed_neighborhoods=list(ALLOWED_NEIGHBORHOODS),
                from_neighborhood=origin,
                to_neighborhood=dest,
                mode=clean_mode,
            )

        base = _saferoute_url()
        if base:
            url = f"{base}/api/v1/routes"
            try:
                async with httpx.AsyncClient(timeout=_upstream_timeout()) as client:
                    resp = await client.get(url, params={"from": origin, "to": dest})
                if resp.status_code == 200:
                    payload = resp.json()
                    route_mode = str(payload.get("mode", "walk or cycle"))
                    if clean_mode == "any" or clean_mode in route_mode.lower():
                        dataset = payload.get("source", {}).get("dataset", "saferoute-api")
                        item = SaferRouteItem(
                            id=str(payload["recommended"]),
                            mode=route_mode,
                            distance_km=float(payload["distanceKm"]),
                            duration_minutes=payload.get("durationMinutes"),
                            reason=str(payload["reason"]),
                            via=list(payload.get("via", [])),
                        )
                        return SaferRoutesResult(
                            ok=True,
                            from_neighborhood=origin,
                            to_neighborhood=dest,
                            mode=clean_mode,
                            routes=[item],
                            source=SourceMetadata(
                                dataset=dataset,
                                origin="live-saferoute-api",
                                citation=f"{dataset}#routes/{origin}/{dest}",
                                note=payload.get("source", {}).get("note", DATASET_NOTE),
                            ),
                        )
            except (httpx.HTTPError, KeyError, ValueError) as exc:
                logger.warning("SafeRoute upstream fallback for %s->%s: %s", origin, dest, exc)

        sample_routes = lookup_sample_routes(origin, dest)
        filtered = [
            SaferRouteItem(
                id=r["id"],
                mode=r["mode"],
                distance_km=float(r["distanceKm"]),
                duration_minutes=r.get("durationMinutes"),
                reason=r["reason"],
                via=list(r.get("via", [])),
            )
            for r in sample_routes
            if clean_mode == "any" or clean_mode in r.get("supportedModes", [])
        ]
        if not filtered:
            return SaferRoutesResult(
                ok=False,
                error_code="route_not_found",
                error_message=(
                    f"No curated route found from {origin} to {dest} for mode '{clean_mode}'."
                ),
                allowed_neighborhoods=list(ALLOWED_NEIGHBORHOODS),
                from_neighborhood=origin,
                to_neighborhood=dest,
                mode=clean_mode,
                routes=[],
                source=SourceMetadata(
                    dataset=DATASET_NAME,
                    origin="sample-dataset",
                    citation=f"{DATASET_NAME}#routes/{origin}/{dest}",
                    note=DATASET_NOTE,
                ),
            )

        return SaferRoutesResult(
            ok=True,
            from_neighborhood=origin,
            to_neighborhood=dest,
            mode=clean_mode,
            routes=filtered,
            source=SourceMetadata(
                dataset=DATASET_NAME,
                origin="sample-dataset",
                citation=f"{DATASET_NAME}#routes/{origin}/{dest}",
                note=DATASET_NOTE,
            ),
        )

    return server


mcp_server = build_mcp_server()


def create_app(server: MCPServer | None = None) -> Starlette:
    """Create the ASGI Starlette app serving Streamable HTTP at /mcp plus /healthz and /readyz."""
    target = server or mcp_server
    security = TransportSecuritySettings(
        enable_dns_rebinding_protection=True,
        allowed_hosts=_allowed_hosts(),
        validate_host=True,
        validate_origin=False,
    )
    return target.streamable_http_app(
        streamable_http_path=MCP_PATH,
        json_response=True,
        stateless_http=True,
        transport_security=security,
        host="0.0.0.0",
    )
