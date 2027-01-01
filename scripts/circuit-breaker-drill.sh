#!/usr/bin/env bash
# SafeRoute Circuit Breaker Fault Drill (AB#962).
# Starts Sustainability (real FastAPI service when uvicorn/fastapi are installed,
# or a zero-dependency stdlib HTTP stub serving services/sustainability/app/data/guidance.json)
# and SafeRoute locally, verifies live air-quality enrichment, stops Sustainability to trip
# the breaker CLOSED -> OPEN, confirms cached and cold-cache degraded responses while
# /readyz stays 200 (degraded=true), then restarts Sustainability to verify HALF-OPEN -> CLOSED.
#
# Cost impact: Rs 0 (100% local). No Docker required.
# Usage: bash scripts/circuit-breaker-drill.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
SUST_PORT="${SUST_PORT:-18001}"
SR_PORT="${SR_PORT:-18081}"
CB_OPEN_TIMEOUT="${CB_OPEN_TIMEOUT:-3s}"
SUST_PID=""
SR_PID=""

cleanup() {
  [[ -n "${SR_PID}" ]] && kill "${SR_PID}" 2>/dev/null || true
  [[ -n "${SUST_PID}" ]] && kill "${SUST_PID}" 2>/dev/null || true
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

PY="python3"
USE_UVICORN=0
for cand in "${ROOT}/services/sustainability/.venv/bin/python" "${ROOT}/services/foundry-orchestrator/.venv/bin/python" "python3"; do
  if [[ "${cand}" == "python3" ]] || [[ -x "${cand}" ]]; then
    if "${cand}" -c "import uvicorn, fastapi" >/dev/null 2>&1; then
      PY="${cand}"
      USE_UVICORN=1
      break
    fi
  fi
done

cat >"${TMP_DIR}/stub_sustainability.py" <<'PYEOF'
import http.server, json, pathlib, sys
PORT = int(sys.argv[1])
DATA = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def _send(self, code, obj):
        raw = json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)
    def do_GET(self):
        if self.path == "/readyz": return self._send(200, {"status": "ready", "service": "sustainability-stub"})
        if self.path.startswith("/api/v1/guidance/"):
            nid = self.path.split("/api/v1/guidance/", 1)[1].split("?", 1)[0].lower()
            m = next((n for n in DATA["neighborhoods"] if n["id"] == nid), None)
            if not m: return self._send(404, {"detail": "unknown neighborhood"})
            return self._send(200, {"neighborhood": {"id": m["id"], "name": m["name"]}, "airQuality": {"index": m["airQualityIndex"], "band": m["airQualityBand"]}, "heatRisk": m["heatRisk"]})
        self._send(404, {"detail": "not found"})
http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
PYEOF

start_sustainability() {
  if [[ "${USE_UVICORN}" == "1" ]]; then
    (
      cd "${ROOT}/services/sustainability"
      exec "${PY}" -m uvicorn app.main:app --host 127.0.0.1 --port "${SUST_PORT}" --log-level warning
    ) >"${TMP_DIR}/sustainability.log" 2>&1 &
  else
    "${PY}" "${TMP_DIR}/stub_sustainability.py" "${SUST_PORT}" "${ROOT}/services/sustainability/app/data/guidance.json" >"${TMP_DIR}/sustainability.log" 2>&1 &
  fi
  SUST_PID=$!
  for _ in $(seq 1 40); do
    if curl -fsS "http://127.0.0.1:${SUST_PORT}/readyz" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.25
  done
  echo "ERROR: Sustainability did not become ready on :${SUST_PORT}" >&2
  cat "${TMP_DIR}/sustainability.log" >&2
  exit 1
}

stop_sustainability() {
  if [[ -n "${SUST_PID}" ]]; then
    kill "${SUST_PID}" 2>/dev/null || true
    wait "${SUST_PID}" 2>/dev/null || true
    SUST_PID=""
  fi
}

echo "=== GuardianMesh SafeRoute Circuit Breaker Drill ==="
echo "Building SafeRoute Go binary..."
(cd "${ROOT}/services/saferoute" && go build -o "${TMP_DIR}/saferoute" ./cmd/saferoute)

if [[ "${USE_UVICORN}" == "1" ]]; then
  echo "Starting Sustainability (FastAPI/uvicorn) on :${SUST_PORT}..."
else
  echo "Starting Sustainability (stdlib stub using guidance.json) on :${SUST_PORT}..."
fi
start_sustainability

echo "Starting SafeRoute on :${SR_PORT} (CB_FAILURE_THRESHOLD=3, CB_SUCCESS_THRESHOLD=2, CB_OPEN_TIMEOUT=${CB_OPEN_TIMEOUT})..."
PORT="${SR_PORT}" \
SUSTAINABILITY_URL="http://127.0.0.1:${SUST_PORT}" \
SUSTAINABILITY_TIMEOUT_MS=500 \
CB_FAILURE_THRESHOLD=3 \
CB_SUCCESS_THRESHOLD=2 \
CB_OPEN_TIMEOUT="${CB_OPEN_TIMEOUT}" \
CB_CACHE_TTL=5m \
  "${TMP_DIR}/saferoute" >"${TMP_DIR}/saferoute.out" 2>"${TMP_DIR}/saferoute.log" &
SR_PID=$!

for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${SR_PORT}/readyz" >/dev/null 2>&1; then
    break
  fi
  sleep 0.25
done

summarize() {
  local label="$1"
  local url="$2"
  local trace="$3"
  local body
  body=$(curl -fsS -H "X-Trace-Id: ${trace}" "${url}")
  "${PY}" -c '
import json, sys
d = json.loads(sys.argv[1])
aq = d["airQuality"]
print("  {}: source={} degraded={} circuitState={} aqi={} band={}".format(sys.argv[2], aq["source"], d["degraded"], aq["circuitState"], aq.get("index"), aq.get("band")))
' "${body}" "${label}"
}

echo ""
echo "--- Step 1: Healthy call (Sustainability UP) ---"
HEALTHY_JSON=$(curl -fsS -H "X-Trace-Id: drill-healthy-1" "http://127.0.0.1:${SR_PORT}/api/v1/routes?from=riverside&to=green-park")
"${PY}" -c 'import json, sys; print(json.dumps(json.loads(sys.argv[1]), indent=2))' "${HEALTHY_JSON}"

echo ""
echo "--- Step 2: Stop Sustainability and send 4 requests (expect CLOSED -> OPEN + cache fallback) ---"
stop_sustainability
for i in 1 2 3 4; do
  summarize "Request #${i} (riverside->green-park)" "http://127.0.0.1:${SR_PORT}/api/v1/routes?from=riverside&to=green-park" "drill-down-${i}"
done

echo ""
echo "--- Step 3: Check /readyz and /api/v1/circuit while OPEN ---"
curl -fsS "http://127.0.0.1:${SR_PORT}/readyz" | "${PY}" -m json.tool
curl -fsS "http://127.0.0.1:${SR_PORT}/api/v1/circuit" | "${PY}" -m json.tool

echo ""
echo "--- Step 4: Cold-cache route while OPEN (expect source=unavailable, HTTP 200) ---"
summarize "Cold-cache (market-square->green-park)" "http://127.0.0.1:${SR_PORT}/api/v1/routes?from=market-square&to=green-park" "drill-cold-1"

echo ""
echo "--- Step 5: Restart Sustainability, wait for CB_OPEN_TIMEOUT (${CB_OPEN_TIMEOUT}), send 2 recovery probes ---"
start_sustainability
sleep 3.5
summarize "Probe #1 (expect half-open, source=live)" "http://127.0.0.1:${SR_PORT}/api/v1/routes?from=riverside&to=green-park" "drill-recover-1"
summarize "Probe #2 (expect closed, source=live)" "http://127.0.0.1:${SR_PORT}/api/v1/routes?from=riverside&to=green-park" "drill-recover-2"

echo ""
echo "--- Step 6: Structured JSON circuit-breaker transition logs ---"
grep '"circuit_breaker_transition"' "${TMP_DIR}/saferoute.log" || true

echo ""
echo "Drill complete."
