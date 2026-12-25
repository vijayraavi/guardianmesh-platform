# Citizen Portal Skeleton (AB#926)

`apps/portal/` is the first skeleton of the **GuardianMesh citizen portal**: a Next.js app configured for **static export**, so it can be hosted on **Azure Static Web Apps Free** later at `guardianmesh.azdon.in` and `uat.guardianmesh.azdon.in`. It shows a small dashboard with offline sample data for three neighborhoods and lists the Sustainability and SafeRoute services.

> **Nothing is deployed.** No Static Web App is created. The portal is validated with a local static build, ESLint, TypeScript, unit tests and an export check only.

## Layout

```
apps/portal/
├── app/
│   ├── layout.tsx            # root layout and page metadata
│   ├── page.tsx              # dashboard: summary, neighborhood cards, service table
│   └── globals.css
├── lib/status.ts             # offline sample data and small helpers
├── public/staticwebapp.config.json  # SWA routing + security headers (copied into out/)
├── scripts/verify-export.mjs # checks the static export and security headers
├── tests/status.test.ts      # node:test unit tests
├── next.config.ts            # output: 'export', images.unoptimized, trailingSlash
├── eslint.config.mjs
├── tsconfig.json
├── package.json / package-lock.json
└── .gitignore                # node_modules, .next, out
```

## Static export settings

| Setting | Value | Why |
| --- | --- | --- |
| `output` | `"export"` | Produces plain HTML, CSS and JS in `out/`; no Node.js server is needed. |
| `images.unoptimized` | `true` | Static Web Apps Free has no Next.js image optimization server. |
| `trailingSlash` | `true` | Emits `route/index.html`, which static hosts serve reliably. |

## Security headers (`staticwebapp.config.json`)

| Header | Value |
| --- | --- |
| `Content-Security-Policy` | `default-src 'self'` with inline script/style allowed for Next.js output, `frame-ancestors 'none'` |
| `X-Content-Type-Options` | `nosniff` |
| `X-Frame-Options` | `DENY` |
| `Referrer-Policy` | `strict-origin-when-cross-origin` |
| `Permissions-Policy` | camera, microphone and geolocation disabled |
| `Strict-Transport-Security` | `max-age=31536000; includeSubDomains` |

The file also sets a navigation fallback to `/index.html` and serves `404.html` for missing pages.

## Build, lint and test locally

### ClickOps
1. Open `apps/portal/` in VS Code (or Grok Build).
2. Run **Terminal → Run Task** or use the integrated terminal for the commands below.
3. Open `apps/portal/out/index.html` in a browser to preview the exported dashboard.

### Bash
```bash
cd apps/portal
npm ci
npm run lint
npm run typecheck
npm test
npm run build          # writes ./out
npm run verify:export  # checks out/ and the security headers

# Preview the static export
python3 -m http.server 3000 --directory out
```

### PowerShell
```powershell
Set-Location apps/portal
npm ci
npm run lint
npm run typecheck
npm test
npm run build
npm run verify:export

# Preview the static export
python -m http.server 3000 --directory out
```

## Results recorded for this change

- `npm run build`: static pages `/` and `/_not-found` prerendered into `out/`.
- `npm run lint` and `npm run typecheck`: clean.
- `npm test`: 4 passed.
- `npm run verify:export`: all 11 checks passed, including the five security headers.

## Important notes to remember

- The dashboard uses illustrative sample data only. It is not live sensor data.
- No secrets, tokens or Azure IDs are in the portal. `verify-export` fails if a GUID appears in the exported HTML.
- TypeScript is pinned to 5.9.3 because `eslint-config-next` supports TypeScript below 6.1.
- Static Web Apps Free hosting and the custom domains are planned for a later story, after Vijay approves.

## Ideas and suggestions

- Fetch live neighborhood data from the Sustainability service once it is reachable from the portal, keeping the sample data as a fallback.
- Add a SafeRoute page that calls `/api/v1/routes`.
- Tighten the Content-Security-Policy by replacing `'unsafe-inline'` with nonces or hashes if the hosting path allows it.
- Add a pull request workflow that runs lint, tests and the static build for `apps/portal/**`.
