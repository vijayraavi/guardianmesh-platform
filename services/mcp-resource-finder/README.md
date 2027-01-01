# GuardianMesh Resource Finder MCP Server

Read-only **Model Context Protocol (MCP)** server for GuardianMesh (`AB#961`), built on the official Python MCP SDK (`mcp==2.4.1`, `MCPServer` — the v2 successor to `FastMCP`) and exposed over the modern **Streamable HTTP** transport at `/mcp` on port `8080`.

## What MCP Is & Why This Server Is Read-Only

The **Model Context Protocol (MCP)** standardizes how AI agents discover and call external tools and data sources with typed JSON Schemas. Instead of hardcoding REST endpoints or brittle prompt templates into every agent, the Foundry Orchestrator discovers tools at runtime via `list_tools` and invokes them via `call_tool`.

This server is **strictly read-only by design**:
- Every tool is annotated with `readOnlyHint=true`, `destructiveHint=false`, `idempotentHint=true`, `openWorldHint=false`.
- Zero write, mutation, shell, or arbitrary-URL tools exist in the codebase.
- Every string argument is validated against an explicit neighborhood/mode allow-list, bounded in length (`<= 64` chars), and screened against path-traversal, SQL, shell, control-character, and prompt-injection patterns.
- List limits are bounded to `1..10`, and invalid inputs return structured error payloads (`ok: false`, `error_code`, `allowed_neighborhoods`) rather than stack traces.

> **SDK note (v1 → v2):** Older MCP tutorials import `FastMCP` from `mcp.server.fastmcp`. In the official `mcp==2.4.1` SDK, `FastMCP` was renamed to `MCPServer` (`from mcp.server.mcpserver import MCPServer`) and uses the **Streamable HTTP** transport (`/mcp`) instead of legacy SSE.

## Exposed Tools

| Tool | Arguments | Read-Only | Upstream Proxy (Optional) | Description |
|---|---|---|---|---|
| `get_neighborhood_guidance` | `neighborhood: str` | Yes | `SUSTAINABILITY_URL` | Returns AQI, air-quality band, heat risk, and green actions for an allowed neighborhood. |
| `find_cooling_centers` | `neighborhood: str`, `limit: int = 3` (`1..10`) | Yes | Curated dataset | Returns public cooling centers and shaded water stops with hours and amenities. |
| `list_safer_routes` | `from_neighborhood: str`, `to_neighborhood: str`, `mode: str = "any"` (`any`/`walk`/`cycle`) | Yes | `SAFEROUTE_URL` | Returns cleaner-air walking/cycling routes filtered by travel mode. |

Health endpoints: `GET /healthz` and `GET /readyz`.

## Run Locally

### Bash (Linux / macOS / WSL)
```bash
cd services/mcp-resource-finder
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q
uvicorn app.main:app --host 127.0.0.1 --port 8080
```

### PowerShell (Windows)
```powershell
Set-Location services\mcp-resource-finder
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements-dev.txt
pytest -q
uvicorn app.main:app --host 127.0.0.1 --port 8080
```

Verify readiness:
```bash
curl -s http://127.0.0.1:8080/readyz | python3 -m json.tool
```

## Test with the Official MCP Inspector

With the server running on `http://127.0.0.1:8080/mcp`:
```bash
npx @modelcontextprotocol/inspector
```
In the Inspector UI, select **Streamable HTTP**, enter `http://127.0.0.1:8080/mcp`, click **Connect**, open the **Tools** tab, and run `get_neighborhood_guidance`, `find_cooling_centers`, or `list_safer_routes`.

## Test with a Python MCP Client

```python
import asyncio, json
from mcp.client import Client

async def main() -> None:
    async with Client("http://127.0.0.1:8080/mcp") as client:
        tools = await client.list_tools()
        print("Tools:", [t.name for t in tools.tools])
        res = await client.call_tool(
            "find_cooling_centers",
            {"neighborhood": "Hillcrest", "limit": 2},
        )
        print(json.dumps(res.structured_content, indent=2))

asyncio.run(main())
```

## Real-World Use Cases

1. **Multi-Agent Grounding:** Specialist agents in `services/foundry-orchestrator` query live neighborhood AQI, cooling centers, and cleaner-air routes over MCP without duplicating REST client logic.
2. **Safe Citizen Self-Service:** Exposing municipal climate and routing data to LLM assistants through an allow-listed, read-only boundary prevents prompt injection from mutating backend databases.
3. **Zero-Cost Local & CI Labs:** Curated sample datasets let engineers and book readers test end-to-end MCP tool calling offline before provisioning Azure resources.

## Production Best Practices

- **Separate read and write MCP servers:** Keep read-only discovery tools isolated from any future mutating tools (which require OAuth/Entra ID scopes and human approval).
- **Use Streamable HTTP with stateless mode (`stateless_http=True`):** Enables horizontal pod autoscaling behind Kubernetes Ingress without sticky sessions.
- **Enable DNS rebinding protection (`TransportSecuritySettings`):** Explicitly allow-list `Host` headers (`MCP_ALLOWED_HOSTS` for custom Ingress hostnames).
- **Always bound timeouts and fallbacks:** Upstream calls to Sustainability/SafeRoute enforce `MCP_UPSTREAM_TIMEOUT_S` (default `2.5s`) and report provenance in `source.origin`.
- **Run as non-root with pip stripped:** The container runs as UID `10001` with `pip`/`ensurepip` removed so Trivy reports zero fixable HIGH/CRITICAL CVEs.

## Important Notes to Remember

- The built-in dataset (`guardianmesh-mcp-resource-finder-sample`) is **illustrative sample data** for local development, CI, and book labs — not real-time municipal telemetry.
- When running in Docker Compose or Kubernetes under a custom hostname, add that hostname to `MCP_ALLOWED_HOSTS` (comma-separated) if it differs from `mcp-resource-finder`.
- Do not use legacy SSE (`/sse`) for new MCP servers; Streamable HTTP (`/mcp`) is the current standard transport.

## Ideas and Suggestions

- Add OpenTelemetry `gen_ai.*` / MCP tool-call span instrumentation (planned in Step 2d / `AB#963`).
- Back `find_cooling_centers` with a read-only PostgreSQL view + Azure Managed Redis cache in `dev`/`stg` deployments.
- Add Microsoft Entra ID JWT `TokenVerifier` authentication before exposing the `/mcp` endpoint outside the cluster network.
