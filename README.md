# VoiceCRM — Seagull Science Academy

AI voice agent CRM for a coaching institute. Inbound and outbound phone calls are handled by AI agents that look up student records, log call outcomes, and escalate when needed — all via a React admin dashboard.

---

## Repo Structure

```
backend/          Express API, Prisma ORM, Neon PostgreSQL, MCP server
frontend/         React 18 + Vite admin CRM (15 pages)
agent/            LiveKit voice agent worker (Gemini Live + Sarvam pipeline)
cost-dashboard/   Cost benchmarking dashboard (Gemini Live vs Sarvam)
infra/            Docker Compose + LiveKit config for each deployment target
DeployDemo/       Minimal demo stack used for teaching manual deployment
revamp-plan.md    Roadmap: benchmarking → Twilio SIP → production
agentGuide.md     Build guide for all 9 Dograh agent types
dev_plan.md       Original phase-by-phase implementation plan (completed)
progress.md       Academic & student support build checklist (Phases 0–F)
```

---

## Running Locally

```bash
npm run install:all    # installs deps for all four apps
npm run setup          # install + run Prisma migrations
npm run dev            # starts all four apps concurrently
```

Apps start at:
- Backend API: `http://localhost:3001`
- CRM frontend: `http://localhost:5173`
- Agent worker: connects to LiveKit automatically
- Cost dashboard: `http://localhost:5174`

Default login: `admin@seagull.com` / `admin123` (seeded by `npm run db:seed`)

---

## Environment Variables

Copy `.env.example` to `.env` in the repo root, then copy each sub-app's `.env.example`:

```
backend/.env.example        → backend/.env
agent/.env.example          → agent/.env
frontend/.env.example       → frontend/.env
cost-dashboard/.env.example → cost-dashboard/.env
```

Required keys:
| Variable | Where | Purpose |
|----------|-------|---------|
| `DATABASE_URL` | backend | Neon PostgreSQL connection string |
| `JWT_SECRET` | backend | 64-char random string |
| `LIVEKIT_URL` | backend + agent | LiveKit server WS URL |
| `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` | backend + agent | LiveKit credentials |
| `GEMINI_API_KEY` | agent | Gemini Live + Sarvam LLM fallback |
| `SARVAM_API_KEY` | agent | Sarvam STT + TTS |

---

## Voice Pipelines

**Gemini Live** — Google's speech-to-speech API. Single API call, server-side VAD, low latency.

**Sarvam Pipeline** — Sarvam STT (Indian-language optimised) → Gemini/DeepSeek LLM → Sarvam TTS. Better Hinglish accuracy, slightly higher latency.

The agent selects the pipeline from room metadata (`mode: "GEMINI_LIVE"` or `"SARVAM_PIPELINE"`).

---

## Deployment

The testing stack (`docker-compose.coolify.yml` at root) deploys to Coolify:
- Services: `livekit` + `backend` + `agent` + `cost-ui`
- Currently live at `https://demo.qdeploy.online`

See `infra/telephony/` (Phase 1 of revamp-plan.md) for the production SIP-enabled stack.

---

## Roadmap

See `revamp-plan.md` for the full plan. Summary:

| Phase | What |
|-------|------|
| 0 | Repo cleanup *(done)* |
| 1 | LiveKit + SIP Docker Compose for India VPS |
| 2 | Twilio webhook + per-turn latency tracking |
| 3 | 10-call benchmark (Gemini vs Sarvam) |
| 4 | Full production agent (all 9 agent types, Twilio dialer) |
| 5 | Hardening (security, error monitoring) |
