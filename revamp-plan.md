# VoiceCRM Revamp Plan

**Project:** Seagull Science Academy — AI Voice Agent CRM
**Goal:** Benchmark Gemini Live vs Sarvam+LLM on real phone calls, pick the winner, ship to production.
**Date started:** December 2026

---

## Context

We have a working CRM backend, a React admin frontend, and a LiveKit voice agent with two pipeline modes (Gemini Live and Sarvam+LLM). We also have a cost dashboard that was built to compare the two modes in-browser. The problem: browser-based WebRTC is not real telephony. Latency numbers are polluted by the tester's own network, mic permission fights HTTPS, and push-to-talk is nothing like a real conversation. We need real phone calls to get real data.

The parallel problem: the repo accumulated a 261-file dead duplicate folder (`VoiceAgent-main (1)/`), a double-nested folder name, and no README. That gets fixed first so the codebase is clean before new code goes in.

---

## Phase 0 — Repo Cleanup *(non-coding, ~1 hour)*

**Goal:** One clean repo, no junk, correct folder name, real README.

### Steps

**0.1 — Remove dead duplicate from git tracking**
```
git rm -r "VoiceAgent-main (1)/"
```
This removes 261 tracked files from the stale copy that was committed when the project was first reorganised. The root-level `backend/`, `frontend/`, `agent/`, `cost-dashboard/` folders are the live ones.

**0.2 — Write a real README.md**
Replace the empty `README.md` with a file that describes what the project is, how to run it locally, what each folder does, and what env vars are required.

**0.3 — Add `.gitignore` entries for local tool files**
`.commandcode/` and any other local-tool directories should be in `.gitignore` so they never land in git.

**0.4 — Rename the GitHub repo** *(done in GitHub Settings by the user)*
`AI-agent-2.0` → `voicecrm`
Then locally: `git remote set-url origin https://github.com/Shravani20761/voicecrm.git`

**0.5 — Rename the local folder** *(done in Windows Explorer or terminal by the user)*
`E:\PROJECTS\AI-agent-2.0\AI-agent-2.0` → `E:\PROJECTS\voicecrm`

**Deliverable:** Clean repo, single source of truth for every folder, meaningful README.

---

## Phase 1 — LiveKit + SIP Infrastructure for India VPS *(coding)*

**Goal:** A Coolify-deployable Docker Compose that runs LiveKit + the LiveKit SIP bridge + our agent + our backend on a single VPS in India, reachable by Twilio over SIP.

### Why this is needed
The current deployment (`docker-compose.coolify.yml`) runs LiveKit without SIP support. Browser-based WebRTC calls go in fine, but Twilio cannot reach it. We need the LiveKit SIP bridge service (`livekit/sip`) wired in, with the right ports open and a SIP dispatch rule so incoming calls from Twilio land in a room and trigger the agent worker.

### What to build

**1.1 — `infra/telephony/livekit.yaml`**
LiveKit server config with:
- `port: 7880`
- `rtc.tcp_port: 7881`, `rtc.udp_port: 7882`
- `use_external_ip: true` (so ICE candidates carry the VPS's public IP)
- SIP block enabling the SIP service: `sip.enabled: true`
- Keys section with API key/secret (filled from env at runtime via Docker secret or env substitution)

**1.2 — `infra/telephony/sip.yaml`**
LiveKit SIP bridge config:
- `api_key` / `api_secret` matching the LiveKit server
- `ws_url` pointing at `ws://livekit:7880` (internal Docker network)
- SIP listen port: `5060`
- RTP port range: `10000-20000`

**1.3 — `infra/telephony/dispatch-rules.json`**
Two dispatch rules (applied via LiveKit API after deploy):
- Rule A: calls to Twilio number A → room prefix `gemini-` → agent reads mode=GEMINI_LIVE
- Rule B: calls to Twilio number B → room prefix `sarvam-` → agent reads mode=SARVAM_PIPELINE

This lets you benchmark both pipelines by calling two different numbers.

**1.4 — `infra/telephony/docker-compose.coolify.yml`**
Services:
- `livekit` — `livekit/livekit-server:latest`, config from baked-in YAML
- `livekit-sip` — `livekit/sip:latest`, config from baked-in YAML
- `backend` — our Express/Prisma app (Dockerfile.charges-calculator)
- `agent` — our LiveKit agent worker (Dockerfile.charges-calculator)
- Networks: one internal bridge, SIP ports exposed to host

Ports that must be open on the VPS firewall:
| Port | Protocol | Purpose |
|------|----------|---------|
| 7880 | TCP | LiveKit WS (Traefik proxies to WSS) |
| 7881 | TCP | WebRTC TCP fallback |
| 7882 | UDP | WebRTC audio |
| 5060 | UDP + TCP | SIP signaling (Twilio calls this) |
| 10000–20000 | UDP | RTP media (audio packets from Twilio) |

**1.5 — `infra/telephony/README.md`**
Step-by-step deploy guide:
1. Copy `.env.example` to `.env`, fill in keys
2. Add Coolify compose, paste env vars
3. Open firewall ports on VPS
4. Apply dispatch rules via `dispatch-rules.json`
5. Configure Twilio SIP trunk to point at VPS IP:5060

**Deliverable:** One `docker-compose.coolify.yml` you paste into Coolify and deploy. After deploy, calling the Twilio number reaches the agent.

---

## Phase 2 — Twilio Webhook + Latency Tracking in Backend *(coding)*

**Goal:** Capture real latency and Twilio PSTN cost per call, stored in the existing `DemoCall` model.

### Why the current cost tracking falls short
The current `DemoCall` model tracks token counts and estimates cost from a static rates table. For real phone calls we also need:
- **Per-turn latency** — time from end of user speech to first agent audio byte. This is the number users feel. Browser demos can't measure this accurately because the network path is different.
- **Twilio PSTN cost** — Twilio charges per minute for the phone leg. This must be added to the total cost per call.
- **Call SID** — Twilio's identifier, so we can correlate the Twilio bill with our internal call record.

### What to build

**2.1 — Prisma migration: add columns to `DemoCall`**
```
twilioCallSid       String?   @map("twilio_call_sid")
avgTurnLatencyMs    Int?      @map("avg_turn_latency_ms")
p95TurnLatencyMs    Int?      @map("p95_turn_latency_ms")
twilioChargeUsd     Float?    @map("twilio_charge_usd")
turnCount           Int?      @map("turn_count")
```

**2.2 — Agent: emit turn latency events**
In `usageReporter.js`, record a timestamp when `onInputSpeechStopped` fires and another when the first TTS audio chunk is sent. The delta is the turn latency. Emit this as a `PATCH /api/demo/call/:id/turn` event to the backend.

**2.3 — Backend: Twilio status callback endpoint**
`POST /api/webhooks/twilio-call-status` — receives Twilio's `CallStatus=completed` webhook, extracts `CallSid`, `CallDuration`, `Price`, and stores them on the matching `DemoCall` row (matched by `twilioCallSid`).

**2.4 — Cost dashboard: show real latency**
Add a "Latency" column to the call history table and a p95 latency card to the benchmark summary. The dashboard already has the structure; this is adding new data fields.

**Deliverable:** After 1 call, the dashboard shows: mode, cost INR, turn count, avg latency, Twilio PSTN cost, total cost.

---

## Phase 3 — The 10-Call Benchmark *(testing, not coding)*

**Goal:** 5 calls on Gemini Live + 5 calls on Sarvam pipeline. Decide which to build production on.

### Test script
Each call follows the same script:
1. Ask "What time are my classes tomorrow?" (tests timetable MCP tool)
2. Ask "Is my fee overdue?" (tests fee MCP tool)
3. Ask something the agent doesn't know, to test fallback
4. Interrupt mid-sentence (tests VAD / barge-in)
5. Speak in a mix of Hindi and English (Hinglish)

### Decision criteria
| Criterion | Weight | Notes |
|-----------|--------|-------|
| Avg turn latency | 40% | Under 1.5s feels natural on a phone call |
| Cost per 5-min call (INR) | 30% | Target: under ₹5 per call |
| STT accuracy (Hinglish) | 20% | Sarvam is purpose-built for Indian languages |
| Barge-in / interruption | 10% | Gemini has server-side VAD; Sarvam uses Silero |

**Deliverable:** A filled-in comparison table. One pipeline is chosen for production.

---

## Phase 4 — Production Agent *(coding, biggest phase)*

**Goal:** Replace Dograh entirely. Build the full production voice agent using the winning pipeline, wired to all 9 agent types.

This phase is planned in detail in `agentGuide.md`. The high-level scope:

**4.1 — Agent prompt system**
One agent worker, 9 prompt profiles. When a SIP call lands, the backend pre-call lookup (`/api/calls/pre-fetch`) returns the caller's `role` and `route`. A LiveKit dispatch rule routes by phone number (inbound) or by metadata (outbound). The agent loads the right prompt profile for that call type.

**4.2 — Outbound dialer**
The existing `dialerWorker.js` currently calls Dograh's API to trigger outbound calls. Replace Dograh with:
- Twilio Programmable Voice: `POST /2010-04-01/Accounts/{SID}/Calls`
- Twilio dials the contact and connects to LiveKit SIP via a TwiML `<SIP>` verb

**4.3 — All 9 agent types wired**
| # | Agent | Trigger |
|---|-------|---------|
| 1 | Cold Calling | Outbound — dialer queue |
| 2 | Enquiry Handler | Inbound — unknown/lead caller |
| 3 | Hot Lead Follow-Up | Outbound — scheduled follow-up |
| 4 | Admission Conversion | Outbound — post-demo follow-up |
| 5 | Student Support | Inbound — known student |
| 6 | Fee & Accounts | Inbound — billing queries |
| 7 | Fee Recovery | Outbound — overdue fee |
| 8 | Student Engagement | Outbound — progress check-in |
| 9 | Review & Referral | Outbound — post-result ask |

**4.4 — MCP tools audit**
All 24 existing MCP tools are already built. Audit each one against the agent type that uses it, confirm the data returned matches the prompt's expectations, fix any mismatches.

**4.5 — Recording + transcript storage**
LiveKit can record rooms to S3. Enable recording, store the S3 URL in `Communication.recordingUrl`, run Sarvam STT on the recording after the call ends to produce a searchable transcript stored in `AgentLog`.

**4.6 — Human escalation path**
When the agent calls `log_support_ticket`, trigger a push notification (Firebase or simple webhook) to the admin frontend. The support page already shows escalated tickets; wire it to real-time updates via Server-Sent Events.

**Deliverable:** Full production system. Any of the 9 agent types can run a real phone call end-to-end.

---

## Phase 5 — Hardening *(coding)*

**Goal:** Make the system safe to run with real customer data.

**5.1 — Secure the open endpoints**
- `/mcp` — add a secret header check (like the Dograh webhook already has). Dograh/Twilio are the only callers.
- `/api/demo/*` — add a simple API key so the cost dashboard is not publicly writable.
- `/api/voicekit/token` — rate limit per IP.

**5.2 — Revoke the committed Gemini API key**
`frontend/src/appwriteFunction/chatBot/index.mjs:31` has a hardcoded `AIzaSy...` key. Revoke it in Google Cloud Console, move to env var.

**5.3 — Rotate LiveKit dev keys**
`infra/charges-calculator/livekit.yaml` has `cc-dev-key: cc-dev-secret-testing-only-not-for-production`. These are committed and public. Rotate before any production traffic.

**5.4 — Env var audit**
Ensure no secrets are in committed files. All `.env.example` files should use placeholder values only.

**5.5 — Error monitoring**
Add Sentry (or equivalent) to the backend and agent. The current error handling logs to stdout, which is lost between container restarts.

**Deliverable:** No hardcoded secrets, open endpoints locked, errors visible.

---

## Phase Summary

| Phase | Type | Effort | Depends on |
|-------|------|--------|------------|
| 0 — Repo Cleanup | non-coding | 1 hour | — |
| 1 — LiveKit + SIP Infra | coding | 1–2 days | Phase 0 |
| 2 — Twilio Webhook + Latency | coding | 1 day | Phase 1 |
| 3 — 10-Call Benchmark | testing | 1 day | Phase 1 + 2 |
| 4 — Production Agent | coding | 1–2 weeks | Phase 3 (pipeline decision) |
| 5 — Hardening | coding | 2–3 days | Phase 4 |

**Total coding phases: 4 (Phases 1, 2, 4, 5)**
**Total phases: 6 (Phases 0–5)**

---

## Current Stack (reference)

| Layer | Technology |
|-------|-----------|
| Backend | Node.js Express ESM, Prisma 7, Neon PostgreSQL |
| Frontend | React 18, Vite, Tailwind CSS v3 |
| Voice (browser demo) | LiveKit WebRTC |
| Voice (production target) | Twilio PSTN → LiveKit SIP |
| Pipeline A | Gemini Live (speech-to-speech, server-side VAD) |
| Pipeline B | Sarvam STT → Gemini/DeepSeek LLM → Sarvam TTS |
| Agent tools | MCP over HTTP (`/mcp`), 24 tools across 9 categories |
| Deployment | Coolify on Contabo VPS, Docker Compose |
