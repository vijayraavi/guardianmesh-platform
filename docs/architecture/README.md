# GuardianMesh architecture

This folder holds the complete architecture diagram for **GuardianMesh**, the Agentic DevOps platform built alongside the book *Agentic DevOps in Practice: Building, Shipping and Operating AI Agents on Azure and GitHub*.

| File | What it is |
|---|---|
| [guardianmesh-architecture.png](guardianmesh-architecture.png) | High-resolution diagram, 4320 × 2940 px |
| [guardianmesh-architecture.gif](guardianmesh-architecture.gif) | Animated version, 2880 × 1960 px, 3-second loop with pulses moving along the main flows (about 1 MB) |
| [guardianmesh-architecture.html](guardianmesh-architecture.html) | Source: hand-laid-out SVG plus a small script that draws the connectors and animates the pulses |
| [guardianmesh-architecture.mmd](guardianmesh-architecture.mmd) | Mermaid source of the colorful overview diagram below |
| [render.cjs](render.cjs) | Renders the PNG and the GIF frames with headless Chrome (Puppeteer) |

![GuardianMesh architecture](guardianmesh-architecture.png)

## How to read the diagram

The diagram follows the life of a change from left to right and top to bottom: it is **planned** in Azure Boards, **built** by agents, **approved** by Vijay (the only human approver), **shipped** by CI/CD into Azure, **run and observed**, and finally **torn down** so nothing expensive stays running overnight. The eight numbered zones match the legend, and the numbered circles ①–⑨ on the arrows match the "Numbered flows" list in the legend.

## Zones

### ① Plan: Azure Boards (Azure DevOps organization DevOps-400)
- **Azure Boards, project GuardianMesh** is the planning hub. Work is broken down as epics → features → stories, and each story is sized to one pull request that can be reviewed in 15–20 minutes.
- The board has a **Ready for agent** column. Agents only pick up tickets that Vijay has moved into this column, which keeps a human in control of what agents work on.
- **Azure Repo wiki** holds the build log (steps performed, issues faced and how they were fixed), project-management docs and decisions.
- **AB# traceability**: every pull request links its story with AB#id and uses the PR template (what, why, how, validation, evidence/screenshots, rollback).

### ② Build: Cursor agents and GitHub repositories
- **Planner Agent** (Cursor + Azure DevOps MCP in Cursor) splits epics into review-sized stories with acceptance criteria.
- **Builder Agent** (Cursor cloud agents, plus editor agent mode for pairing) implements one story on a branch and opens a pull request linked with AB#.
- **Reviewer Agent** gives a first-pass review and a security findings summary when a pull request opens.
- **Agent standards & tools**: .cursor/rules/*.mdc, AGENTS.md and .cursor/mcp.json. The Azure DevOps MCP server is used for ticket pickup and updates.
- **GitHub repositories**: guardianmesh-platform (public monorepo: app, Bicep, agents, workflows) and guardianmesh-book (private: manuscript and figures). The platform repo is public so environment approval gates work without GitHub Enterprise.
- Development is trunk-based: main is always deployable because the next daily run tests it. Rulesets require a pull request and green checks.

### ③ Human approval: Vijay
- Vijay is the only human approver. He reviews, merges, approves promotions, deploys and publishes. Nothing ships without him.
- **Solo-review rule**: branch rules use 0 required approvals plus required checks. Agent-authored pull requests cannot be approved by the account that requested them, so Vijay reviews and merges by hand.
- **Approval gates**: Azure Pipelines environment approval checks gate uat/prod promotion and database migrations. Vijay also reviews the daily evidence on weekends.
- Everything comes back to Vijay as a pull request, a work item, an approval check, a green/red report or a chapter draft.

### ④ CI/CD: GitHub Actions and Azure Pipelines
- **GitHub Actions** runs the main CI/CD and signs in to Azure with **OIDC federated credentials** (workload identity, no stored client secrets):
  - PR checks: Bicep lint and what-if, app tests, image builds, and PowerShell scripts checked in CI.
  - Daily loop for dev/stg after merge to main: 1 Deploy → 2 Smoke + eval + guardrail → 3 Evidence → 4 Teardown (always runs).
  - **Cursor CLI** in headless mode summarizes failed daily runs, authenticated with the CURSOR_API_KEY secret.
  - **Hourly reaper** deletes ephemeral stacks older than 4 hours; the 90% budget alert triggers the same cleanup; an assert-clean step fails the job if anything ephemeral remains.
- **Azure Pipelines** has one focused job: uat/prod promotion on weekend validation days, behind an approval check, plus PostgreSQL schema migrations. It uses workload identity federation, so no secrets are stored.

### ⑤ Azure: Persistent Core (rg-guardianmesh-core, Central India)
Deployed once and never deleted by the daily teardown, because these resources are cheap when idle or slow/awkward to recreate (soft-delete, DNS propagation):
- **Azure DNS**: the existing zone azdon.in, with guardianmesh.azdon.in and the uat., dev. and stg.guardianmesh.azdon.in subdomains. Existing records are left untouched.
- **Azure Container Registry (Basic)** for app images (optional saving: use GHCR instead).
- **Azure Key Vault** for secrets, accessed through workload identity.
- **Log Analytics workspace**, so logs and traces survive teardown.
- **Microsoft Foundry** account: models, model router, agents, guardrails and evals, with low tokens-per-minute quotas.
- **Governance & cost**: ₹8,000/month budget with alerts at 50/75/90% actual and 100% forecast; Azure Policy for allowed regions, required tags and denying legacy SKUs; tags for owner, environment, cost-center and expiry (TTL).

### ⑥ Ephemeral environments (Bicep deployment stacks)
- **dev** and **stg** (rg-guardianmesh-dev, rg-guardianmesh-stg) are deployed and torn down daily. **uat** and **prod** (rg-guardianmesh-uat, rg-guardianmesh-prod) run only on weekend validation days; prod is fronted by Azure Front Door on those days.
- Each environment is one Bicep deployment stack containing an AKS Free cluster, PostgreSQL Flexible Server and Azure Managed Redis.
- **Teardown & safety nets**: az stack sub delete --action-on-unmanage deleteAll in an always() step, the hourly reaper for stacks older than 4 hours, TTL/expiry tags, and the 90% budget alert.

### ⑧ App runtime (inside the ephemeral stack)
- **Next.js Sustainability & Safe-Environment portal** (public, AI-generated). www (guardianmesh.azdon.in) and uat are hosted on **Azure Static Web Apps Free**; dev and stg are served through the **AKS ingress**.
- **Sustainability Service** (Python/FastAPI): air quality, heat and hazard information and green-action guidance, grounded in stored public datasets.
- **SafeRoute Service** (Go or .NET): safer, cleaner-air routes. It calls Sustainability through a **circuit breaker** and falls back to **Azure Managed Redis** when the circuit is open.
- **PostgreSQL Flexible Server** with separate schemas for sustainability and saferoute.
- Services reach Microsoft Foundry models through managed identity, and export **OpenTelemetry** traces and metrics.

### ⑦ Observability & quality
- **Application Insights** receives OpenTelemetry traces and metrics; **Log Analytics** (persistent) is used for KQL queries and dashboards.
- **Quality Gate** runs evals and guardrail smoke tests in the daily run and reports failed gates and score drops.
- **Ops Agent (Azure SRE Agent)** investigates injected faults, in its trial window only.
- The **evidence pack** (logs, test and eval results, KQL snapshots, scripted screenshots, run cost estimate) becomes a green/red report for Vijay and supplies figures for the book.

## Numbered flows

| # | Flow | Meaning |
|---|---|---|
| ① | Azure Boards → Planner / Builder | Cursor reads tickets in *Ready for agent* through the Azure DevOps MCP server |
| ② | Pull request → Vijay | The PR and the Reviewer Agent's summary go to Vijay, who reviews and merges by hand |
| ③ | Pull request → GitHub Actions | PR checks: Bicep lint/what-if, tests, builds |
| ④ | GitHub Actions → ephemeral stack | Daily loop: deploy, smoke + eval + guardrail, evidence, teardown, signed in with OIDC |
| ⑤ | GitHub Actions → Azure Pipelines | Build artifact handed over for promotion |
| ⑥ | Azure Pipelines → Vijay | Promotion approval request (environment approval check) |
| ⑦ | Azure Pipelines → uat / prod | Approved promotion and database migrations, weekend validation only |
| ⑧ | Persistent Core → ephemeral stack | Images from the registry, DNS names, Key Vault access and Foundry models |
| ⑨ | App runtime → Observability | OpenTelemetry traces to Application Insights / Log Analytics |

Inside the app runtime, pink arrows show requests: the portal calls the services, SafeRoute calls Sustainability through the circuit breaker, the services read and write PostgreSQL, and SafeRoute uses Redis as its fallback. The evidence pack also sends the green/red report up to Vijay.

## Colorful Mermaid overview

GitHub renders this diagram in the README. Animated arrows (edge animation) need a recent Mermaid version; where it is not supported the diagram still renders as a static colorful flowchart.

~~~mermaid
flowchart LR
  subgraph PLAN["① Plan · Azure Boards (DevOps-400)"]
    B["Azure Boards<br/>stories · Ready for agent"]
    W["Azure Repo wiki<br/>build log"]
  end
  subgraph BUILD["② Build · Cursor"]
    P["Planner Agent"]
    BU["Builder Agent<br/>Cursor cloud agents"]
    RV["Reviewer Agent"]
    GH["GitHub repos<br/>platform (public) · book (private)"]
  end
  subgraph HUMAN["③ Human approval"]
    V(["Vijay<br/>only human approver"])
  end
  subgraph CICD["④ CI/CD"]
    GA["GitHub Actions<br/>OIDC federated credentials"]
    AP["Azure Pipelines<br/>promotion + DB migrations"]
  end
  subgraph CORE["⑤ Persistent Core"]
    K["DNS · ACR · Key Vault<br/>Log Analytics · Microsoft Foundry"]
  end
  subgraph EPH["⑥ Ephemeral stack + ⑧ App runtime"]
    SWA["Static Web Apps Free<br/>www · uat"]
    AKS["AKS Free · Next.js portal (dev/stg)<br/>Sustainability · SafeRoute"]
    DB[("PostgreSQL<br/>separate schemas")]
    RD[("Azure Managed Redis<br/>fallback")]
  end
  subgraph OBS["⑦ Observability & quality"]
    AI["Application Insights<br/>Log Analytics"]
    QG["Quality Gate · Ops Agent (trial)"]
  end

  B -->|"① ADO MCP"| P --> BU --> GH
  GH -->|"③ PR checks"| GA
  GH -->|"② PR + review summary"| RV --> V
  GA -->|"④ daily loop (OIDC)"| AKS
  GA -->|"⑤ artifact"| AP
  AP -->|"⑥ approval request"| V
  AP -->|"⑦ approved promotion"| SWA
  K -.->|"⑧ images, DNS, secrets, models"| AKS
  SWA --> AKS
  AKS --> DB
  AKS -->|"circuit breaker fallback"| RD
  AKS -.->|"⑨ OpenTelemetry"| AI
  AI --> QG -.->|"green/red report"| V

  classDef plan fill:#3b82f6,color:#fff,stroke:#1d4ed8
  classDef build fill:#8b5cf6,color:#fff,stroke:#6d28d9
  classDef human fill:#0f172a,color:#fff,stroke:#f59e0b,stroke-width:3px
  classDef cicd fill:#f59e0b,color:#111,stroke:#b45309
  classDef core fill:#10b981,color:#fff,stroke:#047857
  classDef eph fill:#0ea5e9,color:#fff,stroke:#0369a1
  classDef app fill:#ec4899,color:#fff,stroke:#be185d
  classDef obs fill:#14b8a6,color:#fff,stroke:#0f766e
  class B,W plan
  class P,BU,RV,GH build
  class V human
  class GA,AP cicd
  class K core
  class AKS,DB,RD eph
  class SWA app
  class AI,QG obs
~~~

## Important notes to remember

- **Cost guardrails**: the monthly Azure limit is ₹8,000. Keep the budget alerts at 50/75/90% actual and 100% forecast, and let the 90% alert trigger cleanup. Check month-to-date spend before deploying, because other workloads in the same subscription share the limit.
- **Teardown**: the daily run must delete the ephemeral stack in an always() step with --action-on-unmanage deleteAll, followed by assert-clean. The hourly reaper (stacks older than 4 hours) and TTL tags are the backstop. Never put the Persistent Core in an ephemeral stack: Key Vault and Foundry soft-delete would block name reuse.
- **OIDC, no secrets**: GitHub Actions uses OIDC federated credentials and Azure Pipelines uses workload identity federation. Do not create client secrets for deployments. Store only CURSOR_API_KEY as a GitHub Actions secret, and never commit tokens.
- **Solo-approver rule**: Vijay is the only human approver. Keep 0 required approvals plus required checks; nothing is merged, deployed or published without him. Pull requests wait for his review.
- **Static Web Apps Free domain limit**: the Free plan allows 2 custom domains per app. The plan is www and uat on Static Web Apps Free, and dev and stg through the AKS ingress.
- **Azure SRE Agent trial cost**: the Ops Agent runs only inside the SRE Agent trial window. Delete it right after evidence is captured; leaving it running costs about $292/month.
- **Current services only**: use current service names and features throughout: Microsoft Foundry, Azure Managed Redis, OIDC federated credentials / workload identity federation, and Bicep deployment stacks. Avoid retired or legacy services and SKUs (Azure Policy denies legacy SKUs).
- **Weekend-only environments**: uat, prod and Front Door are created only on weekend validation days and deleted afterwards.
- **No personal data in docs or screenshots**: blur IDs, email addresses, names and phone numbers before publishing screenshots.

## Ideas and suggestions

- Add a small "cost per daily run" badge, generated from the run's cost estimate, to the evidence pack and the README.
- Publish the architecture GIF in the Azure DevOps wiki and the book repo, and use the static PNG in the book where GIF is not supported (print/PDF).
- Add a per-chapter tag (for example ch01-end) in the public platform repo so readers can check out the code at the end of each chapter.
- Generate a dependency view (az deployment stack show) after each daily deploy and attach it as evidence, to prove the stack contents match this diagram.
- Consider moving container images to GHCR to drop ACR Basic if the budget gets tight.
- Add a Mermaid source check in CI (mermaid-cli render) so diagrams in docs cannot break unnoticed.

## Re-rendering

~~~bash
# needs Node.js, Chrome and ffmpeg; Puppeteer comes with mermaid-cli
node render.cjs guardianmesh-architecture.html guardianmesh-architecture.png "" 0 1.5   # PNG at 1.5x (4320 px wide)
node render.cjs guardianmesh-architecture.html /tmp/static.png frames 36 1             # 36 frames for the GIF
ffmpeg -framerate 12 -i frames/f%03d.png -vf "palettegen=max_colors=192:stats_mode=diff" palette.png
ffmpeg -framerate 12 -i frames/f%03d.png -i palette.png -lavfi "paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" -loop 0 guardianmesh-architecture.gif
~~~
