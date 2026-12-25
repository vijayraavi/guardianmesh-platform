"""Offline evaluation harness for the orchestrator (AB#933).

Scores routing accuracy, groundedness (answers cite the curated dataset, and
out-of-scope questions are refused) and fact accuracy. Exits 1 when any score
is below its threshold. No network, credentials or Microsoft Foundry project.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.agents import orchestrate  # noqa: E402

CASES = Path(__file__).with_name("cases.json")


def evaluate() -> tuple[dict[str, float], list[str]]:
    spec = json.loads(CASES.read_text(encoding="utf-8"))
    cases = spec["cases"]
    routing = grounded = facts = 0
    failures: list[str] = []
    for case in cases:
        result = orchestrate(case["question"])
        ok_route = result.agent == case["expectedAgent"]
        ok_ground = result.grounded == case["expectGrounded"] and (
            bool(result.citations) if case["expectGrounded"] else not result.citations
        )
        ok_facts = all(result.facts.get(k) == v for k, v in case["expectedFacts"].items())
        routing += ok_route
        grounded += ok_ground
        facts += ok_facts
        for label, ok in (("routing", ok_route), ("groundedness", ok_ground), ("facts", ok_facts)):
            if not ok:
                failures.append(f"{case['id']}: {label} check failed (agent={result.agent}, grounded={result.grounded})")
    n = len(cases)
    scores = {
        "routingAccuracy": routing / n,
        "groundedness": grounded / n,
        "factAccuracy": facts / n,
    }
    for key, threshold in spec["thresholds"].items():
        if scores[key] < threshold:
            failures.append(f"{key} {scores[key]:.2f} is below threshold {threshold:.2f}")
    return scores, failures


def main() -> int:
    scores, failures = evaluate()
    for key, value in scores.items():
        print(f"{key}: {value:.2f}")
    for f in failures:
        print(f"FAIL {f}")
    print("Evaluation passed." if not failures else "Evaluation failed.")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
