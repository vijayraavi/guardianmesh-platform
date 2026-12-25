"""Curated offline grounding data for the Sustainability and SafeRoute agents.

The live agents will call the Sustainability and SafeRoute services. For offline
development and evaluation the orchestrator grounds answers in this small,
illustrative dataset, so tests never need a Microsoft Foundry project, network
access or credentials.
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
}

ROUTES: dict[tuple[str, str], dict[str, Any]] = {
    ("riverside", "hillcrest"): {
        "recommended": "riverside-greenway-hillcrest",
        "mode": "walk or cycle",
        "distanceKm": 3.4,
        "reason": "Shaded greenway with lower traffic exposure than the main road.",
    },
    ("riverside", "lakeview"): {
        "recommended": "riverside-lake-promenade",
        "mode": "walk or cycle",
        "distanceKm": 2.1,
        "reason": "Lakeside promenade separated from motor traffic.",
    },
    ("hillcrest", "lakeview"): {
        "recommended": "hillcrest-park-link-lakeview",
        "mode": "cycle",
        "distanceKm": 4.0,
        "reason": "Park link avoids the busy hillcrest junction.",
    },
}


def find_route(origin: str, destination: str) -> dict[str, Any] | None:
    """Return a route in either direction, or None when no sample route exists."""
    if (origin, destination) in ROUTES:
        return ROUTES[(origin, destination)]
    if (destination, origin) in ROUTES:
        return ROUTES[(destination, origin)]
    return None
