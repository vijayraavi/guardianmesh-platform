"""Curated offline grounding data for the Sustainability and SafeRoute agents.

When SUSTAINABILITY_URL or SAFEROUTE_URL are unset or unreachable, the tool
clients in app/tools.py fall back to this curated dataset and explicitly record
fallback_used=True in each ToolCallRecord so offline execution is never hidden.
"""

from __future__ import annotations

from typing import Any

DATASET_NAME = "guardianmesh-orchestrator-sample"
DATASET_NOTE = "Illustrative sample data for development and evaluation only."

NEIGHBORHOODS: dict[str, dict[str, Any]] = {
    "riverside": {
        "name": "Riverside",
        "airQualityIndex": 62,
        "airQualityBand": "Satisfactory",
        "heatRisk": "moderate",
        "greenActions": [
            "Walk or cycle the riverside path before 9 AM while the air is cooler.",
            "Water balcony plants in the evening to reduce evaporation.",
        ],
    },
    "hillcrest": {
        "name": "Hillcrest",
        "airQualityIndex": 118,
        "airQualityBand": "Moderate",
        "heatRisk": "high",
        "greenActions": [
            "Use the shaded hill path and carry water on hot afternoons.",
            "Report open waste burning to the ward office.",
        ],
    },
    "lakeview": {
        "name": "Lakeview",
        "airQualityIndex": 45,
        "airQualityBand": "Good",
        "heatRisk": "low",
        "greenActions": [
            "Join the weekend lake clean-up drive.",
            "Choose the lake loop for an evening walk.",
        ],
    },
    "green-park": {
        "name": "Green Park",
        "airQualityIndex": 41,
        "airQualityBand": "Good",
        "heatRisk": "low",
        "greenActions": [
            "Join the weekend tree-care walk in Green Park.",
            "Use the refill station near the park gate instead of buying bottled water.",
        ],
    },
    "market-square": {
        "name": "Market Square",
        "airQualityIndex": 148,
        "airQualityBand": "Moderate",
        "heatRisk": "high",
        "greenActions": [
            "Avoid the main market road at peak traffic hours; use the shaded lane behind the square.",
            "Carry water and rest in the shaded community hall between 12 PM and 4 PM.",
        ],
    },
}

ROUTES: dict[tuple[str, str], dict[str, Any]] = {
    ("riverside", "hillcrest"): {
        "recommended": "riverside-greenway-hillcrest",
        "mode": "walk or cycle",
        "distanceKm": 3.4,
        "durationMinutes": 38,
        "reason": "Shaded greenway with lower traffic exposure than the main road.",
        "via": ["riverside path", "greenway bridge"],
    },
    ("riverside", "lakeview"): {
        "recommended": "riverside-lake-promenade",
        "mode": "walk or cycle",
        "distanceKm": 2.1,
        "durationMinutes": 24,
        "reason": "Lakeside promenade separated from motor traffic.",
        "via": ["riverside path", "lake promenade"],
    },
    ("hillcrest", "lakeview"): {
        "recommended": "hillcrest-park-link-lakeview",
        "mode": "cycle",
        "distanceKm": 4.0,
        "durationMinutes": 18,
        "reason": "Park link avoids the busy hillcrest junction.",
        "via": ["shaded hill path", "park link"],
    },
    ("riverside", "green-park"): {
        "recommended": "riverside-path-green-park",
        "mode": "walk",
        "distanceKm": 1.8,
        "durationMinutes": 23,
        "reason": "Low-traffic riverside path; usually the cleanest-air option.",
        "via": ["riverside path", "park gate"],
    },
    ("market-square", "green-park"): {
        "recommended": "shaded-lane-green-park",
        "mode": "cycle",
        "distanceKm": 2.6,
        "durationMinutes": 12,
        "reason": "Uses the shaded lane behind the square to avoid peak traffic.",
        "via": ["shaded lane", "community hall", "park gate"],
    },
    ("riverside", "market-square"): {
        "recommended": "riverside-library-market-square",
        "mode": "walk",
        "distanceKm": 2.1,
        "durationMinutes": 27,
        "reason": "Crosses one busy junction; prefer mornings.",
        "via": ["riverside path", "library crossing"],
    },
}


def find_route(origin: str, destination: str) -> dict[str, Any] | None:
    """Return a route in either direction, or None when no sample route exists."""
    if (origin, destination) in ROUTES:
        return ROUTES[(origin, destination)]
    if (destination, origin) in ROUTES:
        return ROUTES[(destination, origin)]
    return None
