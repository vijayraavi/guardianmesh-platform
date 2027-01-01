"""Multi-agent graph engine for the Microsoft Foundry orchestrator (AB#960).

Implements a production Supervisor -> Parallel Specialists -> Synthesizer/Verifier
topology with:
  - Explicit Pydantic v2 handoff state (app.state.HandoffState),
  - Concurrent specialist fan-out via asyncio.gather() on hybrid queries,
  - Hard loop prevention via max_turns,
  - Live Microsoft Foundry / Model Router reasoning (app.foundry_client) with
    automatic, transparent fallback to deterministic offline mode, and
  - Live async HTTP tool clients (app.tools) with explicit fallback recording.

Backward-compatible helpers (mentioned_neighborhoods, route_question,
orchestrate, AgentAnswer, REFUSAL) are preserved for existing callers and evals.
"""

from __future__ import annotations

import asyncio
import re
import time
import uuid
from dataclasses import dataclass, field
from typing import Any

from app import knowledge
from app.foundry_client import (
    FoundryModelClient,
    FoundryUnavailableError,
    foundry_configured,
    select_model_deployment,
)
from app.state import (
    AskResponse,
    HandoffState,
    RoutingDecision,
    SpecialistResult,
    ToolCallRecord,
)
from app.mcp_client import MCPResourceFinderClient
from app.tools import SafeRouteToolClient, SustainabilityToolClient

SUSTAINABILITY_WORDS = {
    "air", "aqi", "quality", "heat", "hot", "green", "sustainability",
    "pollution", "plant", "plants", "clean", "environment", "advisory",
    "cooling", "center", "centers", "shelter", "shade",
}
COOLING_CENTER_WORDS = {"cooling", "center", "centers", "shelter", "cool"}
SAFEROUTE_WORDS = {
    "route", "routes", "way", "path", "walk", "walking", "cycle", "cycling",
    "directions", "travel", "go", "reach", "saferoute", "safer", "safest",
}

REFUSAL = (
    "I can only answer questions about GuardianMesh neighborhood sustainability "
    "guidance and safer routes, using the curated dataset."
)


@dataclass
class AgentAnswer:
    """Backward-compatible v1 answer dataclass used by offline evals."""

    agent: str
    answer: str
    grounded: bool
    citations: list[str] = field(default_factory=list)
    facts: dict[str, Any] = field(default_factory=dict)


def _tokens(text: str) -> list[str]:
    return re.findall(r"[a-z]+", text.lower())


def _elapsed_ms(start: float) -> float:
    return round((time.perf_counter() - start) * 1000.0, 2)


def _normalize_neighborhood(name: str | None) -> str | None:
    if not name:
        return None
    lowered = name.strip().lower()
    if lowered in knowledge.NEIGHBORHOODS:
        return lowered
    slug = re.sub(r"[^a-z0-9]+", "-", lowered).strip("-")
    if slug in knowledge.NEIGHBORHOODS:
        return slug
    for nid, data in knowledge.NEIGHBORHOODS.items():
        if data["name"].lower() == lowered:
            return nid
    return slug or None


def mentioned_neighborhoods(question: str) -> list[str]:
    """Neighborhood ids in order of appearance."""
    lowered = question.lower()
    found: list[tuple[int, str]] = []
    for nid, data in knowledge.NEIGHBORHOODS.items():
        positions = [
            p
            for p in (lowered.find(nid), lowered.find(data["name"].lower()))
            if p >= 0
        ]
        if positions:
            found.append((min(positions), nid))
    return [nid for _, nid in sorted(found)]


def _question_without_place_names(question: str) -> str:
    """Mask known neighborhood names before counting domain keywords.

    Prevents a place name like 'Green Park' from falsely triggering the
    sustainability keyword 'green' on a pure routing question.
    """
    cleaned = question.lower()
    for nid, data in knowledge.NEIGHBORHOODS.items():
        cleaned = cleaned.replace(data["name"].lower(), " ")
        cleaned = cleaned.replace(nid, " ")
    return cleaned


def classify_offline(question: str, neighborhood: str | None = None) -> RoutingDecision:
    """Deterministic Supervisor routing and Model Router tier selection."""
    words = set(_tokens(_question_without_place_names(question)))
    safe = len(words & SAFEROUTE_WORDS)
    sust = len(words & SUSTAINABILITY_WORDS)
    places = mentioned_neighborhoods(question)
    if not places and neighborhood:
        norm = _normalize_neighborhood(neighborhood)
        if norm:
            places = [norm]

    if sust > 0 and safe > 0:
        return RoutingDecision(
            intent="hybrid",
            complexity="high",
            selected_model_tier=select_model_deployment("high"),
            target_specialists=["sustainability", "saferoute"],
            rationale=(
                "Question spans both sustainability (air/heat) and safer-route domains; "
                "fanning out to both specialists in parallel with reasoning tier."
            ),
        )
    if safe > 0 and (len(places) >= 2 or sust == 0):
        return RoutingDecision(
            intent="saferoute",
            complexity="low",
            selected_model_tier=select_model_deployment("low"),
            target_specialists=["saferoute"],
            rationale="Question requests a safer walking or cycling route between neighborhoods.",
        )
    if sust > 0 or places:
        return RoutingDecision(
            intent="sustainability",
            complexity="low",
            selected_model_tier=select_model_deployment("low"),
            target_specialists=["sustainability"],
            rationale="Question asks for neighborhood air quality, heat risk, or green actions.",
        )
    return RoutingDecision(
        intent="general",
        complexity="low",
        selected_model_tier=select_model_deployment("low"),
        target_specialists=[],
        rationale="Out-of-scope or non-domain query; refusing without specialist fan-out.",
    )


def route_question(question: str) -> str:
    """Backward-compatible specialist router returning sustainability, saferoute, hybrid, or none."""
    decision = classify_offline(question)
    return "none" if decision.intent == "general" else decision.intent


class SupervisorAgent:
    """Classifies intent, selects Model Router tier, and chooses target specialists."""

    def __init__(self, foundry_client: FoundryModelClient | None = None) -> None:
        self._foundry = foundry_client

    async def route(self, state: HandoffState) -> RoutingDecision:
        if not state.record_turn():
            decision = RoutingDecision(
                intent="general",
                complexity="low",
                selected_model_tier=select_model_deployment("low"),
                target_specialists=[],
                rationale="Stopped by max_turns loop guard before routing.",
            )
            state.routing = decision
            return decision

        if state.mode == "foundry" and self._foundry is not None:
            try:
                decision = await self._foundry.route_query(
                    state.question, state.neighborhood
                )
                # Normalize specialists to known agent names only.
                allowed = {"sustainability", "saferoute"}
                decision.target_specialists = [
                    s for s in decision.target_specialists if s in allowed
                ]
                state.routing = decision
                return decision
            except FoundryUnavailableError as exc:
                state.mode = "offline"
                state.fallback_reason = str(exc)

        decision = classify_offline(state.question, state.neighborhood)
        state.routing = decision
        return decision


class SustainabilitySpecialistAgent:
    """Retrieves neighborhood AQI, heat risk, and green actions via SustainabilityToolClient."""

    name = "sustainability"

    def __init__(
        self,
        tool_client: SustainabilityToolClient,
        foundry_client: FoundryModelClient | None = None,
        mcp_client: MCPResourceFinderClient | None = None,
    ) -> None:
        self._tools = tool_client
        self._foundry = foundry_client
        self._mcp = mcp_client

    async def run(self, state: HandoffState) -> SpecialistResult:
        start = time.perf_counter()
        if not state.record_turn():
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=True,
            )

        places = mentioned_neighborhoods(state.question)
        if not places and state.neighborhood:
            norm = _normalize_neighborhood(state.neighborhood)
            if norm:
                places = [norm]
        if not places:
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=False,
            )

        # For hybrid queries mentioning origin and destination, fetch both concurrently.
        target_ids = places[:2] if state.routing and state.routing.intent == "hybrid" else places[:1]
        records: list[dict[str, Any]] = []
        tool_calls: list[ToolCallRecord] = []
        cooling_centers: list[dict[str, Any]] = []
        extra_citations: list[str] = []

        async def _fetch_one(nid: str) -> tuple[dict[str, Any] | None, list[ToolCallRecord]]:
            calls: list[ToolCallRecord] = []
            if self._mcp is not None and self._mcp.is_configured:
                mcp_data, mcp_tc = await self._mcp.get_neighborhood_guidance(nid, state.trace_id)
                calls.append(mcp_tc)
                if mcp_data is not None or mcp_tc.status == "not_found":
                    return mcp_data, calls
            http_data, http_tc = await self._tools.get_guidance(nid, state.trace_id)
            calls.append(http_tc)
            return http_data, calls

        lookups = await asyncio.gather(*(_fetch_one(nid) for nid in target_ids))
        for data, tcs in lookups:
            tool_calls.extend(tcs)
            if data is not None:
                records.append(data)

        if (
            self._mcp is not None
            and self._mcp.is_configured
            and bool(set(_tokens(state.question)) & COOLING_CENTER_WORDS)
        ):
            centers, cc_citation, cc_tc = await self._mcp.find_cooling_centers(
                target_ids[0], state.trace_id, limit=2
            )
            tool_calls.append(cc_tc)
            if centers:
                cooling_centers = centers
                if cc_citation:
                    extra_citations.append(cc_citation)

        if not records:
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=any(tc.fallback_used for tc in tool_calls),
                tool_calls=tool_calls,
            )

        citations = [r["citation"] for r in records] + extra_citations
        primary = records[0]
        facts: dict[str, Any] = {
            "airQualityIndex": primary["airQualityIndex"],
            "airQualityBand": primary["airQualityBand"],
            "heatRisk": primary["heatRisk"],
        }
        if len(records) > 1:
            facts["neighborhoods"] = {
                r["id"]: {
                    "airQualityIndex": r["airQualityIndex"],
                    "airQualityBand": r["airQualityBand"],
                    "heatRisk": r["heatRisk"],
                }
                for r in records
            }
        if cooling_centers:
            facts["coolingCenters"] = [c["name"] for c in cooling_centers]

        deterministic_parts = [
            (
                f"{r['name']}: air quality index {r['airQualityIndex']} "
                f"({r['airQualityBand']}), heat risk {r['heatRisk']}. "
                "Suggested actions: " + " ".join(r["greenActions"])
            )
            for r in records
        ]
        if cooling_centers:
            names = "; ".join(f"{c['name']} ({c['hours']})" for c in cooling_centers)
            deterministic_parts.append(f"Nearby cooling centers: {names}.")
        findings = " ".join(deterministic_parts)

        if state.mode == "foundry" and self._foundry is not None and state.routing is not None:
            try:
                findings = await self._foundry.reason_specialist(
                    agent_name=self.name,
                    question=state.question,
                    tool_data={"neighborhoods": records},
                    citations=citations,
                    model=state.routing.selected_model_tier,
                )
            except FoundryUnavailableError as exc:
                state.mode = "offline"
                state.fallback_reason = state.fallback_reason or str(exc)

        fallback_used = any(tc.fallback_used for tc in tool_calls)
        return SpecialistResult(
            agent_name=self.name,
            findings=findings,
            citations=citations,
            facts=facts,
            grounded=True,
            confidence=0.95 if not fallback_used else 0.85,
            latency_ms=_elapsed_ms(start),
            fallback_used=fallback_used,
            tool_calls=tool_calls,
        )


class SafeRouteSpecialistAgent:
    """Retrieves cleaner-air walking and cycling routes via SafeRouteToolClient."""

    name = "saferoute"

    def __init__(
        self,
        tool_client: SafeRouteToolClient,
        foundry_client: FoundryModelClient | None = None,
        mcp_client: MCPResourceFinderClient | None = None,
    ) -> None:
        self._tools = tool_client
        self._foundry = foundry_client
        self._mcp = mcp_client

    async def run(self, state: HandoffState) -> SpecialistResult:
        start = time.perf_counter()
        if not state.record_turn():
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=True,
            )

        places = mentioned_neighborhoods(state.question)
        if len(places) == 1 and state.neighborhood:
            norm = _normalize_neighborhood(state.neighborhood)
            if norm and norm != places[0]:
                places = [norm, places[0]]

        if len(places) < 2:
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=False,
            )

        origin, destination = places[0], places[1]
        q_tokens = set(_tokens(state.question))
        mode = "walk" if (q_tokens & {"walk", "walking"}) and not (q_tokens & {"cycle", "cycling"}) else (
            "cycle" if (q_tokens & {"cycle", "cycling"}) and not (q_tokens & {"walk", "walking"}) else "any"
        )
        tool_calls: list[ToolCallRecord] = []
        route: dict[str, Any] | None = None
        if self._mcp is not None and self._mcp.is_configured:
            mcp_route, mcp_tc = await self._mcp.list_safer_routes(
                origin, destination, state.trace_id, mode=mode
            )
            tool_calls.append(mcp_tc)
            if mcp_route is not None or mcp_tc.status == "not_found":
                route = mcp_route
            else:
                route, http_tc = await self._tools.get_route(origin, destination, state.trace_id)
                tool_calls.append(http_tc)
        else:
            route, http_tc = await self._tools.get_route(origin, destination, state.trace_id)
            tool_calls.append(http_tc)

        fallback_used = any(tc.fallback_used for tc in tool_calls)
        if route is None:
            return SpecialistResult(
                agent_name=self.name,
                findings=REFUSAL,
                grounded=False,
                confidence=0.0,
                latency_ms=_elapsed_ms(start),
                fallback_used=fallback_used,
                tool_calls=tool_calls,
            )

        orig_name = knowledge.NEIGHBORHOODS.get(origin, {}).get("name", origin)
        dest_name = knowledge.NEIGHBORHOODS.get(destination, {}).get("name", destination)
        findings = (
            f"Safer route from {orig_name} to {dest_name}: "
            f"{route['recommended']} ({route['mode']}, {route['distanceKm']} km). "
            f"{route['reason']}"
        )
        citations = [route["citation"]]
        facts = {
            "recommended": route["recommended"],
            "distanceKm": route["distanceKm"],
            "mode": route["mode"],
        }

        if state.mode == "foundry" and self._foundry is not None and state.routing is not None:
            try:
                findings = await self._foundry.reason_specialist(
                    agent_name=self.name,
                    question=state.question,
                    tool_data={"origin": orig_name, "destination": dest_name, "route": route},
                    citations=citations,
                    model=state.routing.selected_model_tier,
                )
            except FoundryUnavailableError as exc:
                state.mode = "offline"
                state.fallback_reason = state.fallback_reason or str(exc)

        return SpecialistResult(
            agent_name=self.name,
            findings=findings,
            citations=citations,
            facts=facts,
            grounded=True,
            confidence=0.95 if not fallback_used else 0.85,
            latency_ms=_elapsed_ms(start),
            fallback_used=fallback_used,
            tool_calls=tool_calls,
        )


class SynthesizerVerifierAgent:
    """Merges specialist findings and verifies groundedness against citations."""

    name = "synthesizer_verifier"

    def __init__(self, foundry_client: FoundryModelClient | None = None) -> None:
        self._foundry = foundry_client

    async def run(
        self, state: HandoffState
    ) -> tuple[str, bool, bool, list[str], dict[str, Any]]:
        grounded_results = [r for r in state.specialist_results if r.grounded]
        if not grounded_results:
            state.verification_passed = False
            return REFUSAL, False, False, [], {}

        if not state.record_turn():
            # Loop cap hit before synthesizer; still return grounded specialist findings safely.
            citations = _merge_citations(grounded_results)
            facts = _merge_facts(grounded_results)
            answer = " ".join(r.findings for r in grounded_results)
            verified = bool(citations) and all(bool(r.citations) for r in grounded_results)
            state.verification_passed = verified
            return answer, True, verified, citations, facts

        citations = _merge_citations(grounded_results)
        facts = _merge_facts(grounded_results)
        deterministic_verified = bool(citations) and all(
            bool(r.citations) for r in grounded_results
        )

        if len(grounded_results) == 1:
            answer = grounded_results[0].findings
        else:
            answer = " ".join(
                f"[{r.agent_name.title()}] {r.findings}" for r in grounded_results
            )

        verified = deterministic_verified
        if state.mode == "foundry" and self._foundry is not None and state.routing is not None:
            try:
                answer, model_verified = await self._foundry.synthesize_and_verify(
                    question=state.question,
                    specialist_results=grounded_results,
                    model=state.routing.selected_model_tier,
                )
                verified = bool(model_verified) and deterministic_verified
            except FoundryUnavailableError as exc:
                state.mode = "offline"
                state.fallback_reason = state.fallback_reason or str(exc)

        state.verification_passed = verified
        return answer, True, verified, citations, facts


def _merge_citations(results: list[SpecialistResult]) -> list[str]:
    seen: set[str] = set()
    merged: list[str] = []
    for r in results:
        for c in r.citations:
            if c not in seen:
                seen.add(c)
                merged.append(c)
    return merged


def _merge_facts(results: list[SpecialistResult]) -> dict[str, Any]:
    merged: dict[str, Any] = {}
    for r in results:
        merged.update(r.facts)
    return merged


class MultiAgentOrchestrator:
    """Executes Supervisor -> Parallel Specialists -> Synthesizer/Verifier."""

    def __init__(
        self,
        *,
        sustainability_client: SustainabilityToolClient | None = None,
        saferoute_client: SafeRouteToolClient | None = None,
        foundry_client: FoundryModelClient | None = None,
        mcp_client: MCPResourceFinderClient | None = None,
        max_turns: int = 4,
    ) -> None:
        self._foundry = foundry_client if foundry_client is not None else FoundryModelClient()
        self._sustainability_tools = sustainability_client or SustainabilityToolClient()
        self._saferoute_tools = saferoute_client or SafeRouteToolClient()
        self._mcp = mcp_client if mcp_client is not None else MCPResourceFinderClient()
        self._supervisor = SupervisorAgent(foundry_client=self._foundry)
        self._specialists: dict[str, Any] = {
            "sustainability": SustainabilitySpecialistAgent(
                self._sustainability_tools,
                foundry_client=self._foundry,
                mcp_client=self._mcp,
            ),
            "saferoute": SafeRouteSpecialistAgent(
                self._saferoute_tools,
                foundry_client=self._foundry,
                mcp_client=self._mcp,
            ),
        }
        self._synthesizer = SynthesizerVerifierAgent(foundry_client=self._foundry)
        self._default_max_turns = max_turns

    def describe_agents(self) -> dict[str, Any]:
        """Metadata returned by GET /api/v1/agents."""
        return {
            "topology": "supervisor -> parallel_specialists -> synthesizer_verifier",
            "mode": "foundry" if foundry_configured() else "offline",
            "max_turns": self._default_max_turns,
            "model_router_policy": {
                "low_complexity": select_model_deployment("low"),
                "high_complexity": select_model_deployment("high"),
            },
            "tools": {
                "sustainability_live_configured": bool(self._sustainability_tools.base_url),
                "saferoute_live_configured": bool(self._saferoute_tools.base_url),
                "mcp_server_configured": self._mcp.is_configured,
            },
            "mcp": self._mcp.describe(),
            "agents": [
                {
                    "name": "supervisor",
                    "role": "Intent classification, complexity scoring, and Model Router tier selection",
                },
                {
                    "name": "sustainability",
                    "role": "Neighborhood AQI, heat risk, and green-action specialist",
                    "tool": "sustainability.get_guidance",
                },
                {
                    "name": "saferoute",
                    "role": "Cleaner-air walking and cycling route specialist",
                    "tool": "saferoute.get_route",
                },
                {
                    "name": "synthesizer_verifier",
                    "role": "Merges parallel specialist findings and verifies citation groundedness",
                },
            ],
        }

    async def run(
        self,
        question: str,
        *,
        neighborhood: str | None = None,
        trace_id: str | None = None,
        max_turns: int | None = None,
    ) -> AskResponse:
        start = time.perf_counter()
        effective_max_turns = max_turns if max_turns is not None else self._default_max_turns
        state = HandoffState(
            trace_id=trace_id or uuid.uuid4().hex,
            question=question,
            neighborhood=neighborhood,
            mode="foundry" if foundry_configured() else "offline",
            max_turns=effective_max_turns,
        )

        # 1. Supervisor routing
        routing = await self._supervisor.route(state)

        # 2. Specialist execution (parallel fan-out for hybrid queries)
        target_agents = [
            self._specialists[name]
            for name in routing.target_specialists
            if name in self._specialists
        ]
        parallel_execution = len(target_agents) > 1

        if parallel_execution:
            results = await asyncio.gather(*(agent.run(state) for agent in target_agents))
            state.specialist_results = list(results)
        elif len(target_agents) == 1:
            state.specialist_results = [await target_agents[0].run(state)]
        else:
            state.specialist_results = []

        # 3. Synthesis & groundedness verification
        answer, grounded, verified, citations, facts = await self._synthesizer.run(state)
        state.total_latency_ms = _elapsed_ms(start)

        agent_label = "none" if routing.intent == "general" else routing.intent
        all_tool_calls = [
            tc for r in state.specialist_results for tc in r.tool_calls
        ]
        specialists_invoked = [r.agent_name for r in state.specialist_results]

        return AskResponse(
            agent=agent_label,
            answer=answer,
            grounded=grounded,
            citations=citations,
            facts=facts,
            mode=state.mode,
            source={"dataset": knowledge.DATASET_NAME, "note": knowledge.DATASET_NOTE},
            trace_id=state.trace_id,
            routing=routing,
            specialists_invoked=specialists_invoked,
            parallel_execution=parallel_execution,
            tool_calls=all_tool_calls,
            verification_passed=verified,
            fallback_reason=state.fallback_reason,
            total_latency_ms=state.total_latency_ms,
            turn_count=state.turn_count,
            max_turns=state.max_turns,
        )


def orchestrate(question: str) -> AgentAnswer:
    """Backward-compatible synchronous wrapper used by evals/run_evals.py."""
    orchestrator = MultiAgentOrchestrator()
    resp = asyncio.run(orchestrator.run(question))
    return AgentAnswer(
        agent=resp.agent,
        answer=resp.answer,
        grounded=resp.grounded,
        citations=resp.citations,
        facts=resp.facts,
    )
