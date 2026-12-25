"""Async HTTP service clients with explicit offline fallback (AB#960).

When SUSTAINABILITY_URL or SAFEROUTE_URL are configured, specialist agents call
the live downstream GuardianMesh services over HTTP with a strict timeout and
trace correlation header. When unset or unreachable, the clients fall back to
app/knowledge.py and record fallback_used=True in ToolCallRecord.
"""

from __future__ import annotations

import logging
import os
import time
from typing import Any

import httpx

from app import knowledge
from app.state import ToolCallRecord

logger = logging.getLogger(__name__)

SUSTAINABILITY_URL_ENV = "SUSTAINABILITY_URL"
SAFEROUTE_URL_ENV = "SAFEROUTE_URL"
TOOL_TIMEOUT_ENV = "TOOL_HTTP_TIMEOUT_S"
DEFAULT_TIMEOUT_S = 2.5


def _configured_timeout(override: float | None = None) -> float:
    if override is not None:
        return override
    raw = os.environ.get(TOOL_TIMEOUT_ENV)
    if not raw:
        return DEFAULT_TIMEOUT_S
    try:
        val = float(raw)
        return val if val > 0 else DEFAULT_TIMEOUT_S
    except ValueError:
        return DEFAULT_TIMEOUT_S


def _elapsed_ms(start: float) -> float:
    return round((time.perf_counter() - start) * 1000.0, 2)


class SustainabilityToolClient:
    """Async client for the Sustainability FastAPI service."""

    def __init__(
        self,
        base_url: str | None = None,
        timeout_s: float | None = None,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._base_url_override = base_url
        self._timeout_override = timeout_s
        self._transport = transport

    @property
    def base_url(self) -> str:
        raw = (
            self._base_url_override
            if self._base_url_override is not None
            else os.environ.get(SUSTAINABILITY_URL_ENV, "")
        )
        return raw.rstrip("/")

    async def get_guidance(
        self, neighborhood_id: str, trace_id: str
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        nid = neighborhood_id.lower().strip()
        start = time.perf_counter()
        base = self.base_url

        if base:
            url = f"{base}/api/v1/guidance/{nid}"
            try:
                async with httpx.AsyncClient(
                    timeout=_configured_timeout(self._timeout_override),
                    transport=self._transport,
                ) as client:
                    resp = await client.get(url, headers={"X-Trace-Id": trace_id})
                if resp.status_code == 200:
                    payload = resp.json()
                    normalized = {
                        "id": payload["neighborhood"]["id"],
                        "name": payload["neighborhood"]["name"],
                        "airQualityIndex": payload["airQuality"]["index"],
                        "airQualityBand": payload["airQuality"]["band"],
                        "heatRisk": payload["heatRisk"],
                        "greenActions": payload.get("greenActions", []),
                        "citation": f"{payload.get('source', {}).get('dataset', 'sustainability-api')}#neighborhoods/{nid}",
                    }
                    return normalized, ToolCallRecord(
                        agent="sustainability",
                        tool="sustainability.get_guidance",
                        target_url=url,
                        latency_ms=_elapsed_ms(start),
                        status="ok",
                        summary=f"Live Sustainability API returned AQI {normalized['airQualityIndex']} for {normalized['name']}",
                        fallback_used=False,
                    )
                if resp.status_code == 404:
                    return None, ToolCallRecord(
                        agent="sustainability",
                        tool="sustainability.get_guidance",
                        target_url=url,
                        latency_ms=_elapsed_ms(start),
                        status="not_found",
                        summary=f"Neighborhood '{nid}' not found in Sustainability API",
                        fallback_used=False,
                    )
                logger.warning(
                    "Sustainability API returned HTTP %s for %s; falling back to curated dataset",
                    resp.status_code,
                    nid,
                )
                fallback_reason = f"HTTP {resp.status_code} from Sustainability API"
            except (httpx.HTTPError, ValueError, KeyError) as exc:
                logger.warning(
                    "Sustainability API call failed (%s); falling back to curated dataset",
                    type(exc).__name__,
                )
                fallback_reason = f"{type(exc).__name__} calling Sustainability API"
            return self._offline_lookup(nid, start, url, fallback_reason)

        offline_url = f"offline://{knowledge.DATASET_NAME}#neighborhoods/{nid}"
        return self._offline_lookup(nid, start, offline_url, "SUSTAINABILITY_URL not configured")

    def _offline_lookup(
        self, nid: str, start: float, target_url: str, reason: str
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        data = knowledge.NEIGHBORHOODS.get(nid)
        if data is None:
            return None, ToolCallRecord(
                agent="sustainability",
                tool="sustainability.get_guidance",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="not_found",
                summary=f"Neighborhood '{nid}' not found ({reason})",
                fallback_used=True,
            )
        normalized = {
            "id": nid,
            "name": data["name"],
            "airQualityIndex": data["airQualityIndex"],
            "airQualityBand": data["airQualityBand"],
            "heatRisk": data["heatRisk"],
            "greenActions": data["greenActions"],
            "citation": f"{knowledge.DATASET_NAME}#neighborhoods/{nid}",
        }
        return normalized, ToolCallRecord(
            agent="sustainability",
            tool="sustainability.get_guidance",
            target_url=target_url,
            latency_ms=_elapsed_ms(start),
            status="fallback",
            summary=f"Offline curated fallback ({reason}): AQI {normalized['airQualityIndex']} for {normalized['name']}",
            fallback_used=True,
        )


class SafeRouteToolClient:
    """Async client for the SafeRoute Go HTTP service."""

    def __init__(
        self,
        base_url: str | None = None,
        timeout_s: float | None = None,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._base_url_override = base_url
        self._timeout_override = timeout_s
        self._transport = transport

    @property
    def base_url(self) -> str:
        raw = (
            self._base_url_override
            if self._base_url_override is not None
            else os.environ.get(SAFEROUTE_URL_ENV, "")
        )
        return raw.rstrip("/")

    async def get_route(
        self, origin: str, destination: str, trace_id: str
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        orig, dest = origin.lower().strip(), destination.lower().strip()
        start = time.perf_counter()
        base = self.base_url

        if base:
            url = f"{base}/api/v1/routes?from={orig}&to={dest}"
            try:
                async with httpx.AsyncClient(
                    timeout=_configured_timeout(self._timeout_override),
                    transport=self._transport,
                ) as client:
                    resp = await client.get(url, headers={"X-Trace-Id": trace_id})
                if resp.status_code == 200:
                    payload = resp.json()
                    route = payload["route"]
                    slug = f"{route['from']}-to-{route['to']}-via-{'-'.join(route.get('via', [])[:1] or ['direct'])}".replace(" ", "-")
                    normalized = {
                        "recommended": slug,
                        "mode": route["mode"],
                        "distanceKm": route["distanceKm"],
                        "durationMinutes": route.get("durationMinutes"),
                        "reason": route["airQualityNote"],
                        "via": route.get("via", []),
                        "citation": f"{payload.get('source', {}).get('dataset', 'saferoute-api')}#routes/{slug}",
                    }
                    return normalized, ToolCallRecord(
                        agent="saferoute",
                        tool="saferoute.get_route",
                        target_url=url,
                        latency_ms=_elapsed_ms(start),
                        status="ok",
                        summary=f"Live SafeRoute API returned {normalized['distanceKm']} km {normalized['mode']} route",
                        fallback_used=False,
                    )
                if resp.status_code == 404:
                    return None, ToolCallRecord(
                        agent="saferoute",
                        tool="saferoute.get_route",
                        target_url=url,
                        latency_ms=_elapsed_ms(start),
                        status="not_found",
                        summary=f"No route between '{orig}' and '{dest}' in SafeRoute API",
                        fallback_used=False,
                    )
                logger.warning(
                    "SafeRoute API returned HTTP %s for %s->%s; falling back to curated dataset",
                    resp.status_code,
                    orig,
                    dest,
                )
                fallback_reason = f"HTTP {resp.status_code} from SafeRoute API"
            except (httpx.HTTPError, ValueError, KeyError) as exc:
                logger.warning(
                    "SafeRoute API call failed (%s); falling back to curated dataset",
                    type(exc).__name__,
                )
                fallback_reason = f"{type(exc).__name__} calling SafeRoute API"
            return self._offline_lookup(orig, dest, start, url, fallback_reason)

        offline_url = f"offline://{knowledge.DATASET_NAME}#routes/{orig}-to-{dest}"
        return self._offline_lookup(orig, dest, start, offline_url, "SAFEROUTE_URL not configured")

    def _offline_lookup(
        self, orig: str, dest: str, start: float, target_url: str, reason: str
    ) -> tuple[dict[str, Any] | None, ToolCallRecord]:
        route = knowledge.find_route(orig, dest)
        if route is None:
            return None, ToolCallRecord(
                agent="saferoute",
                tool="saferoute.get_route",
                target_url=target_url,
                latency_ms=_elapsed_ms(start),
                status="not_found",
                summary=f"No route between '{orig}' and '{dest}' ({reason})",
                fallback_used=True,
            )
        normalized = {
            "recommended": route["recommended"],
            "mode": route["mode"],
            "distanceKm": route["distanceKm"],
            "durationMinutes": route.get("durationMinutes"),
            "reason": route["reason"],
            "via": route.get("via", []),
            "citation": f"{knowledge.DATASET_NAME}#routes/{route['recommended']}",
        }
        return normalized, ToolCallRecord(
            agent="saferoute",
            tool="saferoute.get_route",
            target_url=target_url,
            latency_ms=_elapsed_ms(start),
            status="fallback",
            summary=f"Offline curated fallback ({reason}): {normalized['recommended']} ({normalized['distanceKm']} km)",
            fallback_used=True,
        )
