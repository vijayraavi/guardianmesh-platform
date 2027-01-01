"""Curated read-only sample dataset for the Resource Finder MCP server (AB#961).

Aligned with services/foundry-orchestrator/app/knowledge.py so local laptop
labs, CI runs, and Docker Compose sessions produce consistent, grounded answers
even when upstream services are offline or unconfigured.
"""

from __future__ import annotations

from typing import Any

DATASET_NAME = "guardianmesh-mcp-resource-finder-sample"
DATASET_NOTE = (
    "Illustrative read-only sample data for local development, CI, and book labs only."
)

NEIGHBORHOODS: dict[str, dict[str, Any]] = {
    "riverside": {
        "id": "riverside",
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
        "id": "hillcrest",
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
        "id": "lakeview",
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
        "id": "green-park",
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
        "id": "market-square",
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

COOLING_CENTERS: dict[str, list[dict[str, Any]]] = {
    "riverside": [
        {
            "id": "cc-riverside-library",
            "name": "Riverside Public Library Cooling Lounge",
            "neighborhood": "riverside",
            "address": "14 Promenade Road, Riverside",
            "hours": "09:00-20:00",
            "amenities": ["air-conditioned seating", "filtered drinking water", "wheelchair access"],
            "status": "open",
        },
        {
            "id": "cc-riverside-pavilion",
            "name": "Riverside Boathouse Shaded Pavilion",
            "neighborhood": "riverside",
            "address": "3 Greenway Pier, Riverside",
            "hours": "07:00-19:00",
            "amenities": ["shaded seating", "water refill station", "misting fans"],
            "status": "open",
        },
    ],
    "hillcrest": [
        {
            "id": "cc-hillcrest-hall",
            "name": "Hillcrest Civic Community Hall",
            "neighborhood": "hillcrest",
            "address": "22 Ridgeway Avenue, Hillcrest",
            "hours": "08:00-21:00",
            "amenities": ["air-conditioned seating", "filtered drinking water", "first-aid desk"],
            "status": "open",
        },
        {
            "id": "cc-hillcrest-clinic",
            "name": "Hillcrest Ward Health Cooling Room",
            "neighborhood": "hillcrest",
            "address": "9 Upper Terrace, Hillcrest",
            "hours": "09:00-18:00",
            "amenities": ["air-conditioned seating", "oral rehydration salts", "wheelchair access"],
            "status": "open",
        },
        {
            "id": "cc-hillcrest-grove",
            "name": "Hillcrest Shaded Grove Kiosk",
            "neighborhood": "hillcrest",
            "address": "Hill Path South Entrance, Hillcrest",
            "hours": "06:30-19:30",
            "amenities": ["shaded benches", "water refill station"],
            "status": "open",
        },
    ],
    "lakeview": [
        {
            "id": "cc-lakeview-center",
            "name": "Lakeview Waterfront Recreation Center",
            "neighborhood": "lakeview",
            "address": "8 Lake Loop West, Lakeview",
            "hours": "08:00-20:00",
            "amenities": ["air-conditioned seating", "filtered drinking water", "wheelchair access"],
            "status": "open",
        },
        {
            "id": "cc-lakeview-gazebo",
            "name": "Lakeview North Breeze Gazebo",
            "neighborhood": "lakeview",
            "address": "Lake Loop Trail Marker 4, Lakeview",
            "hours": "06:00-20:00",
            "amenities": ["shaded seating", "water refill station"],
            "status": "open",
        },
    ],
    "green-park": [
        {
            "id": "cc-green-park-gate",
            "name": "Green Park Botanical Visitor Hall",
            "neighborhood": "green-park",
            "address": "1 Park Gate Circle, Green Park",
            "hours": "08:00-19:30",
            "amenities": ["air-conditioned seating", "water refill station", "wheelchair access"],
            "status": "open",
        },
        {
            "id": "cc-green-park-canopy",
            "name": "Green Park Banyan Canopy Shelter",
            "neighborhood": "green-park",
            "address": "Central Meadow Path, Green Park",
            "hours": "06:00-19:00",
            "amenities": ["natural tree canopy shade", "filtered drinking water", "benches"],
            "status": "open",
        },
    ],
    "market-square": [
        {
            "id": "cc-market-hall",
            "name": "Market Square Shaded Community Hall",
            "neighborhood": "market-square",
            "address": "41 Shaded Lane, behind Market Square",
            "hours": "08:00-21:00",
            "amenities": ["air-conditioned seating", "filtered drinking water", "misting zone"],
            "status": "open",
        },
        {
            "id": "cc-market-transit",
            "name": "Market Square Transit Concourse Cooling Bay",
            "neighborhood": "market-square",
            "address": "East Concourse Level 1, Market Square",
            "hours": "07:00-22:00",
            "amenities": ["air-conditioned seating", "water refill station", "wheelchair access"],
            "status": "open",
        },
    ],
}

ROUTES: dict[tuple[str, str], list[dict[str, Any]]] = {
    ("riverside", "hillcrest"): [
        {
            "id": "riverside-greenway-hillcrest",
            "mode": "walk or cycle",
            "supportedModes": ["walk", "cycle"],
            "distanceKm": 3.4,
            "durationMinutes": 38,
            "reason": "Shaded greenway with lower traffic exposure than the main road.",
            "via": ["riverside path", "greenway bridge"],
        },
    ],
    ("riverside", "lakeview"): [
        {
            "id": "riverside-lake-promenade",
            "mode": "walk or cycle",
            "supportedModes": ["walk", "cycle"],
            "distanceKm": 2.1,
            "durationMinutes": 24,
            "reason": "Lakeside promenade separated from motor traffic.",
            "via": ["riverside path", "lake promenade"],
        },
    ],
    ("hillcrest", "lakeview"): [
        {
            "id": "hillcrest-park-link-lakeview",
            "mode": "cycle",
            "supportedModes": ["cycle"],
            "distanceKm": 4.0,
            "durationMinutes": 18,
            "reason": "Park link avoids the busy hillcrest junction.",
            "via": ["shaded hill path", "park link"],
        },
    ],
    ("riverside", "green-park"): [
        {
            "id": "riverside-path-green-park",
            "mode": "walk",
            "supportedModes": ["walk"],
            "distanceKm": 1.8,
            "durationMinutes": 23,
            "reason": "Low-traffic riverside path; usually the cleanest-air option.",
            "via": ["riverside path", "park gate"],
        },
        {
            "id": "riverside-cycleway-green-park",
            "mode": "cycle",
            "supportedModes": ["cycle"],
            "distanceKm": 2.0,
            "durationMinutes": 9,
            "reason": "Dedicated greenway bike lane bypassing arterial traffic.",
            "via": ["riverside path", "greenway bike lane", "park gate"],
        },
    ],
    ("market-square", "green-park"): [
        {
            "id": "shaded-lane-green-park",
            "mode": "cycle",
            "supportedModes": ["cycle"],
            "distanceKm": 2.6,
            "durationMinutes": 12,
            "reason": "Uses the shaded lane behind the square to avoid peak traffic.",
            "via": ["shaded lane", "community hall", "park gate"],
        },
        {
            "id": "community-hall-walk-green-park",
            "mode": "walk",
            "supportedModes": ["walk"],
            "distanceKm": 2.4,
            "durationMinutes": 30,
            "reason": "Shaded pedestrian corridor passing the community hall water stop.",
            "via": ["shaded lane", "community hall", "south park path"],
        },
    ],
    ("riverside", "market-square"): [
        {
            "id": "riverside-backstreet-market-square",
            "mode": "walk or cycle",
            "supportedModes": ["walk", "cycle"],
            "distanceKm": 2.9,
            "durationMinutes": 31,
            "reason": "Tree-lined residential link that bypasses the congested market arterial.",
            "via": ["riverside path", "shaded lane"],
        },
    ],
}


def lookup_sample_routes(origin: str, destination: str) -> list[dict[str, Any]]:
    """Return curated routes between two neighborhood IDs (bidirectional)."""
    direct = ROUTES.get((origin, destination))
    if direct is not None:
        return list(direct)
    reverse = ROUTES.get((destination, origin))
    if reverse is not None:
        return [
            {**item, "via": list(reversed(item["via"]))}
            for item in reverse
        ]
    return []
