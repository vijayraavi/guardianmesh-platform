"""Routing and grounded specialist agents for the orchestrator skeleton."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any

from app import knowledge

SUSTAINABILITY_WORDS = {
    "air", "aqi", "quality", "heat", "hot", "green", "sustainability",
    "pollution", "plant", "plants", "clean", "environment",
}
SAFEROUTE_WORDS = {
    "route", "routes", "way", "path", "walk", "walking", "cycle", "cycling",
    "directions", "travel", "go", "reach", "saferoute",
}

REFUSAL = (
    "I can only answer questions about GuardianMesh neighborhood sustainability "
    "guidance and safer routes, using the curated dataset."
)


@dataclass
class AgentAnswer:
    agent: str
    answer: str
    grounded: bool
    citations: list[str] = field(default_factory=list)
    facts: dict[str, Any] = field(default_factory=dict)


def _tokens(text: str) -> list[str]:
    return re.findall(r"[a-z]+", text.lower())


def mentioned_neighborhoods(question: str) -> list[str]:
    """Neighborhood ids in order of appearance."""
    lowered = question.lower()
    found = []
    for nid, data in knowledge.NEIGHBORHOODS.items():
        positions = [p for p in (lowered.find(nid), lowered.find(data["name"].lower())) if p >= 0]
        if positions:
            found.append((min(positions), nid))
    return [nid for _, nid in sorted(found)]


def route_question(question: str) -> str:
    """Pick the specialist agent: sustainability, saferoute or none."""
    words = set(_tokens(question))
    safe = len(words & SAFEROUTE_WORDS)
    sust = len(words & SUSTAINABILITY_WORDS)
    places = mentioned_neighborhoods(question)
    if safe and (len(places) >= 2 or not sust):
        return "saferoute"
    if sust or places:
        return "sustainability"
    return "none"


def sustainability_agent(question: str) -> AgentAnswer:
    places = mentioned_neighborhoods(question)
    if not places:
        return AgentAnswer("sustainability", REFUSAL, grounded=False)
    nid = places[0]
    n = knowledge.NEIGHBORHOODS[nid]
    answer = (
        f"{n['name']}: air quality index {n['airQualityIndex']} ({n['airQualityBand']}), "
        f"heat risk {n['heatRisk']}. Suggested actions: " + " ".join(n["greenActions"])
    )
    return AgentAnswer(
        agent="sustainability",
        answer=answer,
        grounded=True,
        citations=[f"{knowledge.DATASET_NAME}#neighborhoods/{nid}"],
        facts={k: n[k] for k in ("airQualityIndex", "airQualityBand", "heatRisk")},
    )


def saferoute_agent(question: str) -> AgentAnswer:
    places = mentioned_neighborhoods(question)
    if len(places) < 2:
        return AgentAnswer("saferoute", REFUSAL, grounded=False)
    origin, destination = places[0], places[1]
    route = knowledge.find_route(origin, destination)
    if route is None:
        return AgentAnswer("saferoute", REFUSAL, grounded=False)
    answer = (
        f"Safer route from {knowledge.NEIGHBORHOODS[origin]['name']} to "
        f"{knowledge.NEIGHBORHOODS[destination]['name']}: {route['recommended']} "
        f"({route['mode']}, {route['distanceKm']} km). {route['reason']}"
    )
    return AgentAnswer(
        agent="saferoute",
        answer=answer,
        grounded=True,
        citations=[f"{knowledge.DATASET_NAME}#routes/{route['recommended']}"],
        facts={"recommended": route["recommended"], "distanceKm": route["distanceKm"]},
    )


def orchestrate(question: str) -> AgentAnswer:
    target = route_question(question)
    if target == "sustainability":
        return sustainability_agent(question)
    if target == "saferoute":
        return saferoute_agent(question)
    return AgentAnswer("none", REFUSAL, grounded=False)
