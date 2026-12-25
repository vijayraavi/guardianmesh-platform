"""Explicit Pydantic v2 handoff and execution state contracts (AB#960).

Every handoff between the Supervisor, parallel Specialist agents, and the
Synthesizer/Verifier passes through these typed models so routing decisions,
tool calls, citations, fallback reasons, and turn limits are inspectable and
auditable at runtime.
"""

from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field

IntentType = Literal["sustainability", "saferoute", "hybrid", "general"]
ComplexityLevel = Literal["low", "high"]
ExecutionMode = Literal["foundry", "offline"]
ToolStatus = Literal["ok", "fallback", "error", "not_found"]


class RoutingDecision(BaseModel):
    """Structured routing decision emitted by the Supervisor agent."""

    intent: IntentType
    complexity: ComplexityLevel
    selected_model_tier: str = Field(min_length=1)
    target_specialists: list[str] = Field(default_factory=list)
    rationale: str = Field(min_length=1)


class ToolCallRecord(BaseModel):
    """Observable record of a single downstream service or fallback tool call."""

    agent: str
    tool: str
    target_url: str
    latency_ms: float = Field(ge=0.0)
    status: ToolStatus
    summary: str
    fallback_used: bool = False


class SpecialistResult(BaseModel):
    """Structured output returned by one specialist agent."""

    agent_name: str
    findings: str
    citations: list[str] = Field(default_factory=list)
    facts: dict[str, Any] = Field(default_factory=dict)
    grounded: bool = False
    confidence: float = Field(ge=0.0, le=1.0)
    latency_ms: float = Field(ge=0.0)
    fallback_used: bool = False
    tool_calls: list[ToolCallRecord] = Field(default_factory=list)


class HandoffState(BaseModel):
    """Mutable graph state carried across Supervisor -> Specialists -> Verifier."""

    trace_id: str = Field(min_length=1)
    question: str = Field(min_length=1)
    neighborhood: str | None = None
    mode: ExecutionMode = "offline"
    turn_count: int = Field(default=0, ge=0)
    max_turns: int = Field(default=4, ge=1, le=10)
    routing: RoutingDecision | None = None
    specialist_results: list[SpecialistResult] = Field(default_factory=list)
    verification_passed: bool = False
    fallback_reason: str | None = None
    total_latency_ms: float = Field(default=0.0, ge=0.0)

    def can_take_turn(self) -> bool:
        """Return True when another agent turn is permitted under max_turns."""
        return self.turn_count < self.max_turns

    def record_turn(self) -> bool:
        """Consume one turn if available; return False if loop cap is reached."""
        if not self.can_take_turn():
            if not self.fallback_reason:
                self.fallback_reason = (
                    f"max_turns_exceeded: stopped at {self.turn_count}/{self.max_turns} turns"
                )
            return False
        self.turn_count += 1
        return True


class AskResponse(BaseModel):
    """API response preserving v1 fields while exposing full multi-agent state."""

    # Backward-compatible v1 contract fields
    agent: str
    answer: str
    grounded: bool
    citations: list[str] = Field(default_factory=list)
    facts: dict[str, Any] = Field(default_factory=dict)
    mode: ExecutionMode
    source: dict[str, str]

    # Rich v2 multi-agent execution metadata
    trace_id: str
    routing: RoutingDecision
    specialists_invoked: list[str] = Field(default_factory=list)
    parallel_execution: bool = False
    tool_calls: list[ToolCallRecord] = Field(default_factory=list)
    verification_passed: bool = False
    fallback_reason: str | None = None
    total_latency_ms: float = Field(ge=0.0)
    turn_count: int = Field(ge=0)
    max_turns: int = Field(ge=1)
