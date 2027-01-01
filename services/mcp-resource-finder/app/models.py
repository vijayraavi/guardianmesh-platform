"""Strict Pydantic v2 structured output contracts for MCP tools (AB#961)."""

from __future__ import annotations

from pydantic import BaseModel, Field


class SourceMetadata(BaseModel):
    """Provenance metadata so callers know whether data came from live APIs or sample data."""

    dataset: str
    origin: str = Field(
        description="Data origin: 'live-sustainability-api', 'live-saferoute-api', or 'sample-dataset'."
    )
    citation: str
    note: str


class NeighborhoodGuidanceResult(BaseModel):
    """Structured result for get_neighborhood_guidance."""

    ok: bool = True
    error_code: str | None = None
    error_message: str | None = None
    allowed_neighborhoods: list[str] = Field(default_factory=list)
    neighborhood_id: str | None = None
    neighborhood_name: str | None = None
    air_quality_index: int | None = None
    air_quality_band: str | None = None
    heat_risk: str | None = None
    green_actions: list[str] = Field(default_factory=list)
    source: SourceMetadata | None = None


class CoolingCenter(BaseModel):
    """A single public cooling center entry."""

    id: str
    name: str
    neighborhood: str
    address: str
    hours: str
    amenities: list[str] = Field(default_factory=list)
    status: str


class CoolingCentersResult(BaseModel):
    """Structured result for find_cooling_centers."""

    ok: bool = True
    error_code: str | None = None
    error_message: str | None = None
    allowed_neighborhoods: list[str] = Field(default_factory=list)
    neighborhood_id: str | None = None
    neighborhood_name: str | None = None
    limit: int = 3
    total_available: int = 0
    centers: list[CoolingCenter] = Field(default_factory=list)
    source: SourceMetadata | None = None


class SaferRouteItem(BaseModel):
    """A single cleaner-air walking or cycling route."""

    id: str
    mode: str
    distance_km: float
    duration_minutes: int | None = None
    reason: str
    via: list[str] = Field(default_factory=list)


class SaferRoutesResult(BaseModel):
    """Structured result for list_safer_routes."""

    ok: bool = True
    error_code: str | None = None
    error_message: str | None = None
    allowed_neighborhoods: list[str] = Field(default_factory=list)
    from_neighborhood: str | None = None
    to_neighborhood: str | None = None
    mode: str = "any"
    routes: list[SaferRouteItem] = Field(default_factory=list)
    source: SourceMetadata | None = None
