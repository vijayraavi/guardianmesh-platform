"""Strict read-only input validation and injection guardrails (AB#961).

Every MCP tool validates arguments against an explicit allow-list, enforces
length and range bounds, and rejects control characters or injection-looking
payloads before touching any data source or upstream service.
"""

from __future__ import annotations

import re

from app.data import NEIGHBORHOODS

MAX_INPUT_LENGTH = 64
MIN_LIMIT = 1
MAX_LIMIT = 10

ALLOWED_NEIGHBORHOODS: tuple[str, ...] = tuple(sorted(NEIGHBORHOODS.keys()))
ALLOWED_MODES: tuple[str, ...] = ("any", "walk", "cycle")

_INJECTION_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"[\x00-\x1f\x7f]"),  # control characters
    re.compile(r"\.\.|[/\\\\]"),  # path traversal / slashes
    re.compile(r"[;\x60|&$<>]|\$\{"),  # shell metacharacters / template expansion
    re.compile(r"--|/\*|\*/|'|\""),  # SQL comment / quote patterns
    re.compile(
        r"(\bignore\s+previous\b|\bsystem\s*:|\bassistant\s*:|\bdrop\s+table\b|\bselect\s+.+\s+from\b|\bunion\s+select\b)",
        re.IGNORECASE,
    ),
)

_SAFE_TOKEN_RE = re.compile(r"^[a-zA-Z][a-zA-Z0-9\s_-]{0,63}$")


class InputValidationError(ValueError):
    """Raised when a tool argument violates read-only input guardrails."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def _check_safe_string(value: str, field_name: str) -> str:
    if not isinstance(value, str):
        raise InputValidationError("invalid_type", f"{field_name} must be a string.")
    stripped = value.strip()
    if not stripped:
        raise InputValidationError("empty_input", f"{field_name} must not be empty.")
    if len(stripped) > MAX_INPUT_LENGTH:
        raise InputValidationError(
            "input_too_long",
            f"{field_name} exceeds maximum length of {MAX_INPUT_LENGTH} characters.",
        )
    for pattern in _INJECTION_PATTERNS:
        if pattern.search(stripped):
            raise InputValidationError(
                "rejected_unsafe_input",
                f"{field_name} contains disallowed characters or injection patterns.",
            )
    if not _SAFE_TOKEN_RE.match(stripped):
        raise InputValidationError(
            "invalid_format",
            f"{field_name} must contain only letters, numbers, spaces, hyphens, or underscores.",
        )
    return stripped


def validate_neighborhood(raw: str, field_name: str = "neighborhood") -> str:
    """Validate and normalize a neighborhood name against the allow-list."""
    cleaned = _check_safe_string(raw, field_name)
    normalized = re.sub(r"[\s_]+", "-", cleaned.lower())
    if normalized not in NEIGHBORHOODS:
        allowed = ", ".join(ALLOWED_NEIGHBORHOODS)
        raise InputValidationError(
            "unknown_neighborhood",
            f"Unknown {field_name} '{cleaned}'. Allowed neighborhoods: {allowed}.",
        )
    return normalized


def validate_limit(limit: int) -> int:
    """Enforce bounded result limits for list/search tools."""
    if isinstance(limit, bool) or not isinstance(limit, int):
        raise InputValidationError("invalid_limit", "limit must be an integer.")
    if limit < MIN_LIMIT or limit > MAX_LIMIT:
        raise InputValidationError(
            "limit_out_of_range",
            f"limit must be between {MIN_LIMIT} and {MAX_LIMIT} (got {limit}).",
        )
    return limit


def validate_mode(raw: str) -> str:
    """Validate route travel mode against the explicit allow-list."""
    cleaned = _check_safe_string(raw, "mode").lower()
    if cleaned not in ALLOWED_MODES:
        allowed = ", ".join(ALLOWED_MODES)
        raise InputValidationError(
            "invalid_mode",
            f"Unsupported mode '{cleaned}'. Allowed modes: {allowed}.",
        )
    return cleaned
